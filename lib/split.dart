import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'utils.dart';

class Part {
  final TextEditingController name;
  final TextEditingController pages;
  Part(String defaultName)
      : name = TextEditingController(text: defaultName),
        pages = TextEditingController(text: '1');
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
  String? path;
  String fileName = 'PDF chunein';
  int total = 0;
  bool busy = false;
  final List<Part> parts = [Part('part-1')];

  Future<void> pick() async {
    const group = XTypeGroup(label: 'PDF', extensions: ['pdf']);
    final file = await openFile(acceptedTypeGroups: [group]);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    final doc = PdfDocument(inputBytes: bytes);
    setState(() {
      path = file.path;
      fileName = file.name;
      total = doc.pages.count;
    });
    doc.dispose();
  }

  Future<void> save() async {
    if (path == null) return;
    setState(() => busy = true);
    try {
      final bytes = await File(path!).readAsBytes();
      final files = <XFile>[];
      for (final part in parts) {
        final pages = parsePages(part.pages.text, total);
        if (pages.isEmpty) continue;
        final src = PdfDocument(inputBytes: bytes);
        final out = PdfDocument();
        copyPages(src, out, pages);
        src.dispose();
        final file = await writePdf(out, part.name.text);
        files.add(XFile(file.path));
      }
      if (files.isNotEmpty) {
        await SharePlus.instance.share(ShareParams(files: files));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Split PDF')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          OutlinedButton.icon(
            onPressed: pick,
            icon: const Icon(Icons.upload_file),
            label: Text(total > 0 ? '$fileName · $total pages' : fileName),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Pages aise likhein: 1-3,5\nHar file ke liye alag pages chun sakte hain. Add dabakar dusri file banayein.',
              style: TextStyle(color: Colors.grey),
            ),
          ),
          for (int i = 0; i < parts.length; i++)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: parts[i].name,
                            decoration: const InputDecoration(labelText: 'File ka naam'),
                          ),
                        ),
                        if (parts.length > 1)
                          IconButton(
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => setState(() => parts.removeAt(i)),
                          ),
                      ],
                    ),
                    TextField(
                      controller: parts[i].pages,
                      keyboardType: TextInputType.text,
                      decoration: const InputDecoration(labelText: 'Pages (jaise 1-3,5)'),
                    ),
                  ],
                ),
              ),
            ),
          TextButton.icon(
            onPressed: () =>
                setState(() => parts.add(Part('part-${parts.length + 1}'))),
            icon: const Icon(Icons.add),
            label: const Text('Add'),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: (busy || path == null) ? null : save,
            child: Text(busy ? 'Ban raha hai…' : 'Split & Save'),
          ),
        ],
      ),
    );
  }
}
