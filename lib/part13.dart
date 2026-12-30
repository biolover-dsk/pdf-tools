import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'errors.dart';
import 'feedback.dart';
import 'settings.dart';
import 'smart_save.dart';
import 'theme.dart';
import 'utils.dart' show safeName;

/// Part 13: Text to PDF Pro + PDF Compressor Pro.
/// Claude style: halka pastel, animation + light sound har action par,
/// Hinglish messages, watermark Smart Save se.

String _t(String hi, String en) => AppSettings.t(hi, en);

// ---------------- Fonts (embed, offline) ----------------
class _FontOpt {
  final String name, family;
  final String? asset;
  final PdfFontFamily? std;
  const _FontOpt(this.name, this.family, {this.asset, this.std});
}

const _fonts = <_FontOpt>[
  _FontOpt('Hindi (Devanagari)', 'NotoDevanagari',
      asset: 'assets/fonts/NotoSansDevanagari.ttf'),
  _FontOpt('English (Helvetica)', 'Helvetica', std: PdfFontFamily.helvetica),
  _FontOpt('Times (Classic)', 'Times', std: PdfFontFamily.timesRoman),
  _FontOpt('Poppins (Stylish)', 'Poppins', asset: 'assets/fonts/Poppins.ttf'),
  _FontOpt('Caveat (Handwriting)', 'Caveat', asset: 'assets/fonts/Caveat.ttf'),
  _FontOpt('Courier (Typewriter)', 'Courier', std: PdfFontFamily.courier),
];

final _fontBytes = <String, Uint8List>{};
bool _fontsLoaded = false;

Future<void> _loadFonts() async {
  if (_fontsLoaded) return;
  _fontsLoaded = true;
  for (final f in _fonts) {
    if (f.asset == null) continue;
    try {
      final d = await rootBundle.load(f.asset!);
      _fontBytes[f.family] = d.buffer.asUint8List();
      final loader = FontLoader(f.family)
        ..addFont(Future.value(d));
      await loader.load();
    } catch (_) {}
  }
}

PdfFont _pdfFont(_FontOpt f, double size,
    {bool bold = false, bool italic = false}) {
  var style = PdfFontStyle.regular;
  if (bold) {
    style = PdfFontStyle.bold;
  } else if (italic) {
    style = PdfFontStyle.italic;
  }
  final bytes = _fontBytes[f.family];
  if (bytes != null) {
    try {
      return PdfTrueTypeFont(bytes, size, style: style);
    } catch (_) {}
  }
  return PdfStandardFont(f.std ?? PdfFontFamily.helvetica, size, style: style);
}

// ---------------- Page sizes ----------------
class _PageOpt {
  final String name;
  final double w, h; // points, portrait
  const _PageOpt(this.name, this.w, this.h);
}

const _pageOpts = <_PageOpt>[
  _PageOpt('A4', 595, 842),
  _PageOpt('A5', 420, 595),
  _PageOpt('A3', 842, 1191),
  _PageOpt('Letter', 612, 792),
  _PageOpt('Legal', 612, 1008),
];

// ---------------- Rich blocks ----------------
class _Run {
  int start, end;
  bool? bold, italic, underline;
  double? size;
  Color? color, highlight;
  _Run(this.start, this.end,
      {this.bold, this.italic, this.underline, this.size, this.color, this.highlight});
}

class _Block {
  final bool isImage;
  final TextEditingController ctrl = TextEditingController();
  final List<_Run> runs = [];
  Uint8List? imageBytes;
  double imgWidthFrac = 0.8;
  Alignment align = Alignment.center;
  _Block.text([String text = '']) : isImage = false {
    ctrl.text = text;
  }
  _Block.image(this.imageBytes) : isImage = true;
}

class _Style {
  bool bold = false, italic = false, underline = false;
  double size = 14;
  Color color = const Color(0xFF2D2440);
  Color? highlight;
  TextAlign align = TextAlign.left;
}

class TextToPdfPro extends StatefulWidget {
  const TextToPdfPro({super.key});
  @override
  State<TextToPdfPro> createState() => _TextToPdfProState();
}

class _TextToPdfProState extends State<TextToPdfPro> {
  bool _picked = false; // page size pehle chunna hai
  _PageOpt _page = _pageOpts.first;
  bool _landscape = false;
  double? _customW, _customH;
  _FontOpt _font = _fonts.first;
  final _style = _Style();
  final List<_Block> _blocks = [_Block.text()];
  int _active = 0;
  bool _busy = false;

  Size get _pageSize {
    final w = _customW ?? _page.w;
    final h = _customH ?? _page.h;
    return _landscape ? Size(h, w) : Size(w, h);
  }

