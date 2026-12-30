import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'errors.dart';
import 'feedback.dart';
import 'settings.dart';
import 'theme.dart';
import 'utils.dart' show addWatermark, safeName;

/// Part 11: Universal Smart Save sheet.
/// Har tool / reader se save karte waqt yahi sheet khulti hai:
/// naam, PDF/IMAGE, password, compress %, watermark, page size,
/// long image, aur seedhe WhatsApp/Telegram/Gallery/Private/Drive actions.
const _galleryChannel = MethodChannel('pdf_tools_shubh/gallery');
const _shareChannel = MethodChannel('pdf_tools_shubh/share');

String fmtSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
}

Future<void> saveSmart(
  BuildContext context, {
  required Uint8List bytes,
  required String name,
  int? pages,
  String? originalUri,
  bool? initialWatermark,
  bool initialImage = false,
  bool initialLong = false,
}) async {
  if (!context.mounted) return;
  var pageCount = pages ?? 0;
  if (pageCount == 0) {
    try {
      final d = PdfDocument(inputBytes: bytes);
      pageCount = d.pages.count;
      d.dispose();
    } catch (_) {}
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (_) => _SmartSaveSheet(
      bytes: bytes,
      name: name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), ''),
      pages: pageCount,
      originalUri: originalUri,
      initialWatermark: initialWatermark,
      initialImage: initialImage,
      initialLong: initialLong,
    ),
  );
}

enum _Dest { whatsapp, telegram, storage, privateFolder, more, original, copy, app }

class _SmartSaveSheet extends StatefulWidget {
  final Uint8List bytes;
  final String name;
  final int pages;
  final String? originalUri;
  final bool? initialWatermark;
  final bool initialImage;
  final bool initialLong;
  const _SmartSaveSheet({
    required this.bytes,
    required this.name,
    required this.pages,
    this.originalUri,
    this.initialWatermark,
    this.initialImage = false,
    this.initialLong = false,
  });
  @override
  State<_SmartSaveSheet> createState() => _SmartSaveSheetState();
}

class _SmartSaveSheetState extends State<_SmartSaveSheet> {
  late final nameCtrl = TextEditingController(text: widget.name);
  final passCtrl = TextEditingController();
  bool image = false;
  bool longImage = false;
  bool passwordOn = false;
  bool compressOn = false;
  double compressPct = 50;
  bool watermark = true;
  String pageSize = 'Auto';
  bool busy = false;
  String? status;

  @override
  void initState() {
    super.initState();
    image = widget.initialImage;
    longImage = widget.initialLong;
    watermark = widget.initialWatermark ?? AppSettings.watermarkOn.value;
  }

  int get estBytes {
    var est = widget.bytes.length.toDouble();
    if (image) {
      // Rough: har page JPG ~180KB (150dpi), long image thoda kam.
      est = math.max(1, widget.pages) * 180 * 1024 * (longImage ? 0.8 : 1);
    }
    if (compressOn) est *= (1 - compressPct / 100 * 0.75);
    return est.round();
  }

  String get fileName => safeName(nameCtrl.text.trim().isEmpty
      ? 'document'
      : nameCtrl.text.trim());

  void _setStatus(String s) {
    if (mounted) setState(() => status = s);
  }

