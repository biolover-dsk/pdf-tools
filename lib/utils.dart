import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

const watermarkText = 'SHUBHAM KUMAWAT';

void addWatermark(PdfDocument doc) {
  for (int i = 0; i < doc.pages.count; i++) {
    final page = doc.pages[i];
    final g = page.graphics;
    final size = page.getClientSize();
    g.save();
    g.setTransparency(0.12);
    g.translateTransform(size.width / 2, size.height / 2);
    g.rotateTransform(-35);
    g.drawString(
      watermarkText,
      PdfStandardFont(PdfFontFamily.helvetica, 42, style: PdfFontStyle.bold),
      brush: PdfSolidBrush(PdfColor(128, 128, 128)),
      bounds: Rect.fromLTWH(-size.width / 2, -30, size.width, 60),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),
    );
    g.restore();
  }
}

void copyPages(PdfDocument src, PdfDocument out, List<int> pages) {
  for (final i in pages) {
    final page = src.pages[i];
    final section = out.sections!.add();
    section.pageSettings.size = page.size;
    section.pageSettings.margins.all = 0;
    final newPage = section.pages.add();
    newPage.graphics.drawPdfTemplate(
      page.createTemplate(),
      Offset.zero,
      page.size,
    );
  }
}

String safeName(String name) =>
    name.replaceAll(RegExp(r'[^\w\- ]'), '-').trim().isEmpty
        ? 'document'
        : name.replaceAll(RegExp(r'[^\w\- ]'), '-').trim();

Future<File> writePdf(PdfDocument doc, String name) async {
  addWatermark(doc);
  final bytes = await doc.save();
  doc.dispose();
  final dir = await getApplicationDocumentsDirectory();
  final file = File('${dir.path}/${safeName(name)}.pdf');
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

Future<void> savePdf(BuildContext context, PdfDocument doc, String name) async {
  final file = await writePdf(doc, name);
  await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
}
