import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'errors.dart';
import 'feedback.dart';
import 'settings.dart';
import 'smart_save.dart';
import 'theme.dart';
import 'utils.dart' show watermarkText;

/// Part 12: Image to PDF + Scan to PDF — ek hi pro flow.
/// Live vertical page preview (filename list nahi), har page par
/// Crop / Filter / Rotate / up-down / Delete, neeche live toolbar
/// (quality, watermark, fit, page size, orientation, margin, reorder).
/// Claude style rule: pastel theme, logo+naam, har action par
/// animation + halki sound, Hinglish error messages.
enum ImagePdfMode { image, scan }

enum _Filter { original, magic, bw, gray }

enum _Quality { original, medium, low }

enum _Fit { fitToImage, fillPage, fitInside }

enum _PageSize { auto, a4, letter, legal, a3, a5 }

enum _Orientation { auto, portrait, landscape }

enum _Margin { none, small, normal }

class _PageItem {
  final Uint8List bytes;
  final int width;
  final int height;
  Rect crop = const Rect.fromLTWH(0, 0, 1, 1); // normalized 0..1
  _Filter filter = _Filter.original;
  int rotation = 0; // 0/90/180/270
  int revision = 0;
  Future<Uint8List>? thumbFuture;
  int thumbRevision = -1;

  _PageItem(this.bytes, this.width, this.height);

  double get croppedAspect {
    var w = width * crop.width;
    var h = height * crop.height;
    if (rotation % 180 != 0) {
      final t = w;
      w = h;
      h = t;
    }
    return h == 0 ? 1 : w / h;
  }

  void touch() => revision++;
}

/// Thumbnail/final dono ke liye ek hi processing pipeline,
/// taaki preview me jo dikhe, PDF me waisa hi bane (stretch kabhi nahi).
Map<String, Object?> _job(_PageItem p, int maxDim, int quality,
    {double? coverAspect}) {
  return {
    'bytes': p.bytes,
    'cropL': p.crop.left,
    'cropT': p.crop.top,
    'cropW': p.crop.width,
    'cropH': p.crop.height,
    'filter': p.filter.index,
    'rotation': p.rotation,
    'maxDim': maxDim,
    'quality': quality,
    'coverAspect': coverAspect ?? 0.0,
  };
}

Uint8List _processImage(Map<String, Object?> j) {
  final bytes = j['bytes'] as Uint8List;
  var image = img.decodeImage(bytes);
  if (image == null) throw Exception('invalid image format');
  image = img.bakeOrientation(image);
  // Crop: asli pixels kaat-te hain, aspect kabhi stretch nahi hota.
  final x = ((j['cropL'] as double) * image.width).round().clamp(0, image.width - 1);
  final y = ((j['cropT'] as double) * image.height).round().clamp(0, image.height - 1);
  final w = ((j['cropW'] as double) * image.width).round().clamp(1, image.width - x);
  final h = ((j['cropH'] as double) * image.height).round().clamp(1, image.height - y);
  image = img.copyCrop(image, x: x, y: y, width: w, height: h);
  final rotation = j['rotation'] as int;
  if (rotation != 0) image = img.copyRotate(image, angle: rotation);
  // Fill Page: content aspect ke hisaab se beech se crop (cover), stretch nahi.
  final coverAspect = j['coverAspect'] as double;
  if (coverAspect > 0) {
    final aspect = image.width / image.height;
    if (aspect > coverAspect) {
      final nw = (image.height * coverAspect).round().clamp(1, image.width);
      image = img.copyCrop(image,
          x: (image.width - nw) ~/ 2, y: 0, width: nw, height: image.height);
    } else if (aspect < coverAspect) {
      final nh = (image.width / coverAspect).round().clamp(1, image.height);
      image = img.copyCrop(image,
          x: 0, y: (image.height - nh) ~/ 2, width: image.width, height: nh);
    }
  }
  final maxDim = j['maxDim'] as int;
  if (math.max(image.width, image.height) > maxDim) {
    image = image.width >= image.height
        ? img.copyResize(image, width: maxDim,
            interpolation: img.Interpolation.average)
        : img.copyResize(image, height: maxDim,
            interpolation: img.Interpolation.average);
  }
  switch (j['filter'] as int) {
    case 1: // Magic Color: rang + contrast + halki sharpness
      image = img.adjustColor(image,
          brightness: 1.04, contrast: 1.16, saturation: 1.38);
      image = img.convolution(image,
          filter: [0, -1, 0, -1, 5, -1, 0, -1, 0]);
    case 2: // B&W: safed background, kaala text (document jaisa)
      image = img.grayscale(image);
      for (final pixel in image) {
        final v = pixel.r > 165 ? 255 : 0;
        pixel.setRgb(v, v, v);
      }
    case 3:
      image = img.grayscale(image);
  }
  return Uint8List.fromList(
      img.encodeJpg(image, quality: j['quality'] as int));
}