  /// PDF bytes ko chune hue options ke hisaab se taiyaar karo.
  Future<Uint8List> _processPdf() async {
    var bytes = widget.bytes;
    // Compress: pages ko JPG bana kar dobara PDF (text select nahi hoga).
    if (compressOn && compressPct >= 10) {
      _setStatus(AppSettings.t('Compress ho raha hai…', 'Compressing…'));
      final dpi = (170 - compressPct).clamp(60, 160).toDouble();
      final quality = (95 - compressPct * 0.8).round().clamp(15, 92);
      final src = PdfDocument(inputBytes: bytes);
      final sizes = [for (var i = 0; i < src.pages.count; i++) src.pages[i].size];
      src.dispose();
      final out = PdfDocument();
      out.pageSettings.margins.all = 0;
      var i = 0;
      await for (final page in Printing.raster(bytes, dpi: dpi)) {
        final png = await page.toPng();
        final decoded = img.decodeImage(png);
        if (decoded == null) continue;
        final jpg = img.encodeJpg(decoded, quality: quality);
        final size = i < sizes.length ? sizes[i] : PdfPageSize.a4;
        final section = out.sections!.add();
        section.pageSettings.size = size;
        section.pageSettings.margins.all = 0;
        final p = section.pages.add();
        p.graphics.drawImage(PdfBitmap(jpg), Rect.fromLTWH(0, 0, size.width, size.height));
        i++;
        _setStatus('${AppSettings.t('Compress', 'Compressing')} $i / ${widget.pages}');
      }
      bytes = Uint8List.fromList(await out.save());
      out.dispose();
    }
    // Page size badlo (Auto = original).
    if (pageSize != 'Auto') {
      final target = switch (pageSize) {
        'A4' => const Size(595, 842),
        'Letter' => const Size(612, 792),
        _ => const Size(612, 1008), // Legal
      };
      final src = PdfDocument(inputBytes: bytes);
      final out = PdfDocument();
      for (var i = 0; i < src.pages.count; i++) {
        final page = src.pages[i];
        final section = out.sections!.add();
        section.pageSettings.size = target;
        section.pageSettings.margins.all = 0;
        final p = section.pages.add();
        final scale = math.min(target.width / page.size.width,
            target.height / page.size.height);
        final w = page.size.width * scale;
        final h = page.size.height * scale;
        p.graphics.drawPdfTemplate(page.createTemplate(),
            Offset((target.width - w) / 2, (target.height - h) / 2), Size(w, h));
      }
      bytes = Uint8List.fromList(await out.save());
      out.dispose();
      src.dispose();
    }
    // Watermark + password ek hi document par.
    if (watermark || (passwordOn && passCtrl.text.isNotEmpty)) {
      final doc = PdfDocument(inputBytes: bytes);
      if (watermark) await addWatermark(doc);
      if (passwordOn && passCtrl.text.isNotEmpty) {
        doc.security.userPassword = passCtrl.text;
        doc.security.ownerPassword = passCtrl.text;
        doc.security.algorithm = PdfEncryptionAlgorithm.aesx256Bit;
      }
      bytes = Uint8List.fromList(await doc.save());
      doc.dispose();
    }
    return bytes;
  }

  Future<File> _cacheFile(Uint8List bytes, String name) async {
    // Cache me rakho taaki share ke baad junk copies na banein.
    final tmp = await getTemporaryDirectory();
    final dir = Directory('${tmp.path}/smartshare');
    if (await dir.exists()) {
      await for (final e in dir.list()) {
        try { await e.delete(recursive: true); } catch (_) {}
      }
    } else {
      await dir.create(recursive: true);
    }
    final f = File('${dir.path}/$name');
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }

