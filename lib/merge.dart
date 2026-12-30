import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'utils.dart';

class Merge extends StatefulWidget {
  final bool images;
  const Merge({super.key, this.images = false});
  @override
  State<Merge> createState() => _MergeState();
}

class _MergeState extends State<Merge> {
  final List<XFile> files = [];
  bool busy = false;

  Future<void> pick() async {
    final group = XTypeGroup(
      label: widget.images ? 'Images' : 'PDF',
      extensions: widget.images ? ['jpg', 'jpeg', 'png'] : ['pdf'],
    );
    final chosen = await openFiles(acceptedTypeGroups: [group]);
    if (chosen.isNotEmpty) setState(() => files.addAll(chosen));
  }

  Future<void> make() async {
    if (files.isEmpty) return;
    setState(() => busy = true);
    try {
      final out = PdfDocument();
      if (widget.images) {
        for (final f in files) {
          final bytes = await f.readAsBytes();
          final page = out.pages.add();
          final size = page.getClientSize();
          page.graphics.drawImage(
            PdfBitmap(bytes),
            Rect.fromLTWH(24, 24, size.width - 48, size.height - 48),
          );
        }
      } else {
        for (final f in files) {
          final bytes = await f.readAsBytes();
          final src = PdfDocument(inputBytes: bytes);
          copyPages(src, out, List.generate(src.pages.count, (i) => i));
          src.dispose();
        }
      }
      if (mounted) {
        await savePdf(context, out, widget.images ? 'images' : 'merged');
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
      appBar: AppBar(title: Text(widget.images ? 'Image to PDF' : 'Merge PDF')),
      body: ReorderableListView.builder(
        padding: const EdgeInsets.all(16),
        header: OutlinedButton.icon(
          onPressed: pick,
          icon: const Icon(Icons.add),
          label: Text(widget.images ? 'Images chunein' : 'PDF files chunein'),
        ),
        footer: const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text('Files ko upar-neeche drag karke order badal sakte hain.',
              style: TextStyle(color: Colors.grey)),
        ),
        itemCount: files.length,
        onReorder: (oldIndex, newIndex) {
          setState(() {
            if (newIndex > oldIndex) newIndex--;
            final item = files.removeAt(oldIndex);
            files.insert(newIndex, item);
          });
        },
        itemBuilder: (context, i) {
          final f = files[i];
          return Card(
            key: ObjectKey(f),
            child: ListTile(
              leading: const Icon(Icons.drag_handle),
              title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () => setState(() => files.removeAt(i)),
              ),
            ),
          );
        },
      ),
      bottomNavigationBar: Padding(
        padding: const EdgeInsets.all(16),
        child: FilledButton(
          onPressed: (busy || files.isEmpty) ? null : make,
          child: Text(busy
              ? 'Ban raha hai…'
              : (widget.images ? 'PDF banayein' : 'Merge & Save')),
        ),
      ),
    );
  }
}
