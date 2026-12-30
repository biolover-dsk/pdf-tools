import 'package:flutter/material.dart' hide Split;
import 'feedback.dart';
import 'merge.dart';
import 'theme.dart';
import 'split.dart';
import 'tool_logo.dart';

class Home extends StatelessWidget {
  const Home({super.key});

  void _open(BuildContext context, Widget page) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  Widget _tool(BuildContext context, LogoKind kind, String name, Color color, [Widget? page]) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () {
        showActionFeedback(context, FeedbackKind.tap, big: false);
        if (page != null) {
          _open(context, page);
        } else {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('$name jald aayega')));
        }
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ToolLogo(kind: kind, color: color),
          const SizedBox(height: 6),
          Text(
            name,
            textAlign: TextAlign.center,
             style: const TextStyle(fontSize: 12, color: kInk, fontWeight: FontWeight.w600),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _section(String title, List<Widget> tools) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 22, bottom: 12),
          child: Text(title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: kInk)),
        ),
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 14,
          crossAxisSpacing: 8,
          childAspectRatio: 0.78,
          children: tools,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('PDF Tools'),
        actions: [
          ValueListenableBuilder<bool>(
            valueListenable: SoundSettings.muted,
            builder: (context, muted, _) => IconButton(
              tooltip: muted ? 'Sound on karo' : 'Sound band karo',
              icon: Icon(muted ? Icons.volume_off : Icons.volume_up,
                  color: kPrimary),
              onPressed: () {
                SoundSettings.muted.value = !muted;
                if (!muted) {
                  // band karte waqt chup, on karte waqt chhoti si awaaz
                } else {
                  showActionFeedback(context, FeedbackKind.tap, big: false);
                }
              },
            ),
          ),
        ],
      ),
      body: PastelBackground(
        child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _section('Convert', [
            _tool(context, LogoKind.wordToPdf, 'Word to PDF', Colors.blue),
            _tool(context, LogoKind.pdfToWord, 'PDF to Word', Colors.red),
            _tool(context, LogoKind.imageToPdf, 'Image to PDF', Colors.green, const Merge(images: true)),
            _tool(context, LogoKind.scan, 'Scan to PDF', Colors.teal),
            _tool(context, LogoKind.textToPdf, 'Text to PDF', Colors.orange),
            _tool(context, LogoKind.pdfToImage, 'PDF to image', Colors.purple),
            _tool(context, LogoKind.longImage, 'Long image', Colors.indigo),
            _tool(context, LogoKind.excelToPdf, 'Excel to PDF', Colors.green),
          ]),
          _section('Edit', [
            _tool(context, LogoKind.editText, 'Edit text', Colors.blue),
            _tool(context, LogoKind.addText, 'Add text', Colors.teal),
            _tool(context, LogoKind.annotate, 'Annotate', Colors.purple),
            _tool(context, LogoKind.sign, 'Sign', Colors.pink),
            _tool(context, LogoKind.watermark, 'Add watermark', Colors.cyan),
            _tool(context, LogoKind.pageNumbers, 'Page numbers', Colors.orange),
            _tool(context, LogoKind.rotate, 'Rotate', Colors.indigo),
          ]),
          _section('Manage', [
            _tool(context, LogoKind.split, 'Split', Colors.blue, const Split()),
            _tool(context, LogoKind.merge, 'Merge', Colors.purple, const Merge()),
            _tool(context, LogoKind.managePages, 'Manage pages', Colors.teal),
            _tool(context, LogoKind.deletePages, 'Delete pages', Colors.red),
            _tool(context, LogoKind.compress, 'Compress', Colors.orange),
            _tool(context, LogoKind.lock, 'Lock', Colors.grey),
            _tool(context, LogoKind.unlock, 'Unlock', Colors.green),
          ]),
          _section('Other', [
            _tool(context, LogoKind.recent, 'Recent', Colors.blue),
            _tool(context, LogoKind.favorite, 'Favorite', Colors.red),
            _tool(context, LogoKind.folder, 'Folder', Colors.amber),
            _tool(context, LogoKind.importFile, 'Import', Colors.teal),
            _tool(context, LogoKind.recycle, 'Recycle bin', Colors.grey),
            _tool(context, LogoKind.printDoc, 'Print', Colors.indigo),
          ]),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: Text('SHUBHAM KUMAWAT',
                  style: TextStyle(color: kMuted, letterSpacing: 3, fontWeight: FontWeight.bold)),
            ),
          ),
        ],
        ),
      ),
    );
  }
}