  /// IMAGE mode: page-by-page streaming JPG -> Gallery.
  /// Long image: hisso me bant kar (huge PDF par bhi freeze nahi).
  Future<int> _saveImagesToGallery(Uint8List pdfBytes) async {
    final quality = compressOn
        ? (100 - compressPct * 0.7).round().clamp(30, 100)
        : 100;
    var saved = 0;
    if (!longImage) {
      var i = 0;
      await for (final page in Printing.raster(pdfBytes, dpi: 150)) {
        i++;
        final decoded = img.decodeImage(await page.toPng());
        if (decoded == null) continue;
        final jpg = img.encodeJpg(decoded, quality: quality);
        final seq = i.toString().padLeft(3, '0');
        await _galleryChannel.invokeMethod('saveImage', {
          'bytes': Uint8List.fromList(jpg),
          'name': '$fileName-$seq.jpg',
          'folder': fileName,
        });
        saved++;
        _setStatus('$saved / ${widget.pages} ${AppSettings.t('pages Gallery me save hue', 'pages saved to Gallery')}');
      }
      return saved;
    }
    // Long image parts.
    const width = 1080;
    const maxHeight = 10000;
    img.Image? canvas;
    var y = 0;
    var part = 0;
    Future<void> flush() async {
      if (canvas == null || y == 0) return;
      part++;
      final jpg = img.encodeJpg(canvas!, quality: quality);
      await _galleryChannel.invokeMethod('saveImage', {
        'bytes': Uint8List.fromList(jpg),
        'name': '$fileName-long-${part.toString().padLeft(2, '0')}.jpg',
        'folder': 'Long Images',
      });
      saved++;
      canvas = null;
      y = 0;
    }

    var i = 0;
    await for (final page in Printing.raster(pdfBytes, dpi: 130)) {
      i++;
      var decoded = img.decodeImage(await page.toPng());
      if (decoded == null) continue;
      if (decoded.width != width) {
        decoded = img.copyResize(decoded, width: width);
      }
      if (canvas != null && y + decoded.height > maxHeight) await flush();
      canvas ??= img.Image(width: width, height: maxHeight);
      img.compositeImage(canvas!, decoded, dstY: y);
      y += decoded.height;
      _setStatus('${AppSettings.t('Long image ban rahi hai', 'Making long image')} $i / ${widget.pages}');
    }
    // Aakhri hissa crop karke save karo.
    if (canvas != null && y > 0) {
      canvas = img.copyCrop(canvas!, x: 0, y: 0, width: width, height: y);
      await flush();
    }
    return saved;
  }

