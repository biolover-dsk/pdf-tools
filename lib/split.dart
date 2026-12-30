import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'feedback.dart';
import 'theme.dart';
import 'utils.dart';

/// Ek output file: naam + chune hue pages (order ke saath).
class OutputPart {
  final TextEditingController name;
  final List<int> pages;
  OutputPart(String defaultName, this.pages)
      : name = TextEditingController(text: defaultName);
}

List<int> parsePages(String text, int total) {
  final result = <int>{};
  for (final item in text.split(',')) {
    final t = item.trim();
    if (t.isEmpty) continue;
    if (t.contains('-')) {
      final bits = t.split('-');
      final start = int.tryParse(bits[0].trim());
      final end = int.tryParse(bits.length > 1 ? bits[1].trim() : '');
      if (start == null || end == null) continue;
      final s = start < 1 ? 1 : start;
      final e = end > total ? total : end;
      for (int i = s; i <= e; i++) {
        result.add(i - 1);
      }
    } else {
      final n = int.tryParse(t);
      if (n != null && n >= 1 && n <= total) result.add(n - 1);
    }
  }
  return result.toList()..sort();
}

class Split extends StatefulWidget {
  const Split({super.key});
  @override
  State<Split> createState() => _SplitState();
}

class _SplitState extends State<Split> {
  Uint8List? bytes;
  String fileName = 'PDF chunein';
  int total = 0;
  bool busy = false;
  bool loadingThumbs = false;

  /// Har page ki chhoti tasveer (thumbnail).
  final Map<int, Uint8List> thumbs = {};

  /// Abhi chune hue pages, chunne ke order me.
  final List<int> selection = [];

  /// Continue dabane par bani output files.
  final List<OutputPart> outputs = [];

