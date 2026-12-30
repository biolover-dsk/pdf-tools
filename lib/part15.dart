import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'errors.dart';
import 'feedback.dart';
import 'part5.dart' show pickPdf, pdfPickerCard;
import 'settings.dart';
import 'smart_save.dart';
import 'theme.dart';

/// Part 15: Live Preview Pro Editors
/// Add Text / Sign / Watermark / Page Numbers / Edit Text
/// Claude style: halka pastel, logo+naam, animation + light sound, Hinglish.
enum ProMode { addText, sign, watermark, pageNumbers, editText }

const _palette = <Color>[
  Colors.black, Color(0xFF066CFF), Color(0xFF1B3A8F), Color(0xFFE1306C),
  Colors.red, Colors.green, Colors.orange, Color(0xFF9B5DE5),
  Colors.teal, Colors.brown, Colors.white, Color(0xFF5B8DEF),
];

class _FontOpt {
  final String name, family;
  final String? asset;
  final PdfFontFamily? std;
  const _FontOpt(this.name, this.family, {this.asset, this.std});
}

const _fonts = <_FontOpt>[
  _FontOpt('Hindi', 'NotoDevanagari', asset: 'assets/fonts/NotoSansDevanagari.ttf'),
  _FontOpt('Helvetica', 'Helvetica', std: PdfFontFamily.helvetica),
  _FontOpt('Times', 'Times', std: PdfFontFamily.timesRoman),
  _FontOpt('Poppins', 'Poppins', asset: 'assets/fonts/Poppins.ttf'),
  _FontOpt('Caveat', 'Caveat', asset: 'assets/fonts/Caveat.ttf'),
  _FontOpt('Courier', 'Courier', std: PdfFontFamily.courier),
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
      await (FontLoader(f.family)..addFont(Future.value(d))).load();
    } catch (_) {}
  }
}

PdfFont _pdfFont(int idx, double size,
    {bool bold = false, bool italic = false, bool underline = false}) {
  var style = PdfFontStyle.regular;
  if (underline) {
    style = PdfFontStyle.underline;
  } else if (bold) {
    style = PdfFontStyle.bold;
  } else if (italic) {
    style = PdfFontStyle.italic;
  }
  final f = _fonts[idx.clamp(0, _fonts.length - 1)];
  final bytes = _fontBytes[f.family];
  if (bytes != null) {
    try {
      return PdfTrueTypeFont(bytes, size, style: style);
    } catch (_) {}
  }
  return PdfStandardFont(f.std ?? PdfFontFamily.helvetica, size, style: style);
}

PdfColor _pc(Color c) =>
    PdfColor((c.r * 255).round(), (c.g * 255).round(), (c.b * 255).round());

int _nextId = 1;

class _TextBox {
  int id = _nextId++;
  int page;
  double x, y, w; // normalized 0-1 (w = width fraction)
  String text;
  double size; // pt
  Color color;
  bool bold, italic, underline, bg;
  Color bgColor;
  int font, align; // 0 left 1 center 2 right
  double opacity, rot; // degrees
  bool whiteCover; // edit text: peeche safed dabba
  double coverH; // normalized height of white cover
  _TextBox(this.page, this.x, this.y,
      {this.w = 0.42,
      this.text = 'Text likho',
      this.size = 18,
      this.color = Colors.black,
      this.bold = false,
      this.italic = false,
      this.underline = false,
      this.bg = false,
      this.bgColor = const Color(0xFFFFF3B0),
      this.font = 0,
      this.align = 0,
      this.opacity = 1,
      this.rot = 0,
      this.whiteCover = false,
      this.coverH = 0.04});
  _TextBox clone() => _TextBox(page, x, y,
      w: w, text: text, size: size, color: color, bold: bold,
      italic: italic, underline: underline, bg: bg, bgColor: bgColor,
      font: font, align: align, opacity: opacity, rot: rot,
      whiteCover: whiteCover, coverH: coverH)
    ..id = id;
}

class _SignItem {
  int id = _nextId++;
  int page;
  double x, y, w, h, opacity, rot;
  Uint8List png;
  bool dateStamp;
  _SignItem(this.page, this.png,
      {this.x = 0.3, this.y = 0.72, this.w = 0.4, this.h = 0.14,
      this.opacity = 1, this.rot = 0, this.dateStamp = false});
  _SignItem clone() => _SignItem(page, png,
      x: x, y: y, w: w, h: h, opacity: opacity, rot: rot,
      dateStamp: dateStamp)
    ..id = id;
}

/// Background remove: safed/halka hissa transparent, ink rang badlo.
Uint8List processInk(Uint8List bytes,
    {required bool removeBg, required double threshold, Color? ink}) {
  try {
    final src = img.decodeImage(bytes);
    if (src == null) return bytes;
    final out = img.Image(width: src.width, height: src.height, numChannels: 4);
    for (final p in src) {
      final lum = (0.299 * p.r + 0.587 * p.g + 0.114 * p.b) / 255.0;
      var a = p.a.toInt();
      if (removeBg) {
        // threshold se halka = background
        final t = threshold.clamp(0.3, 0.98);
        a = lum >= t ? 0 : ((t - lum) / t * 255).clamp(0, 255).round();
        if (lum < t - 0.25) a = 255;
      }
      if (ink != null && a > 0) {
        out.setPixelRgba(p.x, p.y, (ink.r * 255).round(),
            (ink.g * 255).round(), (ink.b * 255).round(), a);
      } else {
        out.setPixelRgba(p.x, p.y, p.r.toInt(), p.g.toInt(), p.b.toInt(), a);
      }
    }
    return Uint8List.fromList(img.encodePng(out));
  } catch (_) {
    return bytes;
  }
}

Uint8List cropInset(Uint8List bytes, double inset) {
  if (inset <= 0) return bytes;
  try {
    final src = img.decodeImage(bytes);
    if (src == null) return bytes;
    final dx = (src.width * inset).round(), dy = (src.height * inset).round();
    final cropped = img.copyCrop(src,
        x: dx, y: dy,
        width: math.max(10, src.width - dx * 2),
        height: math.max(10, src.height - dy * 2));
    return Uint8List.fromList(img.encodePng(cropped));
  } catch (_) {
    return bytes;
  }
}

class ProEditorTool extends StatefulWidget {
  final ProMode mode;
  const ProEditorTool({super.key, required this.mode});
  @override
  State<ProEditorTool> createState() => _ProEditorToolState();
}

class _ProEditorToolState extends State<ProEditorTool> {
  Uint8List? bytes;
  String? name;
  int total = 0, page = 0;
  List<Size> pageSizes = [];
  final _cache = <int, Uint8List>{};
  bool busy = false;

