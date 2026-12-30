import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'errors.dart';
import 'feedback.dart';
import 'part5.dart' show pickPdf;
import 'part6.dart' show Library, LibEntry;
import 'settings.dart';
import 'smart_save.dart';
import 'theme.dart';

/// Part 10: PDF Reader dashboard + reader screen.
class ReaderDashboard extends StatefulWidget {
  const ReaderDashboard({super.key});
  @override
  State<ReaderDashboard> createState() => _ReaderDashboardState();
}

class _ReaderDashboardState extends State<ReaderDashboard> {
  List<LibEntry> all = [];
  String query = '';
  bool loading = true;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    final l = await Library.load();
    if (mounted) {
      setState(() {
        all = l.where((e) => !e.deleted).toList();
        loading = false;
      });
    }
  }

  List<LibEntry> get filtered => query.trim().isEmpty
      ? all
      : all
          .where((e) =>
              e.name.toLowerCase().contains(query.trim().toLowerCase()))
          .toList();

  Future<void> openEntry(LibEntry e) async {
    try {
      final bytes = await File(e.path).readAsBytes();
      if (!mounted) return;
      showActionFeedback(context, FeedbackKind.open, big: false);
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) =>
              ReaderScreen(bytes: bytes, name: e.name, path: e.path),
        ),
      );
      refresh();
    } catch (err) {
      if (mounted) await showError(context, err);
    }
  }

  Future<void> openPicker() async {
    final f = await pickPdf();
    if (f == null) return;
    try {
      final bytes = await f.readAsBytes();
      if (!mounted) return;
      showActionFeedback(context, FeedbackKind.open, big: false);
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ReaderScreen(bytes: bytes, name: f.name),
        ),
      );
      refresh();
    } catch (err) {
      if (mounted) await showError(context, err);
    }
  }

  Widget _fileTile(LibEntry e) {
    final size = File(e.path).existsSync() ? File(e.path).lengthSync() : 0;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.picture_as_pdf, color: Colors.red, size: 34),
        title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700, color: kInk)),
        subtitle: Text(
            '${fmtSize(size)}${e.folder.isEmpty ? '' : ' · 📁 ${e.folder}'}'),
        trailing: IconButton(
          icon: Icon(e.favorite ? Icons.star : Icons.star_border,
              color: e.favorite ? Colors.amber : kMuted),
          onPressed: () async {
            e.favorite = !e.favorite;
            await Library.save(all);
            if (mounted) {
              showActionFeedback(context, FeedbackKind.star, big: false);
              setState(() {});
            }
          },
        ),
        onTap: () => openEntry(e),
      ),
    );
  }

  Widget _section(String title, List<LibEntry> items) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Text(title,
            style: const TextStyle(
                fontSize: 17, fontWeight: FontWeight.w800, color: kInk)),
      ),
      for (final e in items.take(12)) _fileTile(e),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final hi = AppSettings.hindi.value;
    final favs = filtered.where((e) => e.favorite).toList();
    return PastelBackground(
      child: RefreshIndicator(
        onRefresh: refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(hi ? 'PDF Reader' : 'PDF Reader',
                style: const TextStyle(
                    fontSize: 24, fontWeight: FontWeight.w900, color: kInk)),
            Text(
                hi
                    ? 'PDF kholo, padho, star karo, Smart Save se bhejo'
                    : 'Open, read, star and Smart-Save your PDFs',
                style: const TextStyle(color: kMuted)),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: openPicker,
              icon: const Icon(Icons.folder_open),
              label: Text(hi ? 'PDF kholo' : 'Open PDF'),
            ),
            const SizedBox(height: 12),
            TextField(
              onChanged: (v) => setState(() => query = v),
              decoration: InputDecoration(
                hintText: hi ? 'Library me khojo…' : 'Search library…',
                prefixIcon: const Icon(Icons.search),
              ),
            ),
            if (loading)
              const Padding(
                padding: EdgeInsets.only(top: 40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (filtered.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 50),
                child: Center(
                  child: Text(
                    hi
                        ? 'Abhi koi PDF nahi hai.\nUpar se PDF kholo, ya Tools se banao.'
                        : 'No PDFs yet.\nOpen one above, or make one in Tools.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: kMuted, fontSize: 16),
                  ),
                ),
              )
            else ...[
              _section(hi ? '⭐ Favorite' : '⭐ Favorites', favs),
              _section(hi ? 'Recent' : 'Recent', filtered),
            ],
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }
}

class ReaderScreen extends StatefulWidget {
  final Uint8List bytes;
  final String name;
  final String? path;
  final String? originalUri;
  const ReaderScreen({
    super.key,
    required this.bytes,
    required this.name,
    this.path,
    this.originalUri,
  });
  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  int pages = 0;
  final _cache = <int, Future<Uint8List?>>{};

  @override
  void initState() {
    super.initState();
    try {
      final d = PdfDocument(inputBytes: widget.bytes);
      pages = d.pages.count;
      d.dispose();
    } catch (_) {
      pages = 0;
    }
  }

  Future<Uint8List?> _pagePng(int i) {
    return _cache.putIfAbsent(i, () async {
      try {
        await for (final page
            in Printing.raster(widget.bytes, pages: [i], dpi: 130)) {
          return await page.toPng();
        }
      } catch (_) {}
      return null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final hi = AppSettings.hindi.value;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.name,
            maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Smart Save',
            icon: const Icon(Icons.save_alt, color: kPrimary),
            onPressed: () {
              showActionFeedback(context, FeedbackKind.save, big: false);
              saveSmart(context,
                  bytes: widget.bytes,
                  name: widget.name,
                  pages: pages,
                  originalUri: widget.originalUri,
                  initialWatermark: false);
            },
          ),
        ],
      ),
      body: PastelBackground(
        child: pages == 0
            ? Center(
                child: Text(
                    hi
                        ? 'Ye PDF khul nahi payi. Password wali ho sakti hai — Unlock tool try karo.'
                        : 'Could not open this PDF. It may be password-protected — try Unlock.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: kMuted, fontSize: 16)))
            : ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: pages,
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(children: [
                    GestureDetector(
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => _ZoomPage(
                              future: _pagePng(i),
                              title: '${widget.name} · ${i + 1}/$pages'),
                        ),
                      ),
                      child: Card(
                        clipBehavior: Clip.antiAlias,
                        child: FutureBuilder<Uint8List?>(
                          future: _pagePng(i),
                          builder: (context, snap) {
                            if (snap.connectionState !=
                                ConnectionState.done) {
                              return const SizedBox(
                                height: 320,
                                child: Center(
                                    child: CircularProgressIndicator()),
                              );
                            }
                            if (snap.data == null) {
                              return const SizedBox(
                                height: 200,
                                child: Center(
                                    child: Icon(Icons.broken_image,
                                        size: 48, color: kMuted)),
                              );
                            }
                            return Image.memory(snap.data!,
                                fit: BoxFit.contain);
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text('${i + 1} / $pages',
                        style: const TextStyle(
                            color: kMuted, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
      ),
    );
  }
}

class _ZoomPage extends StatelessWidget {
  final Future<Uint8List?> future;
  final String title;
  const _ZoomPage({required this.future, required this.title});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: PastelBackground(
        child: FutureBuilder<Uint8List?>(
          future: future,
          builder: (context, snap) {
            if (snap.data == null) {
              return const Center(child: CircularProgressIndicator());
            }
            return InteractiveViewer(
              minScale: 0.5,
              maxScale: 5,
              child: Center(child: Image.memory(snap.data!)),
            );
          },
        ),
      ),
    );
  }
}