  final _rangeController = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _rangeController.dispose();
    _scroll.dispose();
    for (final o in outputs) {
      o.name.dispose();
    }
    super.dispose();
  }

  Future<void> pick() async {
    const group = XTypeGroup(label: 'PDF', extensions: ['pdf']);
    final file = await openFile(acceptedTypeGroups: [group]);
    if (file == null) return;
    try {
      final data = await file.readAsBytes();
      final doc = PdfDocument(inputBytes: data);
      final count = doc.pages.count;
      doc.dispose();
      setState(() {
        bytes = data;
        fileName = file.name;
        total = count;
        thumbs.clear();
        selection.clear();
        outputs.clear();
        loadingThumbs = true;
      });
      if (mounted) {
        showActionFeedback(context, FeedbackKind.add,
            message: '$count pages mil gaye');
      }
      await _renderThumbs(data, count);
    } catch (e) {
      if (mounted) {
        showActionFeedback(context, FeedbackKind.error);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('PDF khul nahi paya: $e')));
      }
    }
  }

  Future<void> _renderThumbs(Uint8List data, int count) async {
    try {
      var i = 0;
      await for (final page in Printing.raster(data, dpi: 55)) {
        final png = await page.toPng();
        if (!mounted) return;
        final index = i++;
        setState(() => thumbs[index] = png);
      }
    } catch (_) {
      // Thumbnail na bane to bhi number wale dabbe dikhenge.
    } finally {
      if (mounted) setState(() => loadingThumbs = false);
    }
  }

  Future<Uint8List?> _bigPage(int index) async {
    if (bytes == null) return null;
    await for (final page
        in Printing.raster(bytes!, pages: [index], dpi: 150)) {
      return page.toPng();
    }
    return null;
  }

  void _toggle(int index) {
    setState(() {
      if (selection.contains(index)) {
        selection.remove(index);
        showActionFeedback(context, FeedbackKind.tap, big: false);
      } else {
        selection.add(index);
        showActionFeedback(context, FeedbackKind.select, big: false);
      }
    });
  }

  void _showBig(int index) {
    showActionFeedback(context, FeedbackKind.tap, big: false);
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Page ${index + 1}',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, color: kInk, fontSize: 16)),
              const SizedBox(height: 10),
              FutureBuilder<Uint8List?>(
                future: _bigPage(index),
                builder: (ctx, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const SizedBox(
                      height: 320,
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  final img = snap.data ?? thumbs[index];
                  if (img == null) {
                    return const SizedBox(
                      height: 200,
                      child: Center(child: Text('Preview nahi ban paya')),
                    );
                  }
                  return ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.of(ctx).size.height * 0.62,
                    ),
                    child: InteractiveViewer(
                      child: Image.memory(img, fit: BoxFit.contain),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Band karo'),
                  ),
                  FilledButton(
                    onPressed: () {
                      _toggle(index);
                      Navigator.pop(ctx);
                    },
                    child: Text(selection.contains(index)
                        ? 'Chunav hatao'
                        : 'Ye page chuno'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Continue: chune hue pages ek output file ban jate hain.
  void _continue() {
    if (selection.isEmpty) {
      showActionFeedback(context, FeedbackKind.error,
          message: 'Pehle page chuno');
      return;
    }
    setState(() {
      outputs.add(OutputPart(
          'part-${outputs.length + 1}', List<int>.from(selection)));
      selection.clear();
    });
    showActionFeedback(context, FeedbackKind.add,
        message: 'File ${outputs.length} taiyaar');
  }

  /// Add: aur pages chun kar dusri file banao (usi PDF se).
  void _addMore() {
    if (selection.isNotEmpty) _continue();
    _scroll.animateTo(0,
        duration: const Duration(milliseconds: 450), curve: Curves.easeOut);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Ab dusri file ke pages chuno, phir Continue dabao')));
  }

  void _applyRange() {
    final pages = parsePages(_rangeController.text, total);
    if (pages.isEmpty) {
      showActionFeedback(context, FeedbackKind.error,
          message: 'Pages samajh nahi aaye');
      return;
    }
    setState(() {
      selection
        ..clear()
        ..addAll(pages);
    });
    showActionFeedback(context, FeedbackKind.select,
        message: '${pages.length} pages chune gaye');
  }

  Future<void> save() async {
    if (bytes == null) return;
    // Agar Continue nahi dabaya par pages chune hain, wo bhi file ban jaye.
    final all = <OutputPart>[
      ...outputs,
      if (selection.isNotEmpty)
        OutputPart('part-${outputs.length + 1}', List<int>.from(selection)),
    ];
    if (all.isEmpty) {
      showActionFeedback(context, FeedbackKind.error,
          message: 'Pehle page chuno');
      return;
    }
    setState(() => busy = true);
    try {
      final files = <XFile>[];
      for (final part in all) {
        if (part.pages.isEmpty) continue;
        final src = PdfDocument(inputBytes: bytes!);
        final out = PdfDocument();
        copyPages(src, out, part.pages);
        src.dispose();
        final file = await writePdf(out, part.name.text);
        files.add(XFile(file.path));
      }
      if (files.isNotEmpty && mounted) {
        showActionFeedback(context, FeedbackKind.split);
        await Future<void>.delayed(const Duration(milliseconds: 650));
        await Share.shareXFiles(files);
        if (mounted) {
          showActionFeedback(context, FeedbackKind.save,
              message: '${files.length} file save ho gayi');
        }
      }
    } catch (e) {
      if (mounted) {
        showActionFeedback(context, FeedbackKind.error);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _thumbCell(int i) {
    final order = selection.indexOf(i);
    final chosen = order >= 0;
    final img = thumbs[i];
    return GestureDetector(
      onTap: () => _toggle(i),
      onLongPress: () => _showBig(i),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: chosen ? kPrimary : const Color(0xFFE3D9F7),
            width: chosen ? 3 : 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: (chosen ? kPrimary : const Color(0xFFB9A8E8))
                  .withValues(alpha: chosen ? 0.35 : 0.18),
              blurRadius: chosen ? 10 : 5,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: img != null
                    ? Image.memory(img, fit: BoxFit.cover)
                    : Container(
                        color: const Color(0xFFF3EEFF),
                        child: const Center(
                          child: Icon(Icons.picture_as_pdf,
                              color: Color(0xFFF15BB5), size: 34),
                        ),
                      ),
              ),
            ),
            if (chosen)
              Positioned(
                top: 5,
                right: 5,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: const BoxDecoration(
                    color: kPrimary,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Text('${order + 1}',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w900)),
                  ),
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 2),
                decoration: BoxDecoration(
                  color: (chosen ? kPrimary : Colors.white)
                      .withValues(alpha: 0.88),
                  borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(12)),
                ),
                child: Text(
                  'Page ${i + 1}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: chosen ? Colors.white : kMuted,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Split PDF')),
      body: PastelBackground(
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.all(16),
          children: [
            OutlinedButton.icon(
              onPressed: busy ? null : pick,
              icon: const Icon(Icons.upload_file),
              label: Text(total > 0 ? '$fileName · $total pages' : fileName,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            if (total == 0)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Text(
                  'PDF chuno, phir pages ki tasveer par tap karke chuno.\n'
                  'Lambe press se page bada dikhega.',
                  style: TextStyle(color: kMuted, height: 1.5),
                ),
              ),
            if (total > 0) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        selection.isEmpty
                            ? 'Pages par tap karke chuno'
                            : '${selection.length} page chune gaye',
                        style: const TextStyle(
                            color: kInk, fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (loadingThumbs)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      ),
                  ],
                ),
              ),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate:
                    const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.72,
                ),
                itemCount: total,
                itemBuilder: (_, i) => _thumbCell(i),
              ),
              const SizedBox(height: 14),
              ExpansionTile(
                title: const Text('Number likh kar chuno (1-3,5)'),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _rangeController,
                            decoration: const InputDecoration(
                                hintText: 'jaise 1-3,5'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        FilledButton(
                          onPressed: _applyRange,
                          style: FilledButton.styleFrom(
                              minimumSize: const Size(90, 50)),
                          child: const Text('Chuno'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: busy ? null : _continue,
                      icon: const Icon(Icons.arrow_forward),
                      label: const Text('Continue'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: busy ? null : _addMore,
                      icon: const Icon(Icons.add),
                      label: const Text('Add'),
                    ),
                  ),
                ],
              ),
            ],
            if (outputs.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.only(top: 22, bottom: 8),
                child: Text('Banayi hui files',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: kInk)),
              ),
              for (int i = 0; i < outputs.length; i++)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: const Color(0xFFEAF2FF),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.picture_as_pdf,
                              color: Color(0xFFF15BB5)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TextField(
                                controller: outputs[i].name,
                                decoration: const InputDecoration(
                                    labelText: 'File ka naam',
                                    isDense: true),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Pages: ${outputs[i].pages.map((p) => p + 1).join(', ')}',
                                style: const TextStyle(
                                    color: kMuted, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline,
                              color: Color(0xFFF15BB5)),
                          onPressed: () {
                            setState(() {
                              outputs[i].name.dispose();
                              outputs.removeAt(i);
                            });
                            showActionFeedback(
                                context, FeedbackKind.delete);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: (busy || bytes == null) ? null : save,
              icon: const Icon(Icons.call_split),
              label: Text(busy ? 'Ban raha hai…' : 'Split & Save'),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