class ImageScanPdfTool extends StatefulWidget {
  final ImagePdfMode mode;
  const ImageScanPdfTool({super.key, required this.mode});

  @override
  State<ImageScanPdfTool> createState() => _ImageScanPdfToolState();
}

class _ImageScanPdfToolState extends State<ImageScanPdfTool> {
  final _picker = ImagePicker();
  final List<_PageItem> _pages = [];
  bool _busy = false;

  _Quality _quality = _Quality.original;
  _Fit _fit = _Fit.fitToImage;
  _PageSize _pageSize = _PageSize.auto;
  _Orientation _orientation = _Orientation.auto;
  _Margin _margin = _Margin.none;

  bool _watermark = AppSettings.watermarkOn.value;
  final _wmCtrl = TextEditingController(text: watermarkText);
  double _wmOpacity = 0.14;
  double _wmSize = 42;

  bool get _scan => widget.mode == ImagePdfMode.scan;
  String get _title => _scan ? 'Scan to PDF' : 'Image to PDF';
  double get _marginPt => switch (_margin) {
        _Margin.none => 0,
        _Margin.small => 18,
        _Margin.normal => 36,
      };

  @override
  void dispose() {
    _wmCtrl.dispose();
    super.dispose();
  }

  // ---------- Page size / preview geometry (preview = final) ----------
  Size _pagePoints(_PageItem p) {
    final aspect = p.croppedAspect;
    if (_fit == _Fit.fitToImage) {
      var w = 595.0;
      var h = w / aspect;
      final maxSide = math.max(w, h);
      if (maxSide > 1000) {
        final s = 1000 / maxSide;
        w *= s;
        h *= s;
      }
      return Size(w + _marginPt * 2, h + _marginPt * 2);
    }
    var base = switch (_pageSize) {
      _PageSize.auto || _PageSize.a4 => const Size(595, 842),
      _PageSize.letter => const Size(612, 792),
      _PageSize.legal => const Size(612, 1008),
      _PageSize.a3 => const Size(842, 1191),
      _PageSize.a5 => const Size(420, 595),
    };
    final landscape = switch (_orientation) {
      _Orientation.landscape => true,
      _Orientation.portrait => false,
      _Orientation.auto => aspect > 1,
    };
    if (landscape && base.width < base.height) {
      base = Size(base.height, base.width);
    }
    return base;
  }

  Rect _contentRect(Size page) => Rect.fromLTWH(_marginPt, _marginPt,
      page.width - _marginPt * 2, page.height - _marginPt * 2);

  Rect _imageRect(_PageItem p, Size page) {
    final content = _contentRect(page);
    if (_fit != _Fit.fitInside) return content;
    final aspect = p.croppedAspect;
    var w = content.width;
    var h = w / aspect;
    if (h > content.height) {
      h = content.height;
      w = h * aspect;
    }
    return Rect.fromLTWH(content.left + (content.width - w) / 2,
        content.top + (content.height - h) / 2, w, h);
  }

  int get _estBytes {
    final factor = switch (_quality) {
      _Quality.original => 0.30,
      _Quality.medium => 0.17,
      _Quality.low => 0.10,
    };
    final maxDim = switch (_quality) {
      _Quality.original => 2480,
      _Quality.medium => 1600,
      _Quality.low => 1100,
    };
    var total = 0.0;
    for (final p in _pages) {
      var w = p.width * p.crop.width;
      var h = p.height * p.crop.height;
      final m = math.max(w, h);
      if (m > maxDim) {
        w *= maxDim / m;
        h *= maxDim / m;
      }
      total += w * h * factor;
    }
    return total.round();
  }