  @override
  void initState() {
    super.initState();
    _loadFonts().then((_) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        showActionFeedback(context, FeedbackKind.text,
            message: _t('Text to PDF', 'Text to PDF'));
      }
    });
  }

  @override
  void dispose() {
    for (final b in _blocks) {
      b.ctrl.dispose();
    }
    super.dispose();
  }

  void _fb(FeedbackKind k, [String? m]) =>
      showActionFeedback(context, k, message: m);

  // ---- selection formatting ----
  void _applyToSelection(void Function(_Run) fn, String label) {
    final b = _blocks[_active];
    if (b.isImage) return;
    final sel = b.ctrl.selection;
    if (!sel.isValid || sel.isCollapsed) {
      // selection nahi: aage ke text ke liye base style badla (toolbar state)
      _fb(FeedbackKind.select,
          _t('Pehle text select karo, ya naya text isi style me likhega',
              'Select text first'));
      setState(() {});
      return;
    }
    final run = _Run(sel.start, sel.end);
    fn(run);
    setState(() => b.runs.add(run));
    _fb(FeedbackKind.edit, label);
  }

  TextStyle _baseStyle() => TextStyle(
        fontFamily: _font.family,
        fontSize: _style.size,
        fontWeight: _style.bold ? FontWeight.bold : FontWeight.normal,
        fontStyle: _style.italic ? FontStyle.italic : FontStyle.normal,
        decoration:
            _style.underline ? TextDecoration.underline : TextDecoration.none,
        color: _style.color,
        backgroundColor: _style.highlight,
        height: 1.45,
      );

  List<TextSpan> _spans(_Block b) {
    final text = b.ctrl.text;
    if (text.isEmpty) return [const TextSpan(text: ' ')];
    // har character ka style runs se banao (chhota doc, theek hai)
    final spans = <TextSpan>[];
    var i = 0;
    while (i < text.length) {
      var bold = _style.bold, italic = _style.italic, under = _style.underline;
      var size = _style.size;
      var color = _style.color;
      Color? hl = _style.highlight;
      for (final r in b.runs) {
        if (i >= r.start && i < r.end) {
          if (r.bold != null) bold = r.bold!;
          if (r.italic != null) italic = r.italic!;
          if (r.underline != null) under = r.underline!;
          if (r.size != null) size = r.size!;
          if (r.color != null) color = r.color!;
          if (r.highlight != null) hl = r.highlight;
        }
      }
      var j = i + 1;
      // agla boundary dhoondo
      final bounds = <int>{text.length};
      for (final r in b.runs) {
        if (r.start > i) bounds.add(r.start);
        if (r.end > i) bounds.add(r.end);
      }
      j = bounds.where((x) => x > i).fold(text.length, math.min);
      spans.add(TextSpan(
        text: text.substring(i, j),
        style: TextStyle(
          fontFamily: _font.family,
          fontSize: size,
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
          fontStyle: italic ? FontStyle.italic : FontStyle.normal,
          decoration: under ? TextDecoration.underline : TextDecoration.none,
          color: color,
          backgroundColor: hl,
          height: 1.45,
        ),
      ));
      i = j;
    }
    return spans;
  }

  Future<void> _addImage() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (x == null) return;
      final bytes = await x.readAsBytes();
      setState(() {
        _blocks.insert(_active + 1, _Block.image(bytes));
        _blocks.insert(_active + 2, _Block.text());
        _active = _active + 2;
      });
      _fb(FeedbackKind.image, _t('Photo jud gayi', 'Image added'));
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _customSizeDialog() async {
    final wCtrl = TextEditingController(text: '21');
    final hCtrl = TextEditingController(text: '29.7');
    var unit = 'cm';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(_t('Custom page size', 'Custom page size')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(
                  child: TextField(
                      controller: wCtrl,
                      keyboardType: TextInputType.number,
                      decoration:
                          InputDecoration(labelText: _t('Chaudai', 'Width')))),
              const SizedBox(width: 10),
              Expanded(
                  child: TextField(
                      controller: hCtrl,
                      keyboardType: TextInputType.number,
                      decoration:
                          InputDecoration(labelText: _t('Lambai', 'Height')))),
            ]),
            const SizedBox(height: 10),
            Wrap(spacing: 8, children: [
              for (final u in ['cm', 'mm', 'inch', 'px'])
                ChoiceChip(
                    label: Text(u),
                    selected: unit == u,
                    onSelected: (_) => setD(() => unit = u)),
            ]),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(_t('Radd karo', 'Cancel'))),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(_t('Lagao', 'Apply'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    double conv(String s) {
      final v = double.tryParse(s) ?? 0;
      return switch (unit) {
        'cm' => v * 28.3465,
        'mm' => v * 2.83465,
        'inch' => v * 72,
        _ => v * 0.75, // px @96dpi -> pt
      };
    }

    final w = conv(wCtrl.text), h = conv(hCtrl.text);
    if (w < 100 || h < 100 || w > 3000 || h > 3000) {
      if (mounted) {
        _fb(FeedbackKind.error,
            _t('Size theek nahi hai', 'Invalid size'));
      }
      return;
    }
    setState(() {
      _customW = w;
      _customH = h;
    });
    _fb(FeedbackKind.select, _t('Custom size lag gaya', 'Custom size set'));
  }

  // ---- PDF banana: preview jaisa hi layout ----
  Future<void> _save() async {
    final hasText = _blocks.any((b) => !b.isImage && b.ctrl.text.isNotEmpty);
    final hasImg = _blocks.any((b) => b.isImage);
    if (!hasText && !hasImg) {
      _fb(FeedbackKind.error,
          _t('Pehle kuch likho ya photo jodo', 'Write something first'));
      return;
    }
    setState(() => _busy = true);
    try {
      await _loadFonts();
      final ps = _pageSize;
      const margin = 42.0;
      final doc = PdfDocument();
      doc.pageSettings.size = ps;
      doc.pageSettings.margins.all = 0;
      var page = doc.pages.add();
      var y = margin;
      final contentW = ps.width - margin * 2;

      void newPage() {
        page = doc.pages.add();
        y = margin;
      }

      for (final b in _blocks) {
        if (b.isImage && b.imageBytes != null) {
          final bmp = PdfBitmap(b.imageBytes!);
          final iw = contentW * b.imgWidthFrac;
          final ih = iw * bmp.height / bmp.width;
          if (y + ih > ps.height - margin && y > margin) newPage();
          final x = margin +
              (b.align == Alignment.centerLeft
                  ? 0
                  : b.align == Alignment.centerRight
                      ? contentW - iw
                      : (contentW - iw) / 2);
          page.graphics.drawImage(bmp, Rect.fromLTWH(x, y, iw, ih));
          y += ih + 10;
          continue;
        }
        // text block: runs ke saath word-wrap, spaces/empty lines exact
        final spans = _spans(b);
        // tokens: (text, style) shabdon aur spaces me todo, newline alag
        final tokens = <(String, TextStyle)>[];
        for (final s in spans) {
          final t = s.text ?? '';
          for (final part in t.split('\n')) {
            tokens.add((part, s.style!));
            tokens.add(('\n', s.style!));
          }
          if (tokens.isNotEmpty) tokens.removeLast();
        }
        // line layout
        var line = <(String, TextStyle, double)>[]; // text, style, width
        var lineW = 0.0;
        double measure(String t, TextStyle st) {
          final f = _pdfFont(_font, st.fontSize ?? 14,
              bold: st.fontWeight == FontWeight.bold,
              italic: st.fontStyle == FontStyle.italic);
          return f.measureString(t).width;
        }

        void flushLine() {
          final lineH = (line.isEmpty
                  ? _style.size
                  : line.map((e) => e.$2.fontSize ?? 14).reduce(math.max)) *
              1.45;
          if (y + lineH > ps.height - margin && y > margin) newPage();
          var x = margin;
          if (_style.align == TextAlign.center) {
            x = margin + (contentW - lineW) / 2;
          } else if (_style.align == TextAlign.right) {
            x = margin + contentW - lineW;
          }
          for (final (t, st, w) in line) {
            if (t.trim().isNotEmpty || t.contains(' ')) {
              if (st.backgroundColor != null) {
                page.graphics.drawRectangle(
                    brush: PdfSolidBrush(PdfColor(
                        (st.backgroundColor!.r * 255).round(),
                        (st.backgroundColor!.g * 255).round(),
                        (st.backgroundColor!.b * 255).round())),
                    bounds: Rect.fromLTWH(x, y, w, lineH));
              }
              final c = st.color ?? Colors.black;
              page.graphics.drawString(
                t,
                _pdfFont(_font, st.fontSize ?? 14,
                    bold: st.fontWeight == FontWeight.bold,
                    italic: st.fontStyle == FontStyle.italic),
                brush: PdfSolidBrush(PdfColor((c.r * 255).round(),
                    (c.g * 255).round(), (c.b * 255).round())),
                bounds: Rect.fromLTWH(x, y, w + 4, lineH),
              );
              if (st.decoration == TextDecoration.underline &&
                  t.trim().isNotEmpty) {
                page.graphics.drawLine(
                    PdfPen(PdfColor((c.r * 255).round(),
                        (c.g * 255).round(), (c.b * 255).round())),
                    Offset(x, y + lineH - 3),
                    Offset(x + w, y + lineH - 3));
              }
            }
            x += w;
          }
          y += lineH;
          line = [];
          lineW = 0;
        }

        for (final (t, st) in tokens) {
          if (t == '\n') {
            flushLine();
            continue;
          }
          // shabdon me todo par spaces exact rakho
          for (final word in RegExp(r'[^ ]+| +').allMatches(t).map((m) => m.group(0)!)) {
            final w = measure(word, st);
            if (lineW + w > contentW && line.isNotEmpty && word.trim().isNotEmpty) {
              flushLine();
            }
            if (line.isEmpty && word.trim().isEmpty) continue; // line-start spaces skip wrap par
            line.add((word, st, w));
            lineW += w;
          }
        }
        flushLine();
        y += 6;
      }
      final bytes = Uint8List.fromList(await doc.save());
      doc.dispose();
      if (!mounted) return;
      _fb(FeedbackKind.save, _t('PDF taiyaar hai', 'PDF ready'));
      await saveSmart(context,
          bytes: bytes, name: 'Text_PDF', pages: null);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---- UI: pehle page size selector ----
  Widget _sizePicker() {
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(_t('Page ka size chuno', 'Choose page size'),
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      Text(_t('A4 sabse aam hai. Shape dekh kar chuno.',
              'A4 is most common. Pick by shape.'),
          style: const TextStyle(color: kMuted)),
      const SizedBox(height: 16),
      Wrap(spacing: 14, runSpacing: 14, children: [
        for (final p in _pageOpts)
          GestureDetector(
            onTap: () {
              setState(() {
                _page = p;
                _customW = null;
                _customH = null;
              });
              _fb(FeedbackKind.select, p.name);
            },
            child: Column(children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: 74 * (p.w / p.h) * (_landscape ? 1.4 : 1),
                height: 74 * (_landscape ? 0.72 : 1),
                decoration: BoxDecoration(
                  color: _customW == null && _page == p
                      ? const Color(0xFFEAF2FF)
                      : Colors.white,
                  border: Border.all(
                      color: _customW == null && _page == p
                          ? kPrimary
                          : const Color(0xFFE3D9F2),
                      width: _customW == null && _page == p ? 2.5 : 1.2),
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: const [
                    BoxShadow(color: Color(0xFFE8DFF5), blurRadius: 6)
                  ],
                ),
                child: const Icon(Icons.description_outlined,
                    color: kPrimary, size: 26),
              ),
              const SizedBox(height: 6),
              Text(p.name,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              Text('${(p.w / 28.35).toStringAsFixed(1)}×${(p.h / 28.35).toStringAsFixed(1)} cm',
                  style: const TextStyle(fontSize: 11, color: kMuted)),
            ]),
          ),
        GestureDetector(
          onTap: _customSizeDialog,
          child: Column(children: [
            Container(
              width: 74,
              height: 74,
              decoration: BoxDecoration(
                color: _customW != null
                    ? const Color(0xFFEAF2FF)
                    : Colors.white,
                border: Border.all(
                    color: _customW != null
                        ? kPrimary
                        : const Color(0xFFE3D9F2),
                    width: _customW != null ? 2.5 : 1.2),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.straighten, color: kPrimary, size: 26),
            ),
            const SizedBox(height: 6),
            const Text('Custom',
                style: TextStyle(fontWeight: FontWeight.w700)),
            Text(
                _customW == null
                    ? 'cm/mm/inch/px'
                    : '${(_customW! / 28.35).toStringAsFixed(1)}×${(_customH! / 28.35).toStringAsFixed(1)} cm',
                style: const TextStyle(fontSize: 11, color: kMuted)),
          ]),
        ),
      ]),
      const SizedBox(height: 20),
      Row(children: [
        Expanded(
          child: ChoiceChip(
            label: Text(_t('Khada (Portrait)', 'Portrait')),
            selected: !_landscape,
            onSelected: (_) {
              setState(() => _landscape = false);
              _fb(FeedbackKind.select);
            },
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: ChoiceChip(
            label: Text(_t('Aada (Landscape)', 'Landscape')),
            selected: _landscape,
            onSelected: (_) {
              setState(() => _landscape = true);
              _fb(FeedbackKind.rotate);
            },
          ),
        ),
      ]),
      const SizedBox(height: 24),
      FilledButton.icon(
        onPressed: () {
          setState(() => _picked = true);
          _fb(FeedbackKind.open, _t('Likho ab', 'Start writing'));
        },
        icon: const Icon(Icons.edit_note),
        label: Text(_t('Likhna shuru karo', 'Start writing')),
      ),
    ]);
  }

  Widget _toolbar() {
    final colors = <Color>[
      const Color(0xFF2D2440), Colors.red, Colors.blue, Colors.green,
      Colors.orange, Colors.purple, Colors.pink, Colors.brown,
    ];
    Widget btn(IconData ic, bool on, VoidCallback fn, [String? tip]) =>
        IconButton(
          tooltip: tip,
          icon: Icon(ic, color: on ? kPrimary : kMuted),
          style: IconButton.styleFrom(
              backgroundColor:
                  on ? const Color(0xFFEAF2FF) : Colors.transparent),
          onPressed: fn,
        );
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [BoxShadow(color: Color(0xFFE8DFF5), blurRadius: 8)],
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Row(children: [
            DropdownButton<_FontOpt>(
              value: _font,
              underline: const SizedBox(),
              items: [
                for (final f in _fonts)
                  DropdownMenuItem(
                      value: f,
                      child: Text(f.name,
                          style: TextStyle(fontFamily: f.family)))
              ],
              onChanged: (f) {
                if (f == null) return;
                setState(() => _font = f);
                _fb(FeedbackKind.text, f.name);
              },
            ),
            btn(Icons.format_bold, _style.bold, () {
              _style.bold = !_style.bold;
              _applyToSelection((r) => r.bold = _style.bold, 'Bold');
            }),
            btn(Icons.format_italic, _style.italic, () {
              _style.italic = !_style.italic;
              _applyToSelection((r) => r.italic = _style.italic, 'Italic');
            }),
            btn(Icons.format_underlined, _style.underline, () {
              _style.underline = !_style.underline;
              _applyToSelection(
                  (r) => r.underline = _style.underline, 'Underline');
            }),
            IconButton(
                icon: const Icon(Icons.text_decrease),
                onPressed: () {
                  _style.size = math.max(8, _style.size - 2);
                  _applyToSelection((r) => r.size = _style.size,
                      '${_style.size.round()}');
                }),
            Text('${_style.size.round()}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            IconButton(
                icon: const Icon(Icons.text_increase),
                onPressed: () {
                  _style.size = math.min(48, _style.size + 2);
                  _applyToSelection((r) => r.size = _style.size,
                      '${_style.size.round()}');
                }),
            for (final c in colors)
              GestureDetector(
                onTap: () {
                  _style.color = c;
                  _applyToSelection((r) => r.color = c,
                      _t('Rang lag gaya', 'Color applied'));
                },
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: _style.color == c
                              ? kPrimary
                              : Colors.black12,
                          width: _style.color == c ? 2.5 : 1)),
                ),
              ),
            btn(Icons.highlight, _style.highlight != null, () {
              _style.highlight = _style.highlight == null
                  ? const Color(0xFFFFF59D)
                  : null;
              _applyToSelection((r) => r.highlight = _style.highlight,
                  'Highlight');
            }),
            btn(Icons.format_align_left, _style.align == TextAlign.left, () {
              setState(() => _style.align = TextAlign.left);
              _fb(FeedbackKind.select);
            }),
            btn(Icons.format_align_center,
                _style.align == TextAlign.center, () {
              setState(() => _style.align = TextAlign.center);
              _fb(FeedbackKind.select);
            }),
            btn(Icons.format_align_right, _style.align == TextAlign.right,
                () {
              setState(() => _style.align = TextAlign.right);
              _fb(FeedbackKind.select);
            }),
            IconButton(
                tooltip: _t('Photo jodo', 'Add image'),
                icon: const Icon(Icons.add_photo_alternate,
                    color: Color(0xFF2EBA6B)),
                onPressed: _addImage),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_picked) {
      return Scaffold(
        appBar: AppBar(title: const Text('Text to PDF')),
        body: PastelBackground(child: _sizePicker()),
      );
    }
    final ps = _pageSize;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Text to PDF'),
        actions: [
          IconButton(
            tooltip: _t('Page size badlo', 'Change page size'),
            icon: const Icon(Icons.straighten),
            onPressed: () => setState(() => _picked = false),
          ),
          TextButton.icon(
            onPressed: _busy ? null : _save,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.picture_as_pdf),
            label: Text(_t('PDF banao', 'Make PDF')),
          ),
        ],
      ),
      body: PastelBackground(
        child: Column(children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(14),
              children: [
                // Live preview page (shape page-size jaisa)
                Center(
                  child: Container(
                    width: math.min(
                        MediaQuery.of(context).size.width - 28,
                        420 * ps.width / ps.height),
                    constraints: const BoxConstraints(minHeight: 300),
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: const [
                        BoxShadow(color: Color(0xFFDDD2F2), blurRadius: 14)
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (int i = 0; i < _blocks.length; i++)
                          _blockWidget(i),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Center(
                    child: Text(
                        '${_customW != null ? 'Custom' : _page.name} • ${_landscape ? 'Landscape' : 'Portrait'} • ${_font.name}',
                        style: const TextStyle(color: kMuted, fontSize: 12))),
              ],
            ),
          ),
          _toolbar(),
        ]),
      ),
    );
  }

  Widget _blockWidget(int i) {
    final b = _blocks[i];
    if (b.isImage) {
      return Column(children: [
        Align(
          alignment: b.align,
          child: FractionallySizedBox(
            widthFactor: b.imgWidthFrac,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(b.imageBytes!, fit: BoxFit.contain),
            ),
          ),
        ),
        Row(children: [
          Expanded(
            child: Slider(
              value: b.imgWidthFrac,
              min: 0.25,
              max: 1,
              onChanged: (v) => setState(() => b.imgWidthFrac = v),
            ),
          ),
          IconButton(
              icon: const Icon(Icons.format_align_left, size: 19),
              onPressed: () =>
                  setState(() => b.align = Alignment.centerLeft)),
          IconButton(
              icon: const Icon(Icons.format_align_center, size: 19),
              onPressed: () => setState(() => b.align = Alignment.center)),
          IconButton(
              icon: const Icon(Icons.format_align_right, size: 19),
              onPressed: () =>
                  setState(() => b.align = Alignment.centerRight)),
          IconButton(
              icon: const Icon(Icons.delete_outline,
                  size: 19, color: Colors.red),
              onPressed: () {
                setState(() => _blocks.removeAt(i));
                _fb(FeedbackKind.delete);
              }),
        ]),
      ]);
    }
    return TextField(
      controller: b.ctrl,
      maxLines: null,
      textAlign: _style.align,
      style: _baseStyle(),
      decoration: InputDecoration(
        border: InputBorder.none,
        hintText: i == 0
            ? _t('Yahan likho… Hindi / English dono chalega',
                'Write here…')
            : _t('Aur likho…', 'Write more…'),
        hintStyle: TextStyle(color: kMuted.withValues(alpha: 0.6)),
      ),
      onTap: () => _active = i,
      onChanged: (_) {
        _active = i;
        setState(() {}); // live preview refresh
      },
    );
  }
}