  Future<void> _act(_Dest dest) async {
    if (busy) return;
    if (passwordOn && !image && passCtrl.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppSettings.t(
              'Password likho, ya password band karo',
              'Type a password or turn password off'))));
      return;
    }
    setState(() { busy = true; status = null; });
    try {
      final pdfBytes = await _processPdf();
      switch (dest) {
        case _Dest.storage:
          if (image) {
            final n = await _saveImagesToGallery(pdfBytes);
            _done(AppSettings.t(
                '$n JPG Gallery me save hue (Pictures/PDF Tools)',
                '$n JPGs saved to Gallery (Pictures/PDF Tools)'));
          } else {
            final loc = await getSaveLocation(
              acceptedTypeGroups: const [
                XTypeGroup(label: 'PDF', extensions: ['pdf'])
              ],
              suggestedName: '$fileName.pdf',
            );
            if (loc == null) { setState(() => busy = false); return; }
            await XFile.fromData(pdfBytes, name: '$fileName.pdf')
                .saveTo(loc.path);
            _done(AppSettings.t('Phone me save ho gaya', 'Saved to phone'));
          }
        case _Dest.privateFolder:
          final docs = await getApplicationDocumentsDirectory();
          final dir = Directory('${docs.path}/private');
          if (!await dir.exists()) await dir.create(recursive: true);
          await File('${dir.path}/$fileName.pdf')
              .writeAsBytes(pdfBytes, flush: true);
          _done(AppSettings.t(
              'Private folder me save ho gaya', 'Saved to private folder'));
        case _Dest.app:
          final docs = await getApplicationDocumentsDirectory();
          await File('${docs.path}/$fileName.pdf')
              .writeAsBytes(pdfBytes, flush: true);
          _done(AppSettings.t(
              'App me save ho gaya (Recent me milega)',
              'Saved in app (see Recent)'));
        case _Dest.original:
          final f = await _cacheFile(pdfBytes, '$fileName.pdf');
          await _shareChannel.invokeMethod('writeUri', {
            'uri': widget.originalUri,
            'path': f.path,
          });
          _done(AppSettings.t(
              'Original file me save ho gaya', 'Saved into the original file'));
        case _Dest.copy:
          final docs = await getApplicationDocumentsDirectory();
          await File('${docs.path}/$fileName-copy.pdf')
              .writeAsBytes(pdfBytes, flush: true);
          _done(AppSettings.t(
              'Copy app me save ho gayi (Recent)', 'Copy saved in app (Recent)'));
        case _Dest.whatsapp:
        case _Dest.telegram:
          final f = await _cacheFile(pdfBytes, '$fileName.pdf');
          final pkg = dest == _Dest.whatsapp
              ? 'com.whatsapp'
              : 'org.telegram.messenger';
          try {
            await _shareChannel.invokeMethod('shareDirect', {
              'path': f.path,
              'package': pkg,
              'mime': 'application/pdf',
            });
            _done(dest == _Dest.whatsapp
                ? 'WhatsApp khul gaya'
                : 'Telegram khul gaya');
          } catch (_) {
            // App nahi mila to normal share sheet.
            await Share.shareXFiles([XFile(f.path)]);
            _done(AppSettings.t(
                'Wo app nahi mila, share sheet khol di',
                'App not found, opened share sheet'));
          }
        case _Dest.more:
          final f = await _cacheFile(pdfBytes, '$fileName.pdf');
          await Share.shareXFiles([XFile(f.path)]);
          _done(AppSettings.t('Share ho gaya', 'Shared'));
      }
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        await showError(context, e);
      }
    }
  }

  void _done(String msg) {
    if (!mounted) return;
    showActionFeedback(context, FeedbackKind.save, message: msg);
    Navigator.pop(context);
  }

  Widget _action(IconData icon, String label, Color color, _Dest dest) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: busy ? null : () => _act(dest),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        CircleAvatar(
          radius: 26,
          backgroundColor: color.withValues(alpha: 0.16),
          child: Icon(icon, color: color, size: 26),
        ),
        const SizedBox(height: 5),
        Text(label,
            textAlign: TextAlign.center,
            maxLines: 2,
            style: const TextStyle(
                fontSize: 11.5, fontWeight: FontWeight.w700, color: kInk)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hi = AppSettings.hindi.value;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
            left: 18, right: 18, top: 14,
            bottom: MediaQuery.of(context).viewInsets.bottom + 18),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44, height: 5,
                  decoration: BoxDecoration(
                      color: const Color(0xFFD9CFF2),
                      borderRadius: BorderRadius.circular(4)),
                ),
              ),
              const SizedBox(height: 12),
              Text(hi ? 'Smart Save' : 'Smart Save',
                  style: const TextStyle(
                      fontSize: 19, fontWeight: FontWeight.w900, color: kInk)),
              Text(
                '${widget.pages} pages · ${fmtSize(widget.bytes.length)}'
                '${compressOn || image ? ' → ~${fmtSize(estBytes)}' : ''}',
                style: const TextStyle(color: kMuted, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  labelText: hi ? 'File ka naam' : 'File name',
                  suffixText: image ? '.jpg' : '.pdf',
                  prefixIcon: const Icon(Icons.edit_note),
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                      value: false,
                      icon: Icon(Icons.picture_as_pdf),
                      label: Text('PDF')),
                  ButtonSegment(
                      value: true,
                      icon: Icon(Icons.image),
                      label: Text('IMAGE (JPG)')),
                ],
                selected: {image},
                onSelectionChanged: (s) => setState(() {
                  image = s.first;
                  if (image) passwordOn = false;
                }),
              ),
              if (image)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.view_day, color: kPrimary),
                  title: Text(hi ? 'Long image (ek lambi photo)' : 'Long image'),
                  subtitle: Text(hi
                      ? 'Band = har page ki alag JPG, Gallery me'
                      : 'Off = one JPG per page, in Gallery'),
                  value: longImage,
                  onChanged: (v) => setState(() => longImage = v),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.water_drop, color: kPrimary),
                title: const Text('Watermark — SHUBHAM KUMAWAT'),
                value: watermark,
                onChanged: (v) => setState(() => watermark = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.lock, color: kPrimary),
                title: Text(hi ? 'Password lagao (AES-256)' : 'Password (AES-256)'),
                subtitle: image
                    ? Text(hi ? 'IMAGE me password nahi lagta' : 'Not for images')
                    : null,
                value: passwordOn,
                onChanged: image
                    ? null
                    : (v) => setState(() => passwordOn = v),
              ),
              if (passwordOn && !image)
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: hi ? 'Password' : 'Password',
                    prefixIcon: const Icon(Icons.key),
                  ),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.compress, color: kPrimary),
                title: Text(hi ? 'Compress karo' : 'Compress'),
                subtitle: compressOn
                    ? Text('${compressPct.round()}% · ~${fmtSize(estBytes)}')
                    : null,
                value: compressOn,
                onChanged: (v) => setState(() => compressOn = v),
              ),
              if (compressOn) ...[
                Slider(
                  value: compressPct,
                  min: 10,
                  max: 90,
                  divisions: 16,
                  label: '${compressPct.round()}%',
                  onChanged: (v) => setState(() => compressPct = v),
                ),
                Wrap(spacing: 8, children: [
                  for (final (label, pct) in [
                    (hi ? 'Halka 20%' : 'Light 20%', 20.0),
                    (hi ? 'Medium 50%' : 'Medium 50%', 50.0),
                    (hi ? 'Zyada 80%' : 'Strong 80%', 80.0),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: compressPct == pct,
                      onSelected: (_) =>
                          setState(() => compressPct = pct),
                    ),
                ]),
                const SizedBox(height: 6),
              ],
              if (!image) ...[
                const SizedBox(height: 6),
                Row(children: [
                  const Icon(Icons.straighten, color: kPrimary),
                  const SizedBox(width: 10),
                  Text(hi ? 'Page size' : 'Page size',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  const Spacer(),
                  DropdownButton<String>(
                    value: pageSize,
                    items: [
                      for (final s in ['Auto', 'A4', 'Letter', 'Legal'])
                        DropdownMenuItem(value: s, child: Text(s)),
                    ],
                    onChanged: (v) =>
                        setState(() => pageSize = v ?? 'Auto'),
                  ),
                ]),
              ],
              if (busy) ...[
                const SizedBox(height: 10),
                const LinearProgressIndicator(),
                if (status != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(status!,
                        style: const TextStyle(color: kMuted)),
                  ),
              ],
              const SizedBox(height: 16),
              GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 6,
                childAspectRatio: 0.82,
                children: [
                  _action(Icons.chat, 'WhatsApp',
                      const Color(0xFF25D366), _Dest.whatsapp),
                  _action(Icons.send, 'Telegram',
                      const Color(0xFF229ED9), _Dest.telegram),
                  _action(
                      image ? Icons.photo_library : Icons.folder_open,
                      image
                          ? 'Gallery'
                          : (hi ? 'Phone Storage' : 'Phone Storage'),
                      Colors.orange,
                      _Dest.storage),
                  _action(Icons.lock_person,
                      hi ? 'Private Folder' : 'Private Folder',
                      Colors.brown, _Dest.privateFolder),
                  _action(Icons.cloud_upload, 'Drive / More',
                      Colors.blue, _Dest.more),
                  _action(Icons.save_alt, hi ? 'App me Save' : 'Save in App',
                      kPrimary, _Dest.app),
                  if (widget.originalUri != null) ...[
                    _action(Icons.file_copy,
                        hi ? 'Original me Save' : 'Save in Original',
                        Colors.teal, _Dest.original),
                    _action(Icons.copy_all,
                        hi ? 'Copy Save karo' : 'Save a Copy',
                        Colors.purple, _Dest.copy),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