  // ---------- Add pages ----------
  Future<void> _addBytes(List<Uint8List> all) async {
    var added = 0;
    for (final bytes in all) {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) continue;
      final baked = img.bakeOrientation(decoded);
      _pages.add(_PageItem(bytes, baked.width, baked.height));
      added++;
    }
    if (!mounted) return;
    if (added == 0) {
      await showError(context, Exception('invalid image format'));
      return;
    }
    setState(() {});
    showActionFeedback(
        context, _scan ? FeedbackKind.scan : FeedbackKind.image,
        message: AppSettings.t(
            '$added page add ho gaye', '$added page(s) added'));
  }

  Future<void> _addGallery() async {
    if (_busy) return;
    showActionFeedback(context, FeedbackKind.image, big: false);
    try {
      final files = await _picker.pickMultiImage();
      if (files.isEmpty) return;
      setState(() => _busy = true);
      await _addBytes([for (final f in files) await f.readAsBytes()]);
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addCamera() async {
    if (_busy) return;
    showActionFeedback(context, FeedbackKind.scan, big: false);
    try {
      final file = await _picker.pickImage(source: ImageSource.camera);
      if (file == null) return;
      setState(() => _busy = true);
      await _addBytes([await file.readAsBytes()]);
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------- Per-page actions ----------
  Future<void> _crop(int i) async {
    showActionFeedback(context, FeedbackKind.edit, big: false);
    final result = await Navigator.push<Rect>(
      context,
      MaterialPageRoute(builder: (_) => _CropScreen(page: _pages[i])),
    );
    if (result == null || !mounted) return;
    setState(() {
      _pages[i].crop = result;
      _pages[i].touch();
    });
    showActionFeedback(context, FeedbackKind.edit,
        message: AppSettings.t('Crop ho gaya', 'Cropped'));
  }

  void _setFilter(int i, _Filter f) {
    if (_pages[i].filter == f) return;
    setState(() {
      _pages[i].filter = f;
      _pages[i].touch();
    });
    showActionFeedback(context, FeedbackKind.image,
        message: _filterLabel(f));
  }

  String _filterLabel(_Filter f) => switch (f) {
        _Filter.original => 'Original',
        _Filter.magic => 'Magic Color',
        _Filter.bw => 'B&W',
        _Filter.gray => 'Grayscale',
      };

  void _rotate(int i) {
    setState(() {
      _pages[i].rotation = (_pages[i].rotation + 90) % 360;
      _pages[i].touch();
    });
    showActionFeedback(context, FeedbackKind.rotate,
        message: AppSettings.t('Page ghoom gaya', 'Page rotated'));
  }

  void _move(int i, int delta) {
    final j = i + delta;
    if (j < 0 || j >= _pages.length) return;
    setState(() {
      final item = _pages.removeAt(i);
      _pages.insert(j, item);
    });
    showActionFeedback(context, FeedbackKind.page,
        message: AppSettings.t(
            'Page ${j + 1} par gaya', 'Moved to page ${j + 1}'));
  }

  void _delete(int i) {
    setState(() => _pages.removeAt(i));
    showActionFeedback(context, FeedbackKind.delete,
        message: AppSettings.t('Page hata diya', 'Page removed'));
  }

  Future<void> _reorderSheet() async {
    if (_pages.length < 2) return;
    showActionFeedback(context, FeedbackKind.page, big: false);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    AppSettings.t('Page order badlo — drag karo',
                        'Reorder pages — drag'),
                    style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: kInk)),
                const SizedBox(height: 10),
                ConstrainedBox(
                  constraints: BoxConstraints(
                      maxHeight: MediaQuery.of(ctx).size.height * 0.55),
                  child: ReorderableListView.builder(
                    shrinkWrap: true,
                    itemCount: _pages.length,
                    onReorder: (oldI, newI) {
                      setSheet(() {
                        if (newI > oldI) newI--;
                        final item = _pages.removeAt(oldI);
                        _pages.insert(newI, item);
                      });
                      setState(() {});
                      showActionFeedback(context, FeedbackKind.page,
                          big: false);
                    },
                    itemBuilder: (_, i) => Card(
                      key: ObjectKey(_pages[i]),
                      child: ListTile(
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.memory(_pages[i].bytes,
                              width: 42, height: 52, fit: BoxFit.cover),
                        ),
                        title: Text('Page ${i + 1}',
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        trailing: const Icon(Icons.drag_handle,
                            color: kMuted),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: () {
                    showActionFeedback(context, FeedbackKind.success,
                        message:
                            AppSettings.t('Order set ho gaya', 'Order set'));
                    Navigator.pop(ctx);
                  },
                  child: Text(AppSettings.t('Ho gaya', 'Done')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------- Bottom toolbar sheets ----------
  Future<void> _optionsSheet<T>({
    required String title,
    required List<(T, String, String)> options, // value, label, hint
    required T current,
    required ValueChanged<T> onPick,
    required FeedbackKind kind,
  }) async {
    showActionFeedback(context, kind, big: false);
    await showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: kInk)),
              const SizedBox(height: 8),
              for (final (value, label, hint) in options)
                ListTile(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  tileColor: value == current
                      ? const Color(0xFFEAF2FF)
                      : null,
                  leading: Icon(
                      value == current
                          ? Icons.check_circle
                          : Icons.circle_outlined,
                      color: value == current ? kPrimary : kMuted),
                  title: Text(label,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: hint.isEmpty ? null : Text(hint),
                  onTap: () {
                    setState(() => onPick(value));
                    showActionFeedback(context, kind, message: label);
                    Navigator.pop(ctx);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _watermarkSheet() async {
    showActionFeedback(context, FeedbackKind.watermark, big: false);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                16, 14, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.water_drop, color: Color(0xFF00A8E8)),
                    const SizedBox(width: 8),
                    Text(AppSettings.t('Watermark', 'Watermark'),
                        style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: kInk)),
                    const Spacer(),
                    Switch(
                      value: _watermark,
                      onChanged: (v) {
                        setSheet(() => _watermark = v);
                        setState(() {});
                        showActionFeedback(
                            context, FeedbackKind.watermark,
                            big: false);
                      },
                    ),
                  ],
                ),
                TextField(
                  controller: _wmCtrl,
                  enabled: _watermark,
                  decoration: InputDecoration(
                      labelText: AppSettings.t(
                          'Watermark text', 'Watermark text')),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                Text(
                    '${AppSettings.t('Halka / gehra', 'Opacity')}: ${(_wmOpacity * 100).round()}%'),
                Slider(
                  value: _wmOpacity,
                  min: 0.04,
                  max: 0.5,
                  onChanged: _watermark
                      ? (v) {
                          setSheet(() => _wmOpacity = v);
                          setState(() {});
                        }
                      : null,
                ),
                Text(
                    '${AppSettings.t('Size', 'Size')}: ${_wmSize.round()}'),
                Slider(
                  value: _wmSize,
                  min: 18,
                  max: 72,
                  onChanged: _watermark
                      ? (v) {
                          setSheet(() => _wmSize = v);
                          setState(() {});
                        }
                      : null,
                ),
                FilledButton(
                  onPressed: () {
                    showActionFeedback(context, FeedbackKind.watermark,
                        message: AppSettings.t(
                            'Watermark set ho gaya', 'Watermark set'));
                    Navigator.pop(ctx);
                  },
                  child: Text(AppSettings.t('Ho gaya', 'Done')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------- Build final PDF (preview jaisa hi) ----------
  Future<void> _save() async {
    if (_pages.isEmpty) {
      showActionFeedback(context, FeedbackKind.error, big: false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppSettings.t(
              'Pehle photo chuno ya scan karo',
              'Pick photos or scan first'))));
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    final progress = ProgressBox();
    progress.show(
        context, AppSettings.t('PDF ban raha hai…', 'Making PDF…'));
    try {
      final (maxDim, quality) = switch (_quality) {
        _Quality.original => (2480, 95),
        _Quality.medium => (1600, 80),
        _Quality.low => (1100, 62),
      };
      final doc = PdfDocument();
      doc.pageSettings.margins.all = 0;
      for (var i = 0; i < _pages.length; i++) {
        final p = _pages[i];
        progress.update(
            '${AppSettings.t('Page', 'Page')} ${i + 1} / ${_pages.length}',
            (i + 1) / _pages.length);
        final pageSize = _pagePoints(p);
        final rect = _imageRect(p, pageSize);
        final coverAspect =
            _fit == _Fit.fillPage ? rect.width / rect.height : null;
        final jpg = await compute(
            _processImage, _job(p, maxDim, quality, coverAspect: coverAspect));
        final section = doc.sections!.add();
        section.pageSettings.size = pageSize;
        section.pageSettings.margins.all = 0;
        final page = section.pages.add();
        page.graphics.drawImage(PdfBitmap(jpg), rect);
        // Watermark yahin lagta hai; Smart Save sheet me dobara nahi lagega.
        if (_watermark && _wmCtrl.text.trim().isNotEmpty) {
          final g = page.graphics;
          g.save();
          g.setTransparency(_wmOpacity);
          g.translateTransform(pageSize.width / 2, pageSize.height / 2);
          g.rotateTransform(-35);
          g.drawString(
            _wmCtrl.text.trim(),
            PdfStandardFont(PdfFontFamily.helvetica, _wmSize,
                style: PdfFontStyle.bold),
            brush: PdfSolidBrush(PdfColor(90, 70, 140)),
            bounds: Rect.fromLTWH(
                -pageSize.width / 2, -_wmSize * 0.7, pageSize.width, _wmSize * 1.4),
            format: PdfStringFormat(alignment: PdfTextAlignment.center),
          );
          g.restore();
        }
      }
      final bytes = Uint8List.fromList(await doc.save());
      doc.dispose();
      if (!mounted) return;
      progress.close(context);
      showActionFeedback(context, FeedbackKind.save,
          message: AppSettings.t('PDF ban gaya', 'PDF ready'));
      await saveSmart(
        context,
        bytes: bytes,
        name: _scan ? 'scan' : 'images',
        pages: _pages.length,
        // Watermark upar lag chuka (ya band hai) — sheet me double nahi.
        initialWatermark: false,
      );
    } catch (e) {
      if (mounted) {
        progress.close(context);
        await showError(context, e);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------- UI ----------
  Future<Uint8List> _thumb(_PageItem p) {
    if (p.thumbFuture == null || p.thumbRevision != p.revision) {
      p.thumbRevision = p.revision;
      p.thumbFuture = compute(_processImage, _job(p, 900, 82));
    }
    return p.thumbFuture!;
  }

  Widget _pagePreview(_PageItem p, int index) {
    final pageSize = _pagePoints(p);
    final rect = _imageRect(p, pageSize);
    return AspectRatio(
      aspectRatio: pageSize.width / pageSize.height,
      child: LayoutBuilder(
        builder: (context, c) {
          final scale = c.maxWidth / pageSize.width;
          return Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              boxShadow: const [
                BoxShadow(color: Color(0x22000000), blurRadius: 10)
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                children: [
                  Positioned(
                    left: rect.left * scale,
                    top: rect.top * scale,
                    width: rect.width * scale,
                    height: rect.height * scale,
                    child: FutureBuilder<Uint8List>(
                      future: _thumb(p),
                      builder: (context, snap) {
                        if (!snap.hasData) {
                          return Container(
                            color: const Color(0xFFF1EAFE),
                            child: const Center(
                                child: CircularProgressIndicator()),
                          );
                        }
                        return Image.memory(
                          snap.data!,
                          fit: _fit == _Fit.fillPage
                              ? BoxFit.cover
                              : BoxFit.fill,
                        );
                      },
                    ),
                  ),
                  if (_watermark && _wmCtrl.text.trim().isNotEmpty)
                    Positioned.fill(
                      child: Center(
                        child: Transform.rotate(
                          angle: -35 * math.pi / 180,
                          child: Text(
                            _wmCtrl.text.trim(),
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: _wmSize * scale,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF5A468C)
                                  .withValues(alpha: _wmOpacity),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 8,
                    top: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: kPrimary.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text('Page ${index + 1}',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _pageCard(int i) {
    final p = _pages[i];
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            _pagePreview(p, i),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                for (final f in _Filter.values)
                  ChoiceChip(
                    label: Text(_filterLabel(f),
                        style: const TextStyle(fontSize: 12)),
                    selected: p.filter == f,
                    selectedColor: const Color(0xFFDFF3EE),
                    onSelected: (_) => _setFilter(i, f),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _miniBtn(Icons.crop, 'Crop', () => _crop(i)),
                _miniBtn(Icons.rotate_right,
                    AppSettings.t('Ghumaao', 'Rotate'), () => _rotate(i)),
                _miniBtn(Icons.arrow_upward,
                    AppSettings.t('Upar', 'Up'),
                    i == 0 ? null : () => _move(i, -1)),
                _miniBtn(Icons.arrow_downward,
                    AppSettings.t('Neeche', 'Down'),
                    i == _pages.length - 1 ? null : () => _move(i, 1)),
                _miniBtn(Icons.delete_outline,
                    AppSettings.t('Hataao', 'Delete'), () => _delete(i),
                    color: const Color(0xFFE63946)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniBtn(IconData icon, String label, VoidCallback? onTap,
      {Color color = kPrimary}) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon,
                color: onTap == null ? kMuted.withValues(alpha: 0.4) : color,
                size: 22),
            Text(label,
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: onTap == null ? kMuted : kInk)),
          ],
        ),
      ),
    );
  }

  Widget _toolBtn(IconData icon, String label, String value,
      VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        onPressed: onTap,
        icon: Icon(icon, size: 18),
        label: Text('$label: $value',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
      ),
    );
  }

  String get _qualityLabel => switch (_quality) {
        _Quality.original => 'Original',
        _Quality.medium => 'Medium',
        _Quality.low => 'Low',
      };
  String get _fitLabel => switch (_fit) {
        _Fit.fitToImage => 'Fit to Image',
        _Fit.fillPage => 'Fill Page',
        _Fit.fitInside => 'Fit Inside',
      };
  String get _pageSizeLabel => switch (_pageSize) {
        _PageSize.auto => 'Auto',
        _PageSize.a4 => 'A4',
        _PageSize.letter => 'Letter',
        _PageSize.legal => 'Legal',
        _PageSize.a3 => 'A3',
        _PageSize.a5 => 'A5',
      };
  String get _orientationLabel => switch (_orientation) {
        _Orientation.auto => 'Auto',
        _Orientation.portrait => 'Portrait',
        _Orientation.landscape => 'Landscape',
      };
  String get _marginLabel => switch (_margin) {
        _Margin.none => '0mm',
        _Margin.small => AppSettings.t('Chhota', 'Small'),
        _Margin.normal => 'Normal',
      };

  Widget _bottomBar() {
    return SafeArea(
      top: false,
      child: Container(
        color: Colors.white.withValues(alpha: 0.92),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _toolBtn(Icons.add_photo_alternate,
                      AppSettings.t('Aur add', 'Add more'), '${_pages.length}',
                      () => _scan ? _addCamera() : _addGallery()),
                  _toolBtn(Icons.photo_library,
                      AppSettings.t('Gallery', 'Gallery'), '',
                      _addGallery),
                  _toolBtn(Icons.compress,
                      AppSettings.t('Quality', 'Quality'), _qualityLabel,
                      () => _optionsSheet<_Quality>(
                            title: AppSettings.t(
                                'Compress quality', 'Compress quality'),
                            kind: FeedbackKind.compress,
                            current: _quality,
                            onPick: (v) => _quality = v,
                            options: [
                              (_Quality.original, 'Original',
                                  AppSettings.t('Sabse saaf, file badi', 'Sharpest, bigger file')),
                              (_Quality.medium, 'Medium',
                                  AppSettings.t('Saaf + halki file', 'Clear + smaller')),
                              (_Quality.low, 'Low',
                                  AppSettings.t('Sabse halki file', 'Smallest file')),
                            ],
                          )),
                  _toolBtn(Icons.water_drop, 'Watermark',
                      _watermark ? 'ON' : 'OFF', _watermarkSheet),
                  _toolBtn(Icons.fit_screen, 'Fit', _fitLabel,
                      () => _optionsSheet<_Fit>(
                            title: 'Fit Type',
                            kind: FeedbackKind.image,
                            current: _fit,
                            onPick: (v) => _fit = v,
                            options: [
                              (_Fit.fitToImage, 'Fit to Image',
                                  AppSettings.t('Koi border nahi (default)', 'No border (default)')),
                              (_Fit.fillPage, 'Fill Page',
                                  AppSettings.t('Poora page bharega', 'Fills the page')),
                              (_Fit.fitInside, 'Fit Inside',
                                  AppSettings.t('Page ke andar poori photo', 'Whole photo inside page')),
                            ],
                          )),
                  _toolBtn(Icons.description,
                      AppSettings.t('Page size', 'Page size'), _pageSizeLabel,
                      () => _optionsSheet<_PageSize>(
                            title: AppSettings.t('Page size', 'Page size'),
                            kind: FeedbackKind.page,
                            current: _pageSize,
                            onPick: (v) => _pageSize = v,
                            options: [
                              for (final s in _PageSize.values)
                                (
                                  s,
                                  switch (s) {
                                    _PageSize.auto => 'Auto',
                                    _PageSize.a4 => 'A4',
                                    _PageSize.letter => 'Letter',
                                    _PageSize.legal => 'Legal',
                                    _PageSize.a3 => 'A3',
                                    _PageSize.a5 => 'A5',
                                  },
                                  s == _PageSize.auto
                                      ? AppSettings.t('Photo ke hisaab se', 'By photo')
                                      : ''
                                ),
                            ],
                          )),
                  _toolBtn(Icons.screen_rotation, 'Orientation',
                      _orientationLabel,
                      () => _optionsSheet<_Orientation>(
                            title: 'Orientation',
                            kind: FeedbackKind.rotate,
                            current: _orientation,
                            onPick: (v) => _orientation = v,
                            options: [
                              (_Orientation.auto, 'Auto', ''),
                              (_Orientation.portrait, 'Portrait',
                                  AppSettings.t('Khada page', 'Tall page')),
                              (_Orientation.landscape, 'Landscape',
                                  AppSettings.t('Leta page', 'Wide page')),
                            ],
                          )),
                  _toolBtn(Icons.border_outer, 'Margin', _marginLabel,
                      () => _optionsSheet<_Margin>(
                            title: 'Margin',
                            kind: FeedbackKind.page,
                            current: _margin,
                            onPick: (v) => _margin = v,
                            options: [
                              (_Margin.none, '0mm',
                                  AppSettings.t('Koi margin nahi (default)', 'No margin (default)')),
                              (_Margin.small,
                                  AppSettings.t('Chhota margin', 'Small margin'), ''),
                              (_Margin.normal, 'Normal margin', ''),
                            ],
                          )),
                  _toolBtn(Icons.swap_vert,
                      AppSettings.t('Order', 'Reorder'), '', _reorderSheet),
                ],
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _busy ? null : _save,
              icon: const Icon(Icons.picture_as_pdf),
              label: Text(_pages.isEmpty
                  ? AppSettings.t('PDF banao', 'Make PDF')
                  : '${AppSettings.t('PDF banao', 'Make PDF')} • ${_pages.length} ${AppSettings.t('pages', 'pages')} • ~${fmtSize(_estBytes)}'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _empty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [
                  _scan ? const Color(0xFF00B4A2) : const Color(0xFF2EBA6B),
                  const Color(0xFF9B5DE5),
                ]),
                borderRadius: BorderRadius.circular(28),
              ),
              child: Icon(
                  _scan ? Icons.document_scanner : Icons.image,
                  color: Colors.white,
                  size: 52),
            ),
            const SizedBox(height: 16),
            Text(_title,
                style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: kInk)),
            const SizedBox(height: 6),
            Text(
              _scan
                  ? AppSettings.t(
                      'Camera se page scan karo, phir crop/filter karke PDF banao.',
                      'Scan pages with camera, crop/filter, make PDF.')
                  : AppSettings.t(
                      'Gallery se photo chuno, live preview me sajao, PDF banao.',
                      'Pick photos, arrange in live preview, make PDF.'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: kMuted, height: 1.4),
            ),
            const SizedBox(height: 20),
            if (_scan) ...[
              FilledButton.icon(
                onPressed: _busy ? null : _addCamera,
                icon: const Icon(Icons.camera_alt),
                label: Text(AppSettings.t('Camera scan karo', 'Scan with camera')),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _busy ? null : _addGallery,
                icon: const Icon(Icons.photo_library),
                label: Text(AppSettings.t('Gallery se lo', 'Pick from gallery')),
              ),
            ] else ...[
              FilledButton.icon(
                onPressed: _busy ? null : _addGallery,
                icon: const Icon(Icons.photo_library),
                label: Text(AppSettings.t('Gallery se photo chuno', 'Pick photos')),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _busy ? null : _addCamera,
                icon: const Icon(Icons.camera_alt),
                label: Text(AppSettings.t('Camera se lo', 'Use camera')),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_title),
        actions: [
          if (_pages.isNotEmpty)
            IconButton(
              tooltip: AppSettings.t('Aur add karo', 'Add more'),
              icon: const Icon(Icons.add_photo_alternate),
              onPressed: _busy
                  ? null
                  : () => _scan ? _addCamera() : _addGallery(),
            ),
        ],
      ),
      body: PastelBackground(
        child: _pages.isEmpty
            ? _empty()
            : ListView.builder(
                padding: const EdgeInsets.only(top: 8, bottom: 16),
                itemCount: _pages.length,
                itemBuilder: (_, i) => _pageCard(i),
              ),
      ),
      bottomNavigationBar: _pages.isEmpty ? null : _bottomBar(),
    );
  }
}

/// Crop screen: photo par dabba drag karo, kone pakad kar size badlo.
/// Aspect preset chunne par dabba usi ratio me rehta hai — stretch nahi.
class _CropScreen extends StatefulWidget {
  final _PageItem page;
  const _CropScreen({required this.page});

  @override
  State<_CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<_CropScreen> {
  late Rect _rect = widget.page.crop;
  double? _aspect; // null = free

  double get _imgAspect => widget.page.width / widget.page.height;

  void _applyAspect(double? aspect) {
    setState(() {
      _aspect = aspect;
      if (aspect != null) {
        var w = _rect.width;
        var h = w * _imgAspect / aspect;
        if (h > 1) {
          h = 1;
          w = h * aspect / _imgAspect;
        }
        final left = _rect.left.clamp(0.0, 1 - w);
        final top = _rect.top.clamp(0.0, 1 - h);
        _rect = Rect.fromLTWH(left, top, w, h);
      }
    });
    showActionFeedback(context, FeedbackKind.edit, big: false);
  }

  Rect _clampRect(Rect r) {
    var w = r.width.clamp(0.08, 1.0);
    var h = r.height.clamp(0.08, 1.0);
    if (_aspect != null) {
      h = (w * _imgAspect / _aspect!).clamp(0.05, 1.0);
      w = (h * _aspect! / _imgAspect).clamp(0.05, 1.0);
    }
    final left = r.left.clamp(0.0, 1 - w);
    final top = r.top.clamp(0.0, 1 - h);
    return Rect.fromLTWH(left, top, w, h);
  }

  @override
  Widget build(BuildContext context) {
    final presets = <(String, double?)>[
      ('Free', null),
      ('Original', _imgAspect),
      ('A4', 595 / 842),
      ('Square', 1),
      ('4:3', 4 / 3),
      ('16:9', 16 / 9),
    ];
    return Scaffold(
      appBar: AppBar(
          title: Text(AppSettings.t('Crop karo', 'Crop'))),
      body: PastelBackground(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: LayoutBuilder(
                  builder: (context, c) {
                    // Photo ka asal dikhne wala hissa (contain).
                    var dw = c.maxWidth;
                    var dh = dw / _imgAspect;
                    if (dh > c.maxHeight) {
                      dh = c.maxHeight;
                      dw = dh * _imgAspect;
                    }
                    final ox = (c.maxWidth - dw) / 2;
                    final oy = (c.maxHeight - dh) / 2;
                    final cropPx = Rect.fromLTWH(
                      ox + _rect.left * dw,
                      oy + _rect.top * dh,
                      _rect.width * dw,
                      _rect.height * dh,
                    );
                    Widget handle(int corner) {
                      final pos = switch (corner) {
                        0 => cropPx.topLeft,
                        1 => cropPx.topRight,
                        2 => cropPx.bottomLeft,
                        _ => cropPx.bottomRight,
                      };
                      return Positioned(
                        left: pos.dx - 18,
                        top: pos.dy - 18,
                        child: GestureDetector(
                          onPanUpdate: (d) {
                            final dx = d.delta.dx / dw;
                            final dy = d.delta.dy / dh;
                            setState(() {
                              var l = _rect.left,
                                  t = _rect.top,
                                  r = _rect.right,
                                  b = _rect.bottom;
                              if (corner == 0 || corner == 2) l += dx;
                              if (corner == 1 || corner == 3) r += dx;
                              if (corner == 0 || corner == 1) t += dy;
                              if (corner == 2 || corner == 3) b += dy;
                              if (r - l < 0.08 || b - t < 0.08) return;
                              _rect = _clampRect(Rect.fromLTRB(l, t, r, b));
                            });
                          },
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: kPrimary,
                              shape: BoxShape.circle,
                              border:
                                  Border.all(color: Colors.white, width: 3),
                            ),
                          ),
                        ),
                      );
                    }

                    return Stack(
                      children: [
                        Positioned(
                          left: ox,
                          top: oy,
                          width: dw,
                          height: dh,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.memory(widget.page.bytes,
                                fit: BoxFit.fill),
                          ),
                        ),
                        // Crop ke bahar halka andhera.
                        Positioned(
                          left: ox,
                          top: oy,
                          width: dw,
                          height: dh,
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: _CropShadePainter(_rect),
                            ),
                          ),
                        ),
                        Positioned.fromRect(
                          rect: cropPx,
                          child: GestureDetector(
                            onPanUpdate: (d) {
                              setState(() {
                                _rect = _clampRect(_rect.translate(
                                    d.delta.dx / dw, d.delta.dy / dh));
                              });
                            },
                            child: Container(
                              decoration: BoxDecoration(
                                border:
                                    Border.all(color: kPrimary, width: 2.5),
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                          ),
                        ),
                        handle(0),
                        handle(1),
                        handle(2),
                        handle(3),
                      ],
                    );
                  },
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  for (final (label, aspect) in presets)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(label),
                        selected: _aspect == aspect,
                        selectedColor: const Color(0xFFDFF3EE),
                        onSelected: (_) => _applyAspect(aspect),
                      ),
                    ),
                ],
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          setState(() =>
                              _rect = const Rect.fromLTWH(0, 0, 1, 1));
                          showActionFeedback(context, FeedbackKind.edit,
                              big: false);
                        },
                        child: Text(AppSettings.t('Reset', 'Reset')),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => Navigator.pop(context, _rect),
                        icon: const Icon(Icons.crop),
                        label: Text(AppSettings.t('Crop lagao', 'Apply crop')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CropShadePainter extends CustomPainter {
  final Rect rect; // normalized
  const _CropShadePainter(this.rect);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.black.withValues(alpha: 0.45);
    final r = Rect.fromLTWH(rect.left * size.width, rect.top * size.height,
        rect.width * size.width, rect.height * size.height);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, r.top), paint);
    canvas.drawRect(
        Rect.fromLTWH(0, r.bottom, size.width, size.height - r.bottom), paint);
    canvas.drawRect(Rect.fromLTWH(0, r.top, r.left, r.height), paint);
    canvas.drawRect(
        Rect.fromLTWH(r.right, r.top, size.width - r.right, r.height), paint);
  }

  @override
  bool shouldRepaint(_CropShadePainter old) => old.rect != rect;
}