  final texts = <_TextBox>[];
  final signs = <_SignItem>[];
  int? selText, selSign;

  // Undo/redo snapshots
  final _undo = <String>[], _redo = <String>[];

  // Watermark settings
  bool wmImage = false, wmTiled = false, wmBehind = false;
  final wmTextCtrl = TextEditingController(text: 'SHUBHAM KUMAWAT');
  double wmOpacity = 0.22, wmSize = 42, wmRot = -35, wmSpacing = 180;
  Color wmColor = Colors.grey;
  bool wmBold = true, wmItalic = false;
  int wmFont = 1, wmGrid = 4; // 0-8, 4=center
  double wmX = 0.5, wmY = 0.5, wmImgW = 0.45;
  Uint8List? wmImg;
  String wmRange = 'All';
  final wmCustomCtrl = TextEditingController(text: '1-3');

  // Page numbers
  int pnPos = 1; // 0..5 top L/C/R bottom L/C/R -> use list below
  double pnMargin = 24, pnSize = 12;
  int pnStart = 1, pnStyle = 0;
  bool pnSkipFirst = false, pnBold = false;
  Color pnColor = Colors.black;
  final pnCustomCtrl = TextEditingController();

  String get title => switch (widget.mode) {
        ProMode.addText => 'Add text',
        ProMode.sign => 'Sign',
        ProMode.watermark => 'Add watermark',
        ProMode.pageNumbers => 'Page numbers',
        ProMode.editText => 'Edit text',
      };

  FeedbackKind get kind => switch (widget.mode) {
        ProMode.addText => FeedbackKind.text,
        ProMode.sign => FeedbackKind.sign,
        ProMode.watermark => FeedbackKind.watermark,
        ProMode.pageNumbers => FeedbackKind.page,
        ProMode.editText => FeedbackKind.edit,
      };

