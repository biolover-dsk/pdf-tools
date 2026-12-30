import 'dart:io';

import 'package:flutter/material.dart' hide Split;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'export.dart';
import 'feedback.dart';
import 'image_scan_pdf.dart';
import 'merge.dart';
import 'pages.dart';
import 'part5.dart';
import 'part6.dart';
import 'part7.dart';
import 'part8.dart';
import 'part13.dart';
import 'part15.dart';
import 'password.dart';
import 'settings.dart';
import 'theme.dart';
import 'split.dart';
import 'reader.dart';
import 'tool_logo.dart';

class ToolsPage extends StatelessWidget {
  const ToolsPage({super.key});

  void _open(BuildContext context, Widget page) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  /// Har tool ki apni animation + sound style.
  FeedbackKind _feedbackFor(LogoKind kind) => switch (kind) {
        LogoKind.wordToPdf || LogoKind.pdfToWord || LogoKind.excelToPdf =>
          FeedbackKind.convert,
        LogoKind.imageToPdf || LogoKind.pdfToImage || LogoKind.longImage =>
          FeedbackKind.image,
        LogoKind.scan => FeedbackKind.scan,
        LogoKind.textToPdf || LogoKind.addText => FeedbackKind.text,
        LogoKind.editText => FeedbackKind.edit,
        LogoKind.annotate => FeedbackKind.annotate,
        LogoKind.sign => FeedbackKind.sign,
        LogoKind.watermark => FeedbackKind.watermark,
        LogoKind.pageNumbers || LogoKind.managePages => FeedbackKind.page,
        LogoKind.rotate => FeedbackKind.rotate,
        LogoKind.split => FeedbackKind.split,
        LogoKind.merge => FeedbackKind.merge,
        LogoKind.deletePages => FeedbackKind.delete,
        LogoKind.compress => FeedbackKind.compress,
        LogoKind.lock => FeedbackKind.lock,
        LogoKind.unlock => FeedbackKind.unlock,
        LogoKind.recent => FeedbackKind.open,
        LogoKind.favorite => FeedbackKind.star,
        LogoKind.folder => FeedbackKind.folder,
        LogoKind.importFile => FeedbackKind.importFile,
        LogoKind.recycle => FeedbackKind.recycle,
        LogoKind.printDoc => FeedbackKind.print,
        LogoKind.ocr => FeedbackKind.scan,
        LogoKind.readAloud => FeedbackKind.text,
        LogoKind.batch => FeedbackKind.success,
        LogoKind.privateFolder => FeedbackKind.lock,
        LogoKind.settings => FeedbackKind.tap,
      };