// ---------------- Compressor Pro ----------------
class CompressorPro extends StatefulWidget {
  const CompressorPro({super.key});
  @override
  State<CompressorPro> createState() => _CompressorProState();
}

class _CompressorProState extends State<CompressorPro> {
  Uint8List? _bytes;
  String _name = '';
  int _pages = 0;
  double _percent = 50;
  final _pctCtrl = TextEditingController(text: '50');
  final _targetCtrl = TextEditingController();
  String _targetUnit = 'KB';
  bool _busy = false;
  double _progress = 0;
  Uint8List? _result;
  Uint8List? _previewJpg;
  bool _previewBusy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        showActionFeedback(context, FeedbackKind.compress,
            message: _t('Compress PDF', 'Compress PDF'));
      }
    });
  }

  String get _qualityLabel => _percent <= 30
      ? _t('Halka compress, quality best', 'Light, best quality')
      : _percent <= 60
          ? _t('Beech wala, quality achhi', 'Medium, good quality')
          : _t('Zyada compress, quality kam', 'Strong, lower quality');

  int get _estimated {
    if (_bytes == null) return 0;
    // raster estimate: pages * avg page jpg
    final dpi = 200 - _percent * 1.3;
    final q = 92 - _percent * 0.65;
    final perPage = (dpi * dpi) * (q / 100) * 0.55;
    final est = (perPage * _pages).round();
    return math.min(est, _bytes!.length);
  }

  void _setPercent(double p, {bool fromTarget = false}) {
    setState(() {
      _percent = p.clamp(10, 90);
      _pctCtrl.text = _percent.round().toString();
      _result = null;
    });
    if (!fromTarget) _makePreview();
  }

  Future<void> _pick() async {
    try {
      final f = await openFile(acceptedTypeGroups: const [
        XTypeGroup(label: 'PDF', extensions: ['pdf'])
      ]);
      if (f == null) return;
      final bytes = await f.readAsBytes();
      final doc = PdfDocument(inputBytes: bytes);
      final pages = doc.pages.count;
      doc.dispose();
      setState(() {
        _bytes = bytes;
        _name = f.name;
        _pages = pages;
        _result = null;
      });
      showActionFeedback(context, FeedbackKind.open,
          message: _t('$pages pages ki PDF khul gayi', 'PDF opened'));
      _makePreview();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<Uint8List> _compressBytes(double percent,
      {void Function(double)? onProgress}) async {
    final src = PdfDocument(inputBytes: _bytes!);
    final sizes = [
      for (int i = 0; i < src.pages.count; i++) src.pages[i].size
    ];
    src.dispose();
    final dpi = 200 - percent * 1.3;
    final quality = (92 - percent * 0.65).round().clamp(25, 92);
    final out = PdfDocument();
    out.compressionLevel = PdfCompressionLevel.best;
    var i = 0;
    await for (final raster in Printing.raster(_bytes!, dpi: dpi)) {
      final png = await raster.toPng();
      final decoded = img.decodeImage(png);
      final jpg = decoded == null
          ? png
          : Uint8List.fromList(img.encodeJpg(decoded, quality: quality));
      final size = i < sizes.length ? sizes[i] : const Size(595, 842);
      final section = out.sections!.add();
      section.pageSettings.size = size;
      section.pageSettings.margins.all = 0;
      final page = section.pages.add();
      page.graphics.drawImage(
          PdfBitmap(jpg), Rect.fromLTWH(0, 0, size.width, size.height));
      i++;
      onProgress?.call(_pages == 0 ? 0 : i / _pages);
    }
    final bytes = Uint8List.fromList(await out.save());
    out.dispose();
    return bytes;
  }

  Future<void> _makePreview() async {
    if (_bytes == null || _previewBusy) return;
    _previewBusy = true;
    try {
      final dpi = 200 - _percent * 1.3;
      final quality = (92 - _percent * 0.65).round().clamp(25, 92);
      await for (final raster
          in Printing.raster(_bytes!, pages: [0], dpi: math.min(dpi, 110))) {
        final png = await raster.toPng();
        final decoded = img.decodeImage(png);
        if (decoded != null && mounted) {
          setState(() => _previewJpg =
              Uint8List.fromList(img.encodeJpg(decoded, quality: quality)));
        }
        break;
      }
    } catch (_) {}
    _previewBusy = false;
  }

  Future<void> _compress() async {
    if (_bytes == null) return;
    setState(() {
      _busy = true;
      _progress = 0;
    });
    try {
      final out = await _compressBytes(_percent, onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      });
      if (!mounted) return;
      setState(() => _result = out);
      showActionFeedback(context, FeedbackKind.compress,
          message: _t(
              '${fmtSize(_bytes!.length)} → ${fmtSize(out.length)}',
              'Compressed'));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _applyTarget() {
    final v = double.tryParse(_targetCtrl.text);
    if (v == null || v <= 0 || _bytes == null) return;
    final targetBytes = _targetUnit == 'MB' ? v * 1024 * 1024 : v * 1024;
    // estimate formula ulta chalao: percent khojo jo target ke paas ho
    var best = 50.0, bestDiff = double.infinity;
    for (var p = 10.0; p <= 90; p += 1) {
      final dpi = 200 - p * 1.3;
      final q = 92 - p * 0.65;
      final est = math.min(
          (dpi * dpi * (q / 100) * 0.55 * _pages), _bytes!.length.toDouble());
      final diff = (est - targetBytes).abs();
      if (diff < bestDiff) {
        bestDiff = diff;
        best = p;
      }
    }
    _setPercent(best);
    showActionFeedback(context, FeedbackKind.select,
        message: _t('Target ke liye ${best.round()}% set ho gaya',
            'Set to ${best.round()}%'));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_t('Compress PDF', 'Compress PDF'))),
      body: PastelBackground(
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.picture_as_pdf,
                  color: Colors.red, size: 36),
              title: Text(_name.isEmpty ? _t('PDF chunein', 'Pick a PDF') : _name,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(_bytes == null
                  ? _t('Tap karke file chuno', 'Tap to choose')
                  : '$_pages pages • ${fmtSize(_bytes!.length)}'),
              trailing: const Icon(Icons.folder_open),
              onTap: _pick,
            ),
          ),
          if (_bytes != null) ...[
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        Text(_t('Kitna compress karein?', 'Compress by'),
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 16)),
                        const Spacer(),
                        SizedBox(
                          width: 74,
                          child: TextField(
                            controller: _pctCtrl,
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            decoration: const InputDecoration(
                                suffixText: '%',
                                isDense: true,
                                border: OutlineInputBorder()),
                            onSubmitted: (v) {
                              final p = double.tryParse(v);
                              if (p != null) _setPercent(p);
                            },
                          ),
                        ),
                      ]),
                      Slider(
                        value: _percent,
                        min: 10,
                        max: 90,
                        divisions: 80,
                        label: '${_percent.round()}%',
                        onChanged: (v) => setState(() {
                          _percent = v;
                          _pctCtrl.text = v.round().toString();
                          _result = null;
                        }),
                        onChangeEnd: (_) => _makePreview(),
                      ),
                      Wrap(spacing: 8, children: [
                        for (final (label, p) in [
                          (_t('Halka 25%', 'Low 25%'), 25.0),
                          (_t('Beech 50%', 'Medium 50%'), 50.0),
                          (_t('Zyada 75%', 'High 75%'), 75.0),
                        ])
                          ChoiceChip(
                            label: Text(label),
                            selected: _percent == p,
                            onSelected: (_) => _setPercent(p),
                          ),
                      ]),
                      const SizedBox(height: 10),
                      Text('$_qualityLabel • '
                          '${_t('Andaza size', 'Estimated')}: ${fmtSize(_estimated)} '
                          '(${_t('pehle', 'was')} ${fmtSize(_bytes!.length)})',
                          style: const TextStyle(color: kMuted)),
                      const Divider(height: 26),
                      Row(children: [
                        Expanded(
                          child: TextField(
                            controller: _targetCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                                labelText:
                                    _t('Target size', 'Target size'),
                                hintText: '500',
                                border: const OutlineInputBorder(),
                                isDense: true),
                          ),
                        ),
                        const SizedBox(width: 8),
                        DropdownButton<String>(
                          value: _targetUnit,
                          items: const [
                            DropdownMenuItem(value: 'KB', child: Text('KB')),
                            DropdownMenuItem(value: 'MB', child: Text('MB')),
                          ],
                          onChanged: (v) =>
                              setState(() => _targetUnit = v ?? 'KB'),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                            onPressed: _applyTarget,
                            child: Text(_t('Set karo', 'Set'))),
                      ]),
                    ]),
              ),
            ),
            if (_previewJpg != null) ...[
              const SizedBox(height: 14),
              Text(_t('Quality preview (pehla page)',
                      'Quality preview (first page)'),
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.memory(_previewJpg!,
                    height: 300, width: double.infinity, fit: BoxFit.contain),
              ),
            ],
            const SizedBox(height: 16),
            if (_busy) ...[
              LinearProgressIndicator(value: _progress),
              const SizedBox(height: 6),
              Center(
                  child: Text(
                      '${_t('Compress ho raha hai', 'Compressing')} ${(_progress * 100).round()}%')),
              const SizedBox(height: 10),
            ],
            FilledButton.icon(
              onPressed: _busy ? null : _compress,
              icon: const Icon(Icons.compress),
              label: Text(_result == null
                  ? _t('Compress karo', 'Compress')
                  : _t('Phir se compress karo', 'Re-compress')),
            ),
            if (_result != null) ...[
              const SizedBox(height: 14),
              Card(
                color: const Color(0xFFE7F8EE),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(children: [
                    const Icon(Icons.celebration,
                        color: Color(0xFF2EBA6B), size: 34),
                    const SizedBox(height: 6),
                    Text(
                        '${fmtSize(_bytes!.length)}  →  ${fmtSize(_result!.length)}',
                        style: const TextStyle(
                            fontSize: 19, fontWeight: FontWeight.w900)),
                    Text(
                        _result!.length < _bytes!.length
                            ? '${(100 - _result!.length * 100 / _bytes!.length).round()}% ${_t('chhoti ho gayi', 'smaller')}'
                            : _t('Size kam nahi hua, zyada % try karo',
                                'Try a higher %'),
                        style: const TextStyle(color: kMuted)),
                  ]),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () async {
                  final base =
                      safeName(_name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), ''));
                  showActionFeedback(context, FeedbackKind.save,
                      message: _t('Save karo', 'Save'));
                  await saveSmart(context,
                      bytes: _result!,
                      name: '${base}_Compressed',
                      pages: _pages);
                },
                icon: const Icon(Icons.save),
                label: Text(_t('Save karo', 'Save')),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => Share.shareXFiles([
                      XFile.fromData(_result!,
                          name:
                              '${safeName(_name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), ''))}_Compressed.pdf',
                          mimeType: 'application/pdf')
                    ]),
                    icon: const Icon(Icons.share),
                    label: Text(_t('Share', 'Share')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => Printing.layoutPdf(
                        onLayout: (_) async => _result!),
                    icon: const Icon(Icons.open_in_new),
                    label: Text(_t('Kholo / Print', 'Open / Print')),
                  ),
                ),
              ]),
            ],
            const SizedBox(height: 12),
            Text(
                _t('Note: compress ke baad text select nahi hoga, page photo ban jata hai.',
                    'Note: text will not be selectable after compression.'),
                style: const TextStyle(color: kMuted, fontSize: 12)),
          ],
        ]),
      ),
    );
  }
}