  @override
  void initState() {
    super.initState();
    _loadFonts();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showActionFeedback(context, kind, message: title, big: false);
    });
  }

  // ---- undo ----
  String _snap() => jsonEncode({
        't': texts.map((e) => {
              'id': e.id, 'p': e.page, 'x': e.x, 'y': e.y, 'w': e.w,
              'tx': e.text, 's': e.size, 'c': e.color.toARGB32(),
              'b': e.bold, 'i': e.italic, 'u': e.underline, 'bg': e.bg,
              'bgc': e.bgColor.toARGB32(), 'f': e.font, 'a': e.align,
              'o': e.opacity, 'r': e.rot, 'wc': e.whiteCover, 'ch': e.coverH,
            }).toList(),
        's': signs.map((e) => {
              'id': e.id, 'p': e.page, 'x': e.x, 'y': e.y, 'w': e.w,
              'h': e.h, 'o': e.opacity, 'r': e.rot, 'd': e.dateStamp,
              'png': base64Encode(e.png),
            }).toList(),
      });

  void _restore(String s) {
    final m = jsonDecode(s) as Map<String, dynamic>;
    texts
      ..clear()
      ..addAll((m['t'] as List).map((j) {
        final e = _TextBox(j['p'], (j['x'] as num).toDouble(),
            (j['y'] as num).toDouble(),
            w: (j['w'] as num).toDouble(), text: j['tx'],
            size: (j['s'] as num).toDouble(), color: Color(j['c']),
            bold: j['b'], italic: j['i'], underline: j['u'], bg: j['bg'],
            bgColor: Color(j['bgc']), font: j['f'], align: j['a'],
            opacity: (j['o'] as num).toDouble(),
            rot: (j['r'] as num).toDouble(), whiteCover: j['wc'],
            coverH: (j['ch'] as num).toDouble());
        e.id = j['id'];
        return e;
      }));
    signs
      ..clear()
      ..addAll((m['s'] as List).map((j) {
        final e = _SignItem(j['p'], base64Decode(j['png']),
            x: (j['x'] as num).toDouble(), y: (j['y'] as num).toDouble(),
            w: (j['w'] as num).toDouble(), h: (j['h'] as num).toDouble(),
            opacity: (j['o'] as num).toDouble(),
            rot: (j['r'] as num).toDouble(), dateStamp: j['d']);
        e.id = j['id'];
        return e;
      }));
    selText = selSign = null;
  }

  void pushUndo() {
    _undo.add(_snap());
    if (_undo.length > 40) _undo.removeAt(0);
    _redo.clear();
  }

  void doUndo() {
    if (_undo.isEmpty) return;
    _redo.add(_snap());
    setState(() => _restore(_undo.removeLast()));
    showActionFeedback(context, FeedbackKind.tap, big: false);
  }

  void doRedo() {
    if (_redo.isEmpty) return;
    _undo.add(_snap());
    setState(() => _restore(_redo.removeLast()));
    showActionFeedback(context, FeedbackKind.tap, big: false);
  }

  // ---- PDF load / render ----
  Future<void> pick() async {
    try {
      final f = await pickPdf();
      if (f == null) return;
      final data = await f.readAsBytes();
      final doc = PdfDocument(inputBytes: data);
      final sizes = [
        for (int i = 0; i < doc.pages.count; i++) doc.pages[i].size
      ];
      final count = doc.pages.count;
      doc.dispose();
      setState(() {
        bytes = data;
        name = f.name;
        total = count;
        page = 0;
        pageSizes = sizes;
        _cache.clear();
        texts.clear();
        signs.clear();
        _undo.clear();
        _redo.clear();
      });
      showActionFeedback(context, FeedbackKind.open, big: false);
      _render(page);
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _render(int idx) async {
    if (bytes == null || _cache.containsKey(idx)) return;
    try {
      var i = 0;
      await for (final p in Printing.raster(bytes!, dpi: 130)) {
        if (i == idx) {
          _cache[idx] = await p.toPng();
          break;
        }
        i++;
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  void goPage(int p) {
    setState(() {
      page = p.clamp(0, total - 1);
      selText = selSign = null;
    });
    _render(page);
    showActionFeedback(context, FeedbackKind.page, big: false);
  }

  Size get ps => pageSizes.isEmpty ? const Size(595, 842) : pageSizes[page];

  _TextBox? get curText {
    for (final t in texts) {
      if (t.id == selText) return t;
    }
    return null;
  }

  _SignItem? get curSign {
    for (final s in signs) {
      if (s.id == selSign) return s;
    }
    return null;
  }

  // ---- Add / edit text ----
  Future<String?> _askText(String initial, String label) async {
    final ctrl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(label),
        content: TextField(
            controller: ctrl, autofocus: true, maxLines: 4,
            decoration: const InputDecoration(hintText: 'Yahan likho…')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              style: FilledButton.styleFrom(minimumSize: const Size(90, 48)),
              child: const Text('OK')),
        ],
      ),
    );
  }

  Future<void> _tapPage(Offset frac) async {
    if (widget.mode == ProMode.addText) {
      final txt = await _askText('', 'Naya text');
      if (txt == null || txt.trim().isEmpty) return;
      pushUndo();
      final t = _TextBox(page, frac.dx.clamp(0, 0.9), frac.dy.clamp(0, 0.95),
          text: txt);
      setState(() {
        texts.add(t);
        selText = t.id;
      });
      showActionFeedback(context, FeedbackKind.add, big: false);
    } else if (widget.mode == ProMode.editText) {
      // Existing text line dhoondo tap ke paas
      _TextBox? found;
      try {
        final doc = PdfDocument(inputBytes: bytes!);
        final lines = PdfTextExtractor(doc)
            .extractTextLines(startPageIndex: page, endPageIndex: page);
        doc.dispose();
        for (final ln in lines) {
          final b = ln.bounds;
          final r = Rect.fromLTWH(b.left / ps.width, b.top / ps.height,
              b.width / ps.width, b.height / ps.height);
          if (r.inflate(0.02).contains(frac)) {
            found = _TextBox(page, r.left, r.top,
                w: math.max(0.15, r.width),
                text: ln.text,
                size: ln.fontSize > 0 ? ln.fontSize : 14,
                whiteCover: true,
                coverH: math.max(0.02, r.height * 1.25));
            break;
          }
        }
      } catch (_) {}
      found ??= _TextBox(page, frac.dx.clamp(0, 0.9), frac.dy.clamp(0, 0.95),
          text: '', whiteCover: true, coverH: 0.035);
      final txt = await _askText(found.text,
          found.text.isEmpty ? 'Naya text (purana dhak jayega)' : 'Text badlo');
      if (txt == null) return;
      pushUndo();
      found.text = txt;
      setState(() {
        texts.add(found!);
        selText = found.id;
      });
      showActionFeedback(context, FeedbackKind.edit, big: false);
    } else if (widget.mode == ProMode.watermark && !wmTiled) {
      setState(() {
        wmX = frac.dx;
        wmY = frac.dy;
        wmGrid = -1;
      });
    } else {
      setState(() => selText = selSign = null);
    }
  }

  // ---- Sign banana ----
  Future<void> _addSignFlow() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Signature jodo',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            for (final (icon, label, val) in [
              (Icons.draw, 'Ungli se sign karo', 'draw'),
              (Icons.photo_library, 'Gallery se photo', 'gallery'),
              (Icons.photo_camera, 'Camera se scan', 'camera'),
              (Icons.bookmark, 'Saved signatures', 'saved'),
            ])
              ListTile(
                leading: Icon(icon, color: kPrimary),
                title: Text(label),
                onTap: () => Navigator.pop(ctx, val),
              ),
          ]),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    Uint8List? png;
    if (choice == 'draw') {
      png = await _drawSignDialog();
    } else if (choice == 'saved') {
      png = await _savedSignsDialog();
    } else {
      final picked = await ImagePicker().pickImage(
          source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
          imageQuality: 95);
      if (picked == null) return;
      final raw = await picked.readAsBytes();
      png = await _inkDialog(raw);
    }
    if (png == null || !mounted) return;
    pushUndo();
    final s = _SignItem(page, png);
    setState(() {
      signs.add(s);
      selSign = s.id;
    });
    showActionFeedback(context, FeedbackKind.sign, big: false);
  }

  Future<Uint8List?> _inkDialog(Uint8List raw) async {
    var removeBg = true;
    var thr = 0.82;
    Color? ink;
    Uint8List preview() =>
        processInk(raw, removeBg: removeBg, threshold: thr, ink: ink);
    return showDialog<Uint8List>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Background remove karo?'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                height: 140,
                decoration: BoxDecoration(
                    color: const Color(0xFFF1EAFE),
                    borderRadius: BorderRadius.circular(14)),
                child: Image.memory(preview(), fit: BoxFit.contain),
              ),
              SwitchListTile(
                title: const Text('Background remove'),
                value: removeBg,
                onChanged: (v) => setD(() => removeBg = v),
              ),
              if (removeBg) ...[
                const Text('Safai (cleanliness)'),
                Slider(
                    value: thr, min: 0.45, max: 0.97,
                    onChanged: (v) => setD(() => thr = v)),
              ],
              const Text('Ink ka rang'),
              Wrap(spacing: 8, children: [
                ChoiceChip(
                    label: const Text('Original'),
                    selected: ink == null,
                    onSelected: (_) => setD(() => ink = null)),
                for (final (label, c) in [
                  ('Black', Colors.black),
                  ('Royal Blue', const Color(0xFF1B3A8F)),
                  ('Dark Blue', const Color(0xFF0D2B6B)),
                ])
                  ChoiceChip(
                      label: Text(label),
                      selected: ink == c,
                      onSelected: (_) => setD(() => ink = c)),
              ]),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, preview()),
                style: FilledButton.styleFrom(minimumSize: const Size(90, 48)),
                child: const Text('Lagao')),
          ],
        ),
      ),
    );
  }

  Future<Uint8List?> _drawSignDialog() async {
    final strokes = <List<Offset>>[];
    var thickness = 3.5;
    var color = const Color(0xFF1B3A8F);
    final boundaryKey = GlobalKey();
    return showDialog<Uint8List>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Sign karo'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            RepaintBoundary(
              key: boundaryKey,
              child: Container(
                height: 170,
                width: 320,
                decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: const Color(0xFFD9CFF5)),
                    borderRadius: BorderRadius.circular(14)),
                child: GestureDetector(
                  onPanStart: (d) => setD(() => strokes.add([d.localPosition])),
                  onPanUpdate: (d) => setD(() => strokes.last.add(d.localPosition)),
                  child: CustomPaint(
                      painter: _StrokePainter(strokes, color, thickness),
                      size: const Size(320, 170)),
                ),
              ),
            ),
            Row(children: [
              const Text('Motaai'),
              Expanded(
                  child: Slider(
                      value: thickness, min: 1.5, max: 8,
                      onChanged: (v) => setD(() => thickness = v))),
            ]),
            Wrap(spacing: 8, children: [
              for (final c in [Colors.black, const Color(0xFF1B3A8F), const Color(0xFF066CFF)])
                GestureDetector(
                  onTap: () => setD(() => color = c),
                  child: CircleAvatar(
                      radius: 16, backgroundColor: c,
                      child: color == c
                          ? const Icon(Icons.check, color: Colors.white, size: 16)
                          : null),
                ),
              TextButton.icon(
                  onPressed: () => setD(strokes.clear),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Saaf karo')),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(90, 48)),
              onPressed: () async {
                if (strokes.isEmpty) {
                  Navigator.pop(ctx);
                  return;
                }
                try {
                  final boundary = boundaryKey.currentContext!
                      .findRenderObject() as RenderRepaintBoundary;
                  final image = await boundary.toImage(pixelRatio: 3);
                  final data =
                      await image.toByteData(format: ui.ImageByteFormat.png);
                  // Safed background transparent karo
                  final png = processInk(data!.buffer.asUint8List(),
                      removeBg: true, threshold: 0.9, ink: color);
                  if (ctx.mounted) Navigator.pop(ctx, png);
                } catch (_) {
                  if (ctx.mounted) Navigator.pop(ctx);
                }
              },
              child: const Text('Lagao'),
            ),
          ],
        ),
      ),
    );
  }

  Future<List<Uint8List>> _loadSavedSigns() async {
    try {
      final p = await SharedPreferences.getInstance();
      return (p.getStringList('saved_signs') ?? [])
          .map(base64Decode)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<Uint8List?> _savedSignsDialog() async {
    var saved = await _loadSavedSigns();
    if (!mounted) return null;
    return showDialog<Uint8List>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Saved signatures'),
          content: saved.isEmpty
              ? const Text(
                  'Abhi koi saved signature nahi hai. Sign lagane ke baad "Save sign" dabao, yahan aa jayega.')
              : SizedBox(
                  width: 320,
                  child: Wrap(spacing: 10, runSpacing: 10, children: [
                    for (int i = 0; i < saved.length; i++)
                      Stack(children: [
                        GestureDetector(
                          onTap: () => Navigator.pop(ctx, saved[i]),
                          child: Container(
                            width: 140, height: 70,
                            decoration: BoxDecoration(
                                color: const Color(0xFFF1EAFE),
                                borderRadius: BorderRadius.circular(12)),
                            child: Image.memory(saved[i], fit: BoxFit.contain),
                          ),
                        ),
                        Positioned(
                          right: 0, top: 0,
                          child: IconButton(
                            icon: const Icon(Icons.close, size: 18, color: Colors.red),
                            onPressed: () async {
                              saved.removeAt(i);
                              final p = await SharedPreferences.getInstance();
                              await p.setStringList('saved_signs',
                                  saved.map(base64Encode).toList());
                              setD(() {});
                            },
                          ),
                        ),
                      ]),
                  ]),
                ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Band karo')),
          ],
        ),
      ),
    );
  }

  Future<void> _saveCurrentSign() async {
    final s = curSign;
    if (s == null) return;
    final p = await SharedPreferences.getInstance();
    final list = p.getStringList('saved_signs') ?? [];
    list.add(base64Encode(s.png));
    await p.setStringList('saved_signs', list.take(12).toList());
    if (mounted) {
      showActionFeedback(context, FeedbackKind.save,
          message: 'Signature save ho gaya', big: false);
    }
  }

  // ---- Save / embed ----
  bool _wmPageApplies(int i) {
    switch (wmRange) {
      case 'Current':
        return i == page;
      case 'Odd':
        return i.isEven;
      case 'Even':
        return i.isOdd;
      case 'Custom':
        return _parseRange(wmCustomCtrl.text, total).contains(i);
      default:
        return true;
    }
  }

  Set<int> _parseRange(String s, int total) {
    final out = <int>{};
    for (final part in s.split(',')) {
      final t = part.trim();
      if (t.contains('-')) {
        final ab = t.split('-');
        final a = int.tryParse(ab.first.trim()) ?? 1;
        final b = int.tryParse(ab.last.trim()) ?? a;
        for (var i = a; i <= b; i++) {
          if (i >= 1 && i <= total) out.add(i - 1);
        }
      } else {
        final v = int.tryParse(t);
        if (v != null && v >= 1 && v <= total) out.add(v - 1);
      }
    }
    return out;
  }

  String _pnText(int i) {
    final n = pnStart + i;
    return switch (pnStyle) {
      0 => '$n / $total',
      1 => 'Page $n',
      2 => '$n',
      _ => 'Page $n of $total',
    };
  }

  Future<void> save() async {
    if (bytes == null) return;
    setState(() => busy = true);
    try {
      await _loadFonts();
      final doc = PdfDocument(inputBytes: bytes!);
      final dateStr =
          '${DateTime.now().day}/${DateTime.now().month}/${DateTime.now().year}';
      for (int i = 0; i < doc.pages.count; i++) {
        final pg = doc.pages[i];
        final g = pg.graphics;
        final size = pg.getClientSize();
        double X(double f) => f * size.width;
        double Y(double f) => f * size.height;

        // Watermark
        if (widget.mode == ProMode.watermark && _wmPageApplies(i)) {
          final op = wmBehind ? wmOpacity * 0.55 : wmOpacity;
          void drawWm(double cx, double cy) {
            g.save();
            g.setTransparency(op.clamp(0.03, 1));
            g.translateTransform(cx, cy);
            g.rotateTransform(wmRot);
            if (wmImage && wmImg != null) {
              final w = size.width * wmImgW;
              g.drawImage(PdfBitmap(wmImg!),
                  Rect.fromLTWH(-w / 2, -w * 0.32, w, w * 0.64));
            } else {
              g.drawString(
                wmTextCtrl.text.trim().isEmpty
                    ? 'SHUBHAM KUMAWAT'
                    : wmTextCtrl.text.trim(),
                _pdfFont(wmFont, wmSize, bold: wmBold, italic: wmItalic),
                brush: PdfSolidBrush(_pc(wmColor)),
                bounds: Rect.fromLTWH(-size.width / 2, -wmSize * 0.7,
                    size.width, wmSize * 1.4),
                format: PdfStringFormat(
                    alignment: PdfTextAlignment.center,
                    lineAlignment: PdfVerticalAlignment.middle),
              );
            }
            g.restore();
          }

          if (wmTiled) {
            for (double y = wmSpacing / 2; y < size.height + wmSpacing; y += wmSpacing) {
              for (double x = wmSpacing / 2; x < size.width + wmSpacing; x += wmSpacing) {
                drawWm(x, y);
              }
            }
          } else if (wmGrid >= 0) {
            final gx = (wmGrid % 3) / 2, gy = (wmGrid ~/ 3) / 2;
            drawWm(size.width * (0.18 + gx * 0.64),
                size.height * (0.14 + gy * 0.72));
          } else {
            drawWm(X(wmX), Y(wmY));
          }
        }

        // Page numbers
        if (widget.mode == ProMode.pageNumbers) {
          final custom = pnCustomCtrl.text.trim();
          final applies = custom.isNotEmpty
              ? _parseRange(custom, total).contains(i)
              : !(pnSkipFirst && i == 0);
          if (applies) {
            final top = pnPos < 3;
            final col = pnPos % 3; // 0 left 1 center 2 right
            final align = [PdfTextAlignment.left, PdfTextAlignment.center,
                PdfTextAlignment.right][col];
            g.save();
            g.drawString(
              _pnText(i),
              _pdfFont(1, pnSize, bold: pnBold),
              brush: PdfSolidBrush(_pc(pnColor)),
              bounds: Rect.fromLTWH(pnMargin,
                  top ? pnMargin : size.height - pnMargin - pnSize * 1.4,
                  size.width - pnMargin * 2, pnSize * 1.4),
              format: PdfStringFormat(alignment: align),
            );
            g.restore();
          }
        }

        // Text boxes (Add / Edit)
        for (final t in texts.where((e) => e.page == i)) {
          if (t.whiteCover) {
            g.save();
            g.drawRectangle(
                brush: PdfSolidBrush(PdfColor(255, 255, 255)),
                bounds: Rect.fromLTWH(X(t.x) - 2, Y(t.y) - 2,
                    X(t.w) + 6, Y(t.coverH) + 6));
            g.restore();
          }
          if (t.text.trim().isEmpty) continue;
          g.save();
          g.setTransparency(t.opacity.clamp(0.05, 1));
          final cx = X(t.x) + X(t.w) / 2, cy = Y(t.y) + t.size * 0.7;
          g.translateTransform(cx, cy);
          g.rotateTransform(t.rot);
          if (t.bg) {
            g.drawRectangle(
                brush: PdfSolidBrush(_pc(t.bgColor)),
                bounds: Rect.fromLTWH(-X(t.w) / 2 - 4, -t.size * 0.75,
                    X(t.w) + 8, t.size * 1.55));
          }
          g.drawString(
            t.text,
            _pdfFont(t.font, t.size,
                bold: t.bold, italic: t.italic, underline: t.underline),
            brush: PdfSolidBrush(_pc(t.color)),
            bounds: Rect.fromLTWH(-X(t.w) / 2, -t.size * 0.7, X(t.w),
                t.size * 4),
            format: PdfStringFormat(
                alignment: [
              PdfTextAlignment.left,
              PdfTextAlignment.center,
              PdfTextAlignment.right
            ][t.align]),
          );
          g.restore();
        }

        // Signatures
        for (final s in signs.where((e) => e.page == i)) {
          g.save();
          g.setTransparency(s.opacity.clamp(0.05, 1));
          final cx = X(s.x) + X(s.w) / 2, cy = Y(s.y) + Y(s.h) / 2;
          g.translateTransform(cx, cy);
          g.rotateTransform(s.rot);
          g.drawImage(PdfBitmap(s.png),
              Rect.fromLTWH(-X(s.w) / 2, -Y(s.h) / 2, X(s.w), Y(s.h)));
          if (s.dateStamp) {
            g.setTransparency(1);
            g.drawString(dateStr, _pdfFont(1, 10),
                brush: PdfSolidBrush(PdfColor(40, 40, 40)),
                bounds: Rect.fromLTWH(-X(s.w) / 2, Y(s.h) / 2 + 2, X(s.w), 16),
                format:
                    PdfStringFormat(alignment: PdfTextAlignment.center));
          }
          g.restore();
        }
      }
      final out = Uint8List.fromList(await doc.save());
      doc.dispose();
      if (!mounted) return;
      showActionFeedback(context, FeedbackKind.save, message: 'Save karo');
      await saveSmart(context,
          bytes: out,
          name: (name ?? 'document.pdf')
              .replaceAll(RegExp(r'\.pdf$', caseSensitive: false), ''),
          pages: total,
          initialWatermark:
              widget.mode == ProMode.watermark ? false : null);
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // ---- Preview overlay widgets ----
  Widget _textOverlay(_TextBox t, double W, double H) {
    final scale = W / ps.width;
    final sel = selText == t.id;
    return Positioned(
      left: t.x * W,
      top: t.y * H,
      width: t.w * W,
      child: GestureDetector(
        onTap: () => setState(() {
          selText = t.id;
          selSign = null;
        }),
        onDoubleTap: () async {
          final txt = await _askText(t.text, 'Text badlo');
          if (txt != null) {
            pushUndo();
            setState(() => t.text = txt);
          }
        },
        onPanStart: (_) => pushUndo(),
        onPanUpdate: (d) => setState(() {
          t.x = (t.x + d.delta.dx / W).clamp(0, 0.97);
          t.y = (t.y + d.delta.dy / H).clamp(0, 0.97);
        }),
        child: Transform.rotate(
          angle: t.rot * math.pi / 180,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
            decoration: BoxDecoration(
              color: t.whiteCover
                  ? Colors.white
                  : (t.bg ? t.bgColor.withValues(alpha: 0.85) : null),
              border: sel
                  ? Border.all(color: kPrimary, width: 1.6)
                  : Border.all(color: Colors.transparent),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Opacity(
              opacity: t.opacity.clamp(0.05, 1),
              child: Text(
                t.text.isEmpty ? '(khaali)' : t.text,
                textAlign: [TextAlign.left, TextAlign.center, TextAlign.right][t.align],
                style: TextStyle(
                  fontFamily: _fonts[t.font].family,
                  fontSize: math.max(7, t.size * scale),
                  color: t.color,
                  fontWeight: t.bold ? FontWeight.bold : FontWeight.normal,
                  fontStyle: t.italic ? FontStyle.italic : FontStyle.normal,
                  decoration:
                      t.underline ? TextDecoration.underline : TextDecoration.none,
                  height: 1.15,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _signOverlay(_SignItem s, double W, double H) {
    final sel = selSign == s.id;
    return Positioned(
      left: s.x * W,
      top: s.y * H,
      width: s.w * W,
      height: s.h * H,
      child: GestureDetector(
        onTap: () => setState(() {
          selSign = s.id;
          selText = null;
        }),
        onPanStart: (_) => pushUndo(),
        onPanUpdate: (d) => setState(() {
          s.x = (s.x + d.delta.dx / W).clamp(0, 0.97);
          s.y = (s.y + d.delta.dy / H).clamp(0, 0.97);
        }),
        child: Transform.rotate(
          angle: s.rot * math.pi / 180,
          child: Container(
            decoration: BoxDecoration(
              border: sel
                  ? Border.all(color: const Color(0xFFE1306C), width: 1.6)
                  : Border.all(color: Colors.transparent),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Stack(children: [
              Positioned.fill(
                child: Opacity(
                    opacity: s.opacity.clamp(0.05, 1),
                    child: Image.memory(s.png, fit: BoxFit.fill)),
              ),
              if (s.dateStamp)
                Positioned(
                  left: 0, right: 0, bottom: -2,
                  child: Text(
                    '${DateTime.now().day}/${DateTime.now().month}/${DateTime.now().year}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 10, color: Colors.black87),
                  ),
                ),
              if (sel)
                Positioned(
                  right: 0, bottom: 0,
                  child: GestureDetector(
                    onPanStart: (_) => pushUndo(),
                    onPanUpdate: (d) => setState(() {
                      s.w = (s.w + d.delta.dx / W).clamp(0.08, 0.95);
                      s.h = (s.h + d.delta.dy / H).clamp(0.03, 0.8);
                    }),
                    child: const CircleAvatar(
                        radius: 11,
                        backgroundColor: Color(0xFFE1306C),
                        child: Icon(Icons.open_in_full,
                            size: 12, color: Colors.white)),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _preview() {
    final imgBytes = _cache[page];
    return LayoutBuilder(builder: (ctx, c) {
      final W = c.maxWidth;
      final H = W * ps.height / ps.width;
      return GestureDetector(
        onTapUp: (d) =>
            _tapPage(Offset(d.localPosition.dx / W, d.localPosition.dy / H)),
        child: Container(
          width: W,
          height: H,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            boxShadow: const [
              BoxShadow(color: Color(0xFFE8DFF5), blurRadius: 14, offset: Offset(0, 4))
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Stack(children: [
              Positioned.fill(
                child: imgBytes == null
                    ? const Center(child: CircularProgressIndicator())
                    : Image.memory(imgBytes, fit: BoxFit.fill, gaplessPlayback: true),
              ),
              // Watermark preview
              if (widget.mode == ProMode.watermark && _wmPageApplies(page))
                ..._wmPreview(W, H),
              // Page number preview
              if (widget.mode == ProMode.pageNumbers) _pnPreview(W, H),
              for (final t in texts.where((e) => e.page == page))
                _textOverlay(t, W, H),
              for (final s in signs.where((e) => e.page == page))
                _signOverlay(s, W, H),
            ]),
          ),
        ),
      );
    });
  }

  List<Widget> _wmPreview(double W, double H) {
    final scale = W / ps.width;
    Widget one(double cx, double cy) => Positioned(
          left: cx - W / 2,
          top: cy - 30,
          width: W,
          child: IgnorePointer(
            child: Transform.rotate(
              angle: wmRot * math.pi / 180,
              child: Opacity(
                opacity: (wmBehind ? wmOpacity * 0.55 : wmOpacity).clamp(0.03, 1),
                child: wmImage && wmImg != null
                    ? Center(
                        child: Image.memory(wmImg!,
                            width: W * wmImgW, fit: BoxFit.contain))
                    : Text(
                        wmTextCtrl.text.trim().isEmpty
                            ? 'SHUBHAM KUMAWAT'
                            : wmTextCtrl.text.trim(),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: _fonts[wmFont].family,
                          fontSize: wmSize * scale,
                          color: wmColor,
                          fontWeight: wmBold ? FontWeight.bold : FontWeight.normal,
                          fontStyle:
                              wmItalic ? FontStyle.italic : FontStyle.normal,
                        ),
                      ),
              ),
            ),
          ),
        );
    if (wmTiled) {
      final step = wmSpacing * scale;
      return [
        for (double y = step / 2; y < H + step; y += step)
          for (double x = step / 2; x < W + step; x += step) one(x, y),
      ];
    }
    if (wmGrid >= 0) {
      final gx = (wmGrid % 3) / 2, gy = (wmGrid ~/ 3) / 2;
      return [one(W * (0.18 + gx * 0.64), H * (0.14 + gy * 0.72))];
    }
    return [one(W * wmX, H * wmY)];
  }

  Widget _pnPreview(double W, double H) {
    final scale = W / ps.width;
    final custom = pnCustomCtrl.text.trim();
    final applies = custom.isNotEmpty
        ? _parseRange(custom, total).contains(page)
        : !(pnSkipFirst && page == 0);
    if (!applies) return const SizedBox.shrink();
    final top = pnPos < 3;
    final col = pnPos % 3;
    return Positioned(
      left: pnMargin * scale,
      right: pnMargin * scale,
      top: top ? pnMargin * scale : null,
      bottom: top ? null : pnMargin * scale,
      child: IgnorePointer(
        child: Text(_pnText(page),
            textAlign: [TextAlign.left, TextAlign.center, TextAlign.right][col],
            style: TextStyle(
                fontSize: pnSize * scale,
                color: pnColor,
                fontWeight: pnBold ? FontWeight.bold : FontWeight.normal)),
      ),
    );
  }

  // ---- Bottom panels ----
  Widget _chip(String label, bool sel, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 8, bottom: 6),
        child: ChoiceChip(
            label: Text(label), selected: sel, onSelected: (_) => onTap()),
      );

  Widget _colorRow(Color cur, ValueChanged<Color> onPick) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final c in _palette)
            GestureDetector(
              onTap: () {
                onPick(c);
                showActionFeedback(context, FeedbackKind.tap, big: false);
              },
              child: CircleAvatar(
                radius: 16,
                backgroundColor: c,
                child: cur == c
                    ? Icon(Icons.check,
                        size: 16,
                        color: c == Colors.white ? Colors.black : Colors.white)
                    : null,
              ),
            ),
        ],
      );

  Widget _slider(String label, double v, double min, double max,
          ValueChanged<double> onChanged, {String? suffix}) =>
      Row(children: [
        SizedBox(width: 108, child: Text(label, style: const TextStyle(fontSize: 13))),
        Expanded(
            child: Slider(value: v.clamp(min, max), min: min, max: max, onChanged: onChanged)),
        SizedBox(
            width: 52,
            child: Text('${v.round()}${suffix ?? ''}',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
      ]);

  Widget _textPanel() {
    final t = curText;
    if (t == null) {
      return Text(
        widget.mode == ProMode.editText
            ? 'Page par purane text par tap karo — wo badal jayega. Khaali jagah tap karne se safed dabba + naya text lagega. Note: purana text file ke andar rehta hai, secret chhupane ke liye mat use karo.'
            : 'Page par jahan text chahiye wahan tap karo. Text ko drag karke ghumao, double-tap se badlo.',
        style: const TextStyle(color: kMuted),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(children: [
        _chip('✏️ Badlo', false, () async {
          final txt = await _askText(t.text, 'Text badlo');
          if (txt != null) {
            pushUndo();
            setState(() => t.text = txt);
          }
        }),
        _chip('B Bold', t.bold, () => setState(() => t.bold = !t.bold)),
        _chip('I Italic', t.italic, () => setState(() => t.italic = !t.italic)),
        _chip('U Underline', t.underline,
            () => setState(() => t.underline = !t.underline)),
        _chip('Background', t.bg, () => setState(() => t.bg = !t.bg)),
        _chip('Copy', false, () {
          pushUndo();
          final c = t.clone()
            ..id = _nextId++
            ..x = (t.x + 0.04).clamp(0, 0.95)
            ..y = (t.y + 0.04).clamp(0, 0.95);
          setState(() {
            texts.add(c);
            selText = c.id;
          });
          showActionFeedback(context, FeedbackKind.add, big: false);
        }),
        _chip('🗑 Delete', false, () {
          pushUndo();
          setState(() {
            texts.remove(t);
            selText = null;
          });
          showActionFeedback(context, FeedbackKind.delete, big: false);
        }),
      ]),
      _slider('Size', t.size, 8, 72, (v) => setState(() => t.size = v)),
      _slider('Chaudai', t.w * 100, 12, 95,
          (v) => setState(() => t.w = v / 100), suffix: '%'),
      _slider('Ghoomav', t.rot, -90, 90, (v) => setState(() => t.rot = v),
          suffix: '°'),
      _slider('Opacity', t.opacity * 100, 10, 100,
          (v) => setState(() => t.opacity = v / 100), suffix: '%'),
      const Text('Font', style: TextStyle(fontWeight: FontWeight.w700)),
      Wrap(children: [
        for (int i = 0; i < _fonts.length; i++)
          _chip(_fonts[i].name, t.font == i, () => setState(() => t.font = i)),
      ]),
      const Text('Alignment', style: TextStyle(fontWeight: FontWeight.w700)),
      Wrap(children: [
        for (final (i, label) in [(0, 'Left'), (1, 'Center'), (2, 'Right')])
          _chip(label, t.align == i, () => setState(() => t.align = i)),
      ]),
      const Text('Rang', style: TextStyle(fontWeight: FontWeight.w700)),
      _colorRow(t.color, (c) => setState(() => t.color = c)),
      if (t.bg) ...[
        const SizedBox(height: 8),
        const Text('Background rang', style: TextStyle(fontWeight: FontWeight.w700)),
        _colorRow(t.bgColor, (c) => setState(() => t.bgColor = c)),
      ],
    ]);
  }

  Widget _signPanel() {
    final s = curSign;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      FilledButton.icon(
        onPressed: _addSignFlow,
        icon: const Icon(Icons.add),
        label: const Text('+ Add Sign'),
      ),
      const SizedBox(height: 8),
      if (s == null)
        const Text('Sign jodo, phir drag karke jagah badlo, kone se size badlo.',
            style: TextStyle(color: kMuted))
      else ...[
        Wrap(children: [
          _chip('Date stamp', s.dateStamp,
              () => setState(() => s.dateStamp = !s.dateStamp)),
          _chip('Copy', false, () {
            pushUndo();
            final c = s.clone()
              ..id = _nextId++
              ..y = (s.y + 0.05).clamp(0, 0.95);
            setState(() {
              signs.add(c);
              selSign = c.id;
            });
          }),
          _chip('Sab pages par', false, () {
            pushUndo();
            setState(() {
              for (int i = 0; i < total; i++) {
                if (i == s.page) continue;
                signs.add(s.clone()
                  ..id = _nextId++
                  ..page = i);
              }
            });
            showActionFeedback(context, FeedbackKind.success,
                message: 'Sab pages par lag gaya', big: false);
          }),
          _chip('💾 Save sign', false, _saveCurrentSign),
          _chip('✂️ Crop', false, () async {
            var inset = 0.1;
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => StatefulBuilder(
                builder: (ctx, setD) => AlertDialog(
                  title: const Text('Kinare kaato'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    Image.memory(cropInset(s.png, inset), height: 110),
                    Slider(
                        value: inset, min: 0, max: 0.4,
                        onChanged: (v) => setD(() => inset = v)),
                  ]),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        style: FilledButton.styleFrom(minimumSize: const Size(90, 48)),
                        child: const Text('Kaato')),
                  ],
                ),
              ),
            );
            if (ok == true) {
              pushUndo();
              setState(() => s.png = cropInset(s.png, inset));
            }
          }),
          _chip('🗑 Delete', false, () {
            pushUndo();
            setState(() {
              signs.remove(s);
              selSign = null;
            });
            showActionFeedback(context, FeedbackKind.delete, big: false);
          }),
        ]),
        _slider('Chaudai', s.w * 100, 10, 95,
            (v) => setState(() => s.w = v / 100), suffix: '%'),
        _slider('Unchai', s.h * 100, 3, 60,
            (v) => setState(() => s.h = v / 100), suffix: '%'),
        _slider('Ghoomav', s.rot, -90, 90, (v) => setState(() => s.rot = v),
            suffix: '°'),
        _slider('Opacity', s.opacity * 100, 10, 100,
            (v) => setState(() => s.opacity = v / 100), suffix: '%'),
      ],
    ]);
  }

  Widget _wmPanel() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(children: [
        _chip('Text watermark', !wmImage, () => setState(() => wmImage = false)),
        _chip('Photo / Logo', wmImage, () async {
          if (wmImg == null) {
            final picked = await ImagePicker()
                .pickImage(source: ImageSource.gallery, imageQuality: 95);
            if (picked == null) return;
            final raw = await picked.readAsBytes();
            if (!mounted) return;
            final processed = await _inkDialog(raw);
            if (processed == null) return;
            setState(() => wmImg = processed);
          }
          setState(() => wmImage = true);
        }),
        if (wmImage)
          _chip('Photo badlo', false, () async {
            final picked = await ImagePicker()
                .pickImage(source: ImageSource.gallery, imageQuality: 95);
            if (picked == null || !mounted) return;
            final processed = await _inkDialog(await picked.readAsBytes());
            if (processed != null) setState(() => wmImg = processed);
          }),
      ]),
      if (!wmImage) ...[
        TextField(
          controller: wmTextCtrl,
          decoration: const InputDecoration(labelText: 'Watermark text'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        Wrap(children: [
          for (int i = 0; i < _fonts.length; i++)
            _chip(_fonts[i].name, wmFont == i, () => setState(() => wmFont = i)),
          _chip('B Bold', wmBold, () => setState(() => wmBold = !wmBold)),
          _chip('I Italic', wmItalic, () => setState(() => wmItalic = !wmItalic)),
        ]),
        _colorRow(wmColor, (c) => setState(() => wmColor = c)),
        const SizedBox(height: 6),
      ],
      _slider('Opacity', wmOpacity * 100, 5, 100,
          (v) => setState(() => wmOpacity = v / 100), suffix: '%'),
      if (!wmImage)
        _slider('Size', wmSize, 14, 90, (v) => setState(() => wmSize = v))
      else
        _slider('Photo size', wmImgW * 100, 15, 90,
            (v) => setState(() => wmImgW = v / 100), suffix: '%'),
      _slider('Ghoomav', wmRot, -90, 90, (v) => setState(() => wmRot = v),
          suffix: '°'),
      Wrap(children: [
        _chip('-45°', wmRot == -45, () => setState(() => wmRot = -45)),
        _chip('45°', wmRot == 45, () => setState(() => wmRot = 45)),
        _chip('0°', wmRot == 0, () => setState(() => wmRot = 0)),
        _chip('Single', !wmTiled, () => setState(() => wmTiled = false)),
        _chip('Tiled (baar-baar)', wmTiled, () => setState(() => wmTiled = true)),
        _chip('Upar (Over)', !wmBehind, () => setState(() => wmBehind = false)),
        _chip('Peeche (halka)', wmBehind, () => setState(() => wmBehind = true)),
      ]),
      if (wmTiled)
        _slider('Doori (spacing)', wmSpacing, 90, 340,
            (v) => setState(() => wmSpacing = v))
      else ...[
        const Text('Jagah (ya page par tap karo)',
            style: TextStyle(fontWeight: FontWeight.w700)),
        SizedBox(
          width: 150,
          child: GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (int i = 0; i < 9; i++)
                InkWell(
                  onTap: () => setState(() => wmGrid = i),
                  child: Container(
                    margin: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: wmGrid == i
                          ? kPrimary
                          : const Color(0xFFEAF2FF),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(Icons.circle,
                        size: 10,
                        color: wmGrid == i ? Colors.white : kMuted),
                  ),
                ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 8),
      const Text('Kaun se pages', style: TextStyle(fontWeight: FontWeight.w700)),
      Wrap(children: [
        for (final r in ['All', 'Current', 'Odd', 'Even', 'Custom'])
          _chip(r, wmRange == r, () => setState(() => wmRange = r)),
      ]),
      if (wmRange == 'Custom')
        TextField(
          controller: wmCustomCtrl,
          decoration: const InputDecoration(
              labelText: 'Pages (jaise 2-10 ya 1,3,5)'),
          onChanged: (_) => setState(() {}),
        ),
    ]);
  }

  Widget _pnPanel() {
    const posLabels = [
      'Upar Left', 'Upar Center', 'Upar Right',
      'Neeche Left', 'Neeche Center', 'Neeche Right'
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Jagah', style: TextStyle(fontWeight: FontWeight.w700)),
      Wrap(children: [
        for (int i = 0; i < 6; i++)
          _chip(posLabels[i], pnPos == i, () => setState(() => pnPos = i)),
      ]),
      const Text('Style', style: TextStyle(fontWeight: FontWeight.w700)),
      Wrap(children: [
        for (final (i, label) in [
          (0, '1 / N'), (1, 'Page 1'), (2, '1'), (3, 'Page 1 of N')
        ])
          _chip(label, pnStyle == i, () => setState(() => pnStyle = i)),
        _chip('B Bold', pnBold, () => setState(() => pnBold = !pnBold)),
        _chip('Pehla page chhodo', pnSkipFirst,
            () => setState(() => pnSkipFirst = !pnSkipFirst)),
      ]),
      Row(children: [
        const Text('Start from: ', style: TextStyle(fontWeight: FontWeight.w700)),
        IconButton(
            onPressed: () => setState(() => pnStart = math.max(0, pnStart - 1)),
            icon: const Icon(Icons.remove_circle_outline, color: kPrimary)),
        Text('$pnStart',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        IconButton(
            onPressed: () => setState(() => pnStart++),
            icon: const Icon(Icons.add_circle_outline, color: kPrimary)),
      ]),
      _slider('Kinare se doori', pnMargin, 8, 80,
          (v) => setState(() => pnMargin = v)),
      _slider('Size', pnSize, 8, 36, (v) => setState(() => pnSize = v)),
      const Text('Rang', style: TextStyle(fontWeight: FontWeight.w700)),
      _colorRow(pnColor, (c) => setState(() => pnColor = c)),
      const SizedBox(height: 8),
      TextField(
        controller: pnCustomCtrl,
        decoration: const InputDecoration(
            labelText: 'Sirf in pages par (khaali = sab, jaise 2-10)'),
        onChanged: (_) => setState(() {}),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
              tooltip: 'Undo',
              onPressed: _undo.isEmpty ? null : doUndo,
              icon: const Icon(Icons.undo)),
          IconButton(
              tooltip: 'Redo',
              onPressed: _redo.isEmpty ? null : doRedo,
              icon: const Icon(Icons.redo)),
        ],
      ),
      body: PastelBackground(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            pdfPickerCard(name, total, pick),
            if (bytes != null) ...[
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                      onPressed: page > 0 ? () => goPage(page - 1) : null,
                      icon: const Icon(Icons.chevron_left, color: kPrimary)),
                  Text('Page ${page + 1} / $total',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  IconButton(
                      onPressed:
                          page < total - 1 ? () => goPage(page + 1) : null,
                      icon: const Icon(Icons.chevron_right, color: kPrimary)),
                ],
              ),
              _preview(),
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: switch (widget.mode) {
                    ProMode.addText || ProMode.editText => _textPanel(),
                    ProMode.sign => _signPanel(),
                    ProMode.watermark => _wmPanel(),
                    ProMode.pageNumbers => _pnPanel(),
                  },
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: busy ? null : save,
                icon: busy
                    ? const SizedBox(
                        width: 20, height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2.4, color: Colors.white))
                    : const Icon(Icons.save),
                label: Text(busy ? 'Ban raha hai…' : 'Save karo'),
              ),
              const SizedBox(height: 8),
              const Center(
                child: Text(
                  'Save par Smart Save khulega — Original / Copy, WhatsApp, Gallery sab milega.',
                  style: TextStyle(color: kMuted, fontSize: 12),
                  textAlign: TextAlign.center,
                ),
              ),
            ] else
              const Padding(
                padding: EdgeInsets.only(top: 24),
                child: Center(
                  child: Text('Pehle PDF chuno, phir live preview me kaam karo.',
                      style: TextStyle(color: kMuted)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _StrokePainter extends CustomPainter {
  final List<List<Offset>> strokes;
  final Color color;
  final double thickness;
  _StrokePainter(this.strokes, this.color, this.thickness);
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final s in strokes) {
      if (s.length == 1) {
        canvas.drawCircle(s.first, thickness / 2, Paint()..color = color);
      } else {
        final path = Path()..moveTo(s.first.dx, s.first.dy);
        for (final p in s.skip(1)) {
          path.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StrokePainter old) => true;
}