  Widget _tool(BuildContext context, LogoKind kind, String name, Color color, [Widget? page]) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () async {
        // Har tool khulte waqt usi style ki animation + halki sound.
        showActionFeedback(context, _feedbackFor(kind), message: name);
        if (page != null) {
          await Future<void>.delayed(const Duration(milliseconds: 380));
          if (context.mounted) _open(context, page);
        } else {
          await Future<void>.delayed(const Duration(milliseconds: 380));
          if (context.mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text('$name jald aayega')));
          }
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
    return PastelBackground(
        child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _section('Convert', [
            _tool(context, LogoKind.wordToPdf, 'Word to PDF', Colors.blue, const OfficeTool(mode: OfficeMode.wordToPdf)),
            _tool(context, LogoKind.pdfToWord, 'PDF to Word', Colors.red, const OfficeTool(mode: OfficeMode.pdfToWord)),
            _tool(context, LogoKind.imageToPdf, 'Image to PDF', Colors.green, const ImageScanPdfTool(mode: ImagePdfMode.image)),
            _tool(context, LogoKind.scan, 'Scan to PDF', Colors.teal, const ImageScanPdfTool(mode: ImagePdfMode.scan)),
            _tool(context, LogoKind.textToPdf, 'Text to PDF', Colors.orange, const TextToPdfPro()),
            _tool(context, LogoKind.pdfToImage, 'PDF to image', Colors.purple, const ExportTool(long: false)),
            _tool(context, LogoKind.longImage, 'Long image', Colors.indigo, const ExportTool(long: true)),
            _tool(context, LogoKind.excelToPdf, 'Excel to PDF', Colors.green, const OfficeTool(mode: OfficeMode.excelToPdf)),
          ]),
          _section('Edit', [
            _tool(context, LogoKind.editText, 'Edit text', Colors.blue, const ProEditorTool(mode: ProMode.editText)),
            _tool(context, LogoKind.addText, 'Add text', Colors.teal, const ProEditorTool(mode: ProMode.addText)),
            _tool(context, LogoKind.annotate, 'Annotate', Colors.purple, const DrawTool(mode: DrawMode.annotate)),
            _tool(context, LogoKind.sign, 'Sign', Colors.pink, const ProEditorTool(mode: ProMode.sign)),
            _tool(context, LogoKind.watermark, 'Add watermark', Colors.cyan, const ProEditorTool(mode: ProMode.watermark)),
            _tool(context, LogoKind.pageNumbers, 'Page numbers', Colors.orange, const ProEditorTool(mode: ProMode.pageNumbers)),
            _tool(context, LogoKind.rotate, 'Rotate', Colors.indigo, const PagesTool(mode: PagesMode.rotate)),
          ]),
          _section('Manage', [
            _tool(context, LogoKind.split, 'Split', Colors.blue, const Split()),
            _tool(context, LogoKind.merge, 'Merge', Colors.purple, const Merge()),
            _tool(context, LogoKind.managePages, 'Manage pages', Colors.teal, const PagesTool(mode: PagesMode.manage)),
            _tool(context, LogoKind.deletePages, 'Delete pages', Colors.red, const PagesTool(mode: PagesMode.deletePages)),
            _tool(context, LogoKind.compress, 'Compress', Colors.orange, const CompressorPro()),
            _tool(context, LogoKind.lock, 'Lock', Colors.pink, const PasswordTool(lock: true)),
            _tool(context, LogoKind.unlock, 'Unlock', Colors.green, const PasswordTool(lock: false)),
          ]),
          _section('Other', [
            _tool(context, LogoKind.recent, 'Recent', Colors.blue, const LibraryTool(mode: LibraryMode.recent)),
            _tool(context, LogoKind.favorite, 'Favorite', Colors.red, const LibraryTool(mode: LibraryMode.favorite)),
            _tool(context, LogoKind.folder, 'Folder', Colors.amber, const LibraryTool(mode: LibraryMode.folder)),
            _tool(context, LogoKind.importFile, 'Import', Colors.teal, const LibraryTool(mode: LibraryMode.importFile)),
            _tool(context, LogoKind.recycle, 'Recycle bin', Colors.grey, const LibraryTool(mode: LibraryMode.recycle)),
            _tool(context, LogoKind.printDoc, 'Print', Colors.indigo, const PrintTool()),
            _tool(context, LogoKind.ocr, 'OCR', Colors.teal, const OcrTool()),
            _tool(context, LogoKind.readAloud, 'Read aloud', Colors.deepOrange, const ReadAloudTool()),
            _tool(context, LogoKind.batch, 'Batch', Colors.indigo, const BatchTool()),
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
    );
  }
}

/// Part 10 shell: neeche 2 tab (PDF Reader default + Tools),
/// upar right drawer (Account / Private Folder / Settings / Support).
/// Android "Open with" se aayi PDF seedha Reader me khulti hai.
class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int tab = 0;
  String nickname = 'SHUBHAM KUMAWAT';
  String? photoPath;
  static const _openChannel = MethodChannel('pdftools/openwith');

  @override
  void initState() {
    super.initState();
    _loadAccount();
    _openChannel.setMethodCallHandler((call) async {
      if (call.method == 'openPdf') {
        final m = Map<String, dynamic>.from(call.arguments as Map);
        await _openExternal(m);
      }
    });
    _checkInitial();
  }

  Future<void> _checkInitial() async {
    try {
      final m = await _openChannel.invokeMapMethod<String, dynamic>('getInitial');
      if (m != null && m['path'] != null) await _openExternal(m);
    } catch (_) {}
  }

  Future<void> _openExternal(Map<String, dynamic> m) async {
    try {
      final path = m['path'] as String?;
      if (path == null) return;
      final bytes = await File(path).readAsBytes();
      if (!mounted) return;
      setState(() => tab = 0);
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ReaderScreen(
            bytes: bytes,
            name: (m['name'] as String?) ?? 'document.pdf',
            path: path,
            originalUri: m['uri'] as String?,
          ),
        ),
      );
    } catch (_) {}
  }

  Future<void> _loadAccount() async {
    try {
      final p = await SharedPreferences.getInstance();
      final docs = await getApplicationDocumentsDirectory();
      final photo = File('${docs.path}/profile.jpg');
      if (mounted) {
        setState(() {
          nickname = p.getString('nickname') ?? 'SHUBHAM KUMAWAT';
          photoPath = photo.existsSync() ? photo.path : null;
        });
      }
    } catch (_) {}
  }

  Future<void> _editAccount() async {
    final ctrl = TextEditingController(text: nickname);
    String? pickedPhoto;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(AppSettings.t('Account', 'Account')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            GestureDetector(
              onTap: () async {
                final img = await ImagePicker()
                    .pickImage(source: ImageSource.gallery, imageQuality: 85);
                if (img != null) setD(() => pickedPhoto = img.path);
              },
              child: CircleAvatar(
                radius: 42,
                backgroundColor: const Color(0xFFEAF2FF),
                backgroundImage: pickedPhoto != null
                    ? FileImage(File(pickedPhoto!))
                    : (photoPath != null ? FileImage(File(photoPath!)) : null),
                child: (pickedPhoto == null && photoPath == null)
                    ? const Icon(Icons.add_a_photo,
                        size: 34, color: kPrimary)
                    : null,
              ),
            ),
            const SizedBox(height: 6),
            Text(AppSettings.t('Photo badalne ke liye tap karo',
                'Tap to change photo'),
                style: const TextStyle(color: kMuted, fontSize: 12)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              decoration: InputDecoration(
                  labelText: AppSettings.t('Nickname', 'Nickname')),
            ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(AppSettings.t('Save karo', 'Save'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      final p = await SharedPreferences.getInstance();
      final name = ctrl.text.trim().isEmpty ? 'SHUBHAM KUMAWAT' : ctrl.text.trim();
      await p.setString('nickname', name);
      String? newPhoto = photoPath;
      if (pickedPhoto != null) {
        final docs = await getApplicationDocumentsDirectory();
        final dest = File('${docs.path}/profile.jpg');
        await File(pickedPhoto!).copy(dest.path);
        newPhoto = dest.path;
      }
      if (mounted) {
        setState(() { nickname = name; photoPath = newPhoto; });
        showActionFeedback(context, FeedbackKind.save,
            message: AppSettings.t('Account save ho gaya', 'Account saved'));
      }
    } catch (_) {}
  }

  Future<void> _openPrivate() async {
    Navigator.pop(context); // drawer band
    var ok = true;
    try {
      final auth = LocalAuthentication();
      if (await auth.isDeviceSupported()) {
        ok = await auth.authenticate(
          localizedReason: AppSettings.t(
              'Private folder kholne ke liye fingerprint / PIN do',
              'Use fingerprint / PIN to open private folder'),
          options: const AuthenticationOptions(stickyAuth: true),
        );
      }
    } catch (_) {
      ok = true; // phone me lock nahi hai to rokna nahi
    }
    if (!ok || !mounted) return;
    showActionFeedback(context, FeedbackKind.unlock, big: false);
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => const PrivateFolderTool()));
  }

  Future<void> _supportWhatsApp() async {
    final uri = Uri.parse('https://wa.me/919571785468?text=Hello');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('WhatsApp nahi khula. Number: 9571785468')));
      }
    }
  }

  Future<void> _supportInstagram() async {
    await Clipboard.setData(const ClipboardData(text: 'Hello'));
    final uri = Uri.parse('https://ig.me/m/shubham.kumawat__');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      await launchUrl(
          Uri.parse('https://www.instagram.com/shubham.kumawat__/'),
          mode: LaunchMode.externalApplication);
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppSettings.t(
              '"Hello" copy ho gaya, Instagram me paste kar do',
              '"Hello" copied, paste it in Instagram'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final hi = AppSettings.hindi.value;
    return Scaffold(
      appBar: AppBar(
        title: const Text('PDF Tools SHUBH'),
        actions: [
          ValueListenableBuilder<bool>(
            valueListenable: SoundSettings.muted,
            builder: (context, muted, _) => IconButton(
              tooltip: muted ? 'Sound on karo' : 'Sound band karo',
              icon: Icon(muted ? Icons.volume_off : Icons.volume_up,
                  color: kPrimary),
              onPressed: () {
                SoundSettings.muted.value = !muted;
                AppSettings.setSound(muted);
                if (muted) {
                  showActionFeedback(context, FeedbackKind.tap, big: false);
                }
              },
            ),
          ),
          Builder(
            builder: (ctx) => IconButton(
              tooltip: 'Menu',
              icon: const Icon(Icons.menu, color: kPrimary),
              onPressed: () => Scaffold.of(ctx).openEndDrawer(),
            ),
          ),
        ],
      ),
      endDrawer: Drawer(
        child: PastelBackground(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              DrawerHeader(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(colors: [
                    Color(0xFF066CFF),
                    Color(0xFF9B5DE5),
                  ]),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    CircleAvatar(
                      radius: 34,
                      backgroundColor: Colors.white24,
                      backgroundImage: photoPath != null
                          ? FileImage(File(photoPath!))
                          : null,
                      child: photoPath == null
                          ? const Icon(Icons.person,
                              size: 36, color: Colors.white)
                          : null,
                    ),
                    const SizedBox(height: 10),
                    Text(nickname,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w900)),
                    const Text('PDF Tools SHUBH',
                        style: TextStyle(color: Colors.white70)),
                  ],
                ),
              ),
              ListTile(
                leading: const Icon(Icons.account_circle, color: kPrimary),
                title: Text(hi ? 'Account' : 'Account'),
                subtitle: Text(hi
                    ? 'Photo aur nickname badlo'
                    : 'Change photo and nickname'),
                onTap: () {
                  Navigator.pop(context);
                  _editAccount();
                },
              ),
              ListTile(
                leading: const Icon(Icons.lock_person, color: Colors.brown),
                title: const Text('Private Folder'),
                subtitle: Text(hi
                    ? 'Fingerprint / PIN se khulega'
                    : 'Unlocks with fingerprint / PIN'),
                onTap: _openPrivate,
              ),
              ListTile(
                leading: const Icon(Icons.settings, color: Colors.blueGrey),
                title: const Text('Settings'),
                subtitle: Text(hi
                    ? 'Watermark, sound, animation, bhasha, app lock'
                    : 'Watermark, sound, animation, language, app lock'),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const SettingsPage()));
                },
              ),
              const Divider(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Text(hi ? 'Support' : 'Support',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, color: kMuted)),
              ),
              ListTile(
                leading: const Icon(Icons.chat, color: Color(0xFF25D366)),
                title: const Text('WhatsApp Support'),
                subtitle: const Text('9571785468 · "Hello" bhejo'),
                onTap: () {
                  Navigator.pop(context);
                  _supportWhatsApp();
                },
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt, color: Color(0xFFE1306C)),
                title: const Text('Instagram Support'),
                subtitle: const Text('@shubham.kumawat__'),
                onTap: () {
                  Navigator.pop(context);
                  _supportInstagram();
                },
              ),
              const SizedBox(height: 20),
              const Center(
                child: Text('SHUBHAM KUMAWAT',
                    style: TextStyle(
                        color: kMuted,
                        letterSpacing: 3,
                        fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      ),
      body: IndexedStack(
        index: tab,
        children: const [ReaderDashboard(), ToolsPage()],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) {
          setState(() => tab = i);
          showActionFeedback(
              context, i == 0 ? FeedbackKind.open : FeedbackKind.tap,
              big: false);
        },
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.menu_book_outlined),
            selectedIcon: const Icon(Icons.menu_book),
            label: hi ? 'PDF Reader' : 'PDF Reader',
          ),
          NavigationDestination(
            icon: const Icon(Icons.grid_view_outlined),
            selectedIcon: const Icon(Icons.grid_view),
            label: 'Tools',
          ),
        ],
      ),
    );
  }
}
