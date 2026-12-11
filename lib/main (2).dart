import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------- النصوص (عربي / إنجليزي) ----------
const _s = {
  'ar': {
    'app': 'مكتبتي', 'add': 'إضافة كتاب', 'search': 'بحث بالمكتبة', 'empty': 'ما عندك كتب بعد.\nاضغط + لإضافة PDF',
    'name': 'الاسم', 'recent': 'آخر فتح', 'added': 'تاريخ الإضافة', 'light': 'فاتح', 'dark': 'داكن',
    'sepia': 'سيبيا', 'goto': 'انتقال لصفحة', 'page': 'رقم الصفحة', 'ok': 'تم', 'cancel': 'إلغاء',
    'bookmarks': 'الإشارات', 'rtl': 'اتجاه التقليب: من اليمين', 'cover': 'تغيير الغلاف', 'delete': 'حذف',
    'rename': 'تغيير الاسم', 'nobm': 'لا توجد إشارات', 'loading': 'جارٍ الإضافة...'
  },
  'en': {
    'app': 'My Library', 'add': 'Add book', 'search': 'Search library', 'empty': 'No books yet.\nTap + to add a PDF',
    'name': 'Name', 'recent': 'Last opened', 'added': 'Date added', 'light': 'Light', 'dark': 'Dark',
    'sepia': 'Sepia', 'goto': 'Go to page', 'page': 'Page number', 'ok': 'OK', 'cancel': 'Cancel',
    'bookmarks': 'Bookmarks', 'rtl': 'Flip direction: right-to-left', 'cover': 'Change cover', 'delete': 'Delete',
    'rename': 'Rename', 'nobm': 'No bookmarks', 'loading': 'Adding...'
  }
};
String t(BuildContext c, String k) =>
    _s[Localizations.localeOf(c).languageCode == 'ar' ? 'ar' : 'en']![k]!;

// ---------- النموذج والتخزين ----------
class Book {
  String id, title, path;
  String? cover;
  bool rtl;
  int last, pages, added, opened;
  List<int> marks;
  Book({required this.id, required this.title, required this.path, this.cover, this.rtl = false,
      this.last = 0, this.pages = 1, int? added, this.opened = 0, List<int>? marks})
      : added = added ?? DateTime.now().millisecondsSinceEpoch, marks = marks ?? [];
  double get progress => pages <= 1 ? 0 : (last + 1) / pages;
  Map toJson() => {'id': id, 'title': title, 'path': path, 'cover': cover, 'rtl': rtl, 'last': last,
        'pages': pages, 'added': added, 'opened': opened, 'marks': marks};
  factory Book.fromJson(Map j) => Book(id: j['id'], title: j['title'], path: j['path'], cover: j['cover'],
      rtl: j['rtl'] ?? false, last: j['last'] ?? 0, pages: j['pages'] ?? 1, added: j['added'],
      opened: j['opened'] ?? 0, marks: List<int>.from(j['marks'] ?? []));
}

class Store extends ChangeNotifier {
  List<Book> books = [];
  ThemeMode mode = ThemeMode.light;
  bool sepia = false;
  late SharedPreferences _p;
  late Directory dir;

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    dir = await getApplicationDocumentsDirectory();
    final raw = _p.getString('books');
    if (raw != null) books = (jsonDecode(raw) as List).map((e) => Book.fromJson(e)).toList();
    final th = _p.getString('theme') ?? 'light';
    setTheme(th, save: false);
  }

  void setTheme(String th, {bool save = true}) {
    sepia = th == 'sepia';
    mode = th == 'dark' ? ThemeMode.dark : ThemeMode.light;
    if (save) _p.setString('theme', th);
    notifyListeners();
  }

  void save() {
    _p.setString('books', jsonEncode(books.map((b) => b.toJson()).toList()));
    notifyListeners();
  }

  Future<void> addPdf() async {
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['pdf']);
    if (f == null || f.path == null) return;
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final dest = '${dir.path}/$id.pdf';
    await File(f.path!).copy(dest);
    final doc = await PdfDocument.openFile(dest);
    final n = doc.pages.length;
    final coverPath = '${dir.path}/$id.png';
    String? cp;
    try {
      final page = doc.pages.first;
      final h = (400 * page.height / page.width).round();
      final img = await page.render(x: 0, y: 0, width: 400, height: h, fullWidth: 400.0, fullHeight: h.toDouble());
      final ui.Image im = await img!.createImage();
      final bd = await im.toByteData(format: ui.ImageByteFormat.png);
      await File(coverPath).writeAsBytes(bd!.buffer.asUint8List());
      cp = coverPath;
      img.dispose();
    } catch (_) {}
    doc.dispose();
    books.add(Book(id: id, title: f.name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), ''),
        path: dest, cover: cp, pages: n));
    save();
  }

  Future<void> setCover(Book b) async {
    final f = await FilePicker.pickFile(type: FileType.image);
    if (f == null || f.path == null) return;
    final dest = '${dir.path}/${b.id}_c${DateTime.now().millisecondsSinceEpoch}.jpg';
    await File(f.path!).copy(dest);
    b.cover = dest;
    save();
  }

  void remove(Book b) {
    for (final p in [b.path, b.cover]) {
      if (p != null) File(p).delete().catchError((_) => File(p));
    }
    books.remove(b);
    save();
  }
}

final store = Store();

// ---------- التطبيق ----------
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  pdfrxFlutterInitialize();
  await store.load();
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (_, __) {
          final seed = const Color(0xFF8D6E4B);
          final light = ThemeData(
              colorScheme: ColorScheme.fromSeed(seedColor: seed).copyWith(),
              scaffoldBackgroundColor: store.sepia ? const Color(0xFFF1E4C8) : const Color(0xFFFAF3E3),
              useMaterial3: true);
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            themeMode: store.mode,
            theme: light,
            darkTheme: ThemeData(
                colorScheme: ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark), useMaterial3: true),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate
            ],
            home: const Library(),
          );
        },
      );
}

// ---------- المكتبة ----------
class Library extends StatefulWidget {
  const Library({super.key});
  @override
  State<Library> createState() => _LibraryState();
}

class _LibraryState extends State<Library> {
  String q = '', sort = 'recent';
  bool searching = false, busy = false;

  @override
  Widget build(BuildContext context) {
    var list = store.books.where((b) => b.title.toLowerCase().contains(q.toLowerCase())).toList();
    list.sort((a, b) => switch (sort) {
          'name' => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          'added' => b.added.compareTo(a.added),
          _ => b.opened.compareTo(a.opened),
        });
    return Scaffold(
      appBar: AppBar(
        title: searching
            ? TextField(
                autofocus: true,
                decoration: InputDecoration(hintText: t(context, 'search'), border: InputBorder.none),
                onChanged: (v) => setState(() => q = v))
            : Text(t(context, 'app')),
        actions: [
          IconButton(
              icon: Icon(searching ? Icons.close : Icons.search),
              onPressed: () => setState(() {
                    searching = !searching;
                    q = '';
                  })),
          PopupMenuButton<String>(
              icon: const Icon(Icons.sort),
              onSelected: (v) => setState(() => sort = v),
              itemBuilder: (_) => [
                    for (final k in ['recent', 'name', 'added'])
                      PopupMenuItem(value: k, child: Text(t(context, k)))
                  ]),
          PopupMenuButton<String>(
              icon: const Icon(Icons.palette_outlined),
              onSelected: store.setTheme,
              itemBuilder: (_) => [
                    for (final k in ['light', 'dark', 'sepia']) PopupMenuItem(value: k, child: Text(t(context, k)))
                  ]),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: busy
            ? null
            : () async {
                setState(() => busy = true);
                await store.addPdf();
                if (mounted) setState(() => busy = false);
              },
        child: busy ? const CircularProgressIndicator() : const Icon(Icons.add),
      ),
      body: list.isEmpty
          ? Center(child: Text(t(context, 'empty'), textAlign: TextAlign.center))
          : GridView.builder(
              padding: const EdgeInsets.all(14),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2, childAspectRatio: 0.58, crossAxisSpacing: 14, mainAxisSpacing: 14),
              itemCount: list.length,
              itemBuilder: (_, i) => BookTile(list[i])),
    );
  }
}

class BookTile extends StatelessWidget {
  final Book b;
  const BookTile(this.b, {super.key});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () async {
          b.opened = DateTime.now().millisecondsSinceEpoch;
          store.save();
          await Navigator.push(context, MaterialPageRoute(builder: (_) => Reader(b)));
          store.save();
        },
        onLongPress: () => _menu(context),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  color: Colors.brown.shade200,
                  boxShadow: const [BoxShadow(blurRadius: 8, offset: Offset(2, 4), color: Colors.black38)]),
              clipBehavior: Clip.antiAlias,
              width: double.infinity,
              child: Stack(fit: StackFit.expand, children: [
                if (b.cover != null && File(b.cover!).existsSync())
                  Image.file(File(b.cover!), fit: BoxFit.cover)
                else
                  const Icon(Icons.menu_book, size: 48),
                Positioned(left: 0, right: 0, bottom: 0, child: LinearProgressIndicator(value: b.progress, minHeight: 5)),
              ]),
            ),
          ),
          const SizedBox(height: 6),
          Text(b.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
          Text('${(b.progress * 100).round()}%', style: const TextStyle(fontSize: 12)),
        ]),
      );

  void _menu(BuildContext context) => showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
                leading: const Icon(Icons.image),
                title: Text(t(context, 'cover')),
                onTap: () {
                  Navigator.pop(context);
                  store.setCover(b);
                }),
            ListTile(
                leading: const Icon(Icons.edit),
                title: Text(t(context, 'rename')),
                onTap: () async {
                  Navigator.pop(context);
                  final c = TextEditingController(text: b.title);
                  final ok = await showDialog<bool>(
                      context: context,
                      builder: (d) => AlertDialog(content: TextField(controller: c), actions: [
                            TextButton(onPressed: () => Navigator.pop(d, true), child: Text(t(context, 'ok')))
                          ]));
                  if (ok == true && c.text.trim().isNotEmpty) {
                    b.title = c.text.trim();
                    store.save();
                  }
                }),
            ListTile(
                leading: const Icon(Icons.delete, color: Colors.red),
                title: Text(t(context, 'delete')),
                onTap: () {
                  Navigator.pop(context);
                  store.remove(b);
                }),
          ])));
}

// ---------- صفحة PDF مرسومة يدوياً ----------
class PageImg extends StatefulWidget {
  final PdfDocument doc;
  final int index;
  const PageImg(this.doc, this.index, {super.key});
  @override
  State<PageImg> createState() => _PageImgState();
}

class _PageImgState extends State<PageImg> {
  ui.Image? img;
  bool started = false;

  Future<void> _render(double w) async {
    started = true;
    try {
      final page = widget.doc.pages[widget.index];
      final pw = w.round().clamp(200, 1600);
      final ph = (pw * page.height / page.width).round();
      final r = await page.render(x: 0, y: 0, width: pw, height: ph, fullWidth: pw.toDouble(), fullHeight: ph.toDouble());
      final im = await r!.createImage();
      r.dispose();
      if (mounted) setState(() => img = im);
    } catch (e) {
      debugPrint('render error: $e');
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (c, box) {
        if (!started) _render(box.maxWidth * MediaQuery.of(c).devicePixelRatio);
        return Container(
          color: Colors.white,
          alignment: Alignment.center,
          child: img == null
              ? const CircularProgressIndicator()
              : FittedBox(fit: BoxFit.contain, child: RawImage(image: img, scale: 1)),
        );
      });
}

// ---------- القارئ ----------
class Reader extends StatefulWidget {
  final Book b;
  const Reader(this.b, {super.key});
  @override
  State<Reader> createState() => _ReaderState();
}

class _ReaderState extends State<Reader> {
  PdfDocument? doc;
  late PageController pc;
  late int cur;
  bool bars = true;
  Book get b => widget.b;

  @override
  void initState() {
    super.initState();
    cur = b.last;
    pc = PageController(initialPage: cur);
    PdfDocument.openFile(b.path).then((d) => setState(() => doc = d));
  }

  @override
  void dispose() {
    doc?.dispose();
    pc.dispose();
    super.dispose();
  }

  void jump(int i) {
    pc.jumpToPage(i.clamp(0, b.pages - 1));
  }

  Future<void> goTo() async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
              title: Text(t(context, 'goto')),
              content: TextField(
                  controller: c, autofocus: true, keyboardType: TextInputType.number,
                  decoration: InputDecoration(hintText: '${t(context, 'page')} (1-${b.pages})')),
              actions: [TextButton(onPressed: () => Navigator.pop(d, true), child: Text(t(context, 'ok')))],
            ));
    final n = int.tryParse(c.text);
    if (ok == true && n != null) jump(n - 1);
  }

  void showMarks() => showModalBottomSheet(
      context: context,
      builder: (_) => b.marks.isEmpty
          ? SizedBox(height: 120, child: Center(child: Text(t(context, 'nobm'))))
          : ListView(children: [
              for (final m in (b.marks..sort()))
                ListTile(
                    leading: const Icon(Icons.bookmark),
                    title: Text('${t(context, 'page')} ${m + 1}'),
                    onTap: () {
                      Navigator.pop(context);
                      jump(m);
                    })
            ]));

  @override
  Widget build(BuildContext context) {
    final rtl = b.rtl;
    final marked = b.marks.contains(cur);
    return Scaffold(
      backgroundColor: const Color(0xFF3E2F25),
      appBar: bars
          ? AppBar(title: Text(b.title, overflow: TextOverflow.ellipsis), actions: [
              IconButton(
                  icon: Icon(marked ? Icons.bookmark : Icons.bookmark_border),
                  onPressed: () => setState(() => marked ? b.marks.remove(cur) : b.marks.add(cur))),
              IconButton(icon: const Icon(Icons.bookmarks_outlined), onPressed: showMarks),
              IconButton(icon: const Icon(Icons.pin_outlined), onPressed: goTo),
              PopupMenuButton(
                  itemBuilder: (_) => [
                        CheckedPopupMenuItem(
                            checked: rtl, value: 1, child: Text(t(context, 'rtl'))),
                      ],
                  onSelected: (_) => setState(() => b.rtl = !b.rtl)),
            ])
          : null,
      body: doc == null
          ? const Center(child: CircularProgressIndicator())
          : GestureDetector(
              onDoubleTap: () => setState(() => bars = !bars),
              child: PageView.builder(
                key: ValueKey(rtl),
                controller: pc,
                reverse: rtl,
                itemCount: b.pages,
                onPageChanged: (i) => setState(() {
                  cur = i;
                  b.last = i;
                }),
                itemBuilder: (_, i) => AnimatedBuilder(
                  animation: pc,
                  builder: (_, child) {
                    double v = 0;
                    if (pc.hasClients && pc.position.haveDimensions) v = ((pc.page ?? i.toDouble()) - i).clamp(-1.0, 1.0);
                    final m = Matrix4.identity()
                      ..setEntry(3, 2, 0.0012)
                      ..rotateY(v * pi / 3 * (rtl ? -1 : 1));
                    return Opacity(
                        opacity: 1 - v.abs() * 0.4,
                        child: Transform(
                            alignment: (v * (rtl ? -1 : 1)) > 0 ? Alignment.centerRight : Alignment.centerLeft,
                            transform: m,
                            child: child));
                  },
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: const BoxDecoration(color: Colors.white, boxShadow: [
                      BoxShadow(blurRadius: 10, color: Colors.black54, offset: Offset(0, 3))
                    ]),
                    child: PageImg(doc!, i),
                  ),
                ),
              ),
            ),
      bottomNavigationBar: bars && doc != null
          ? Container(
              color: Theme.of(context).colorScheme.surface,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: SafeArea(
                child: Row(children: [
                  Text('${cur + 1}/${b.pages}'),
                  Expanded(
                      child: Directionality(
                    textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                    child: Slider(
                        value: cur.toDouble().clamp(0, max(0, b.pages - 1).toDouble()),
                        min: 0,
                        max: max(1, b.pages - 1).toDouble(),
                        onChanged: (v) => jump(v.round())),
                  )),
                ]),
              ))
          : null,
    );
  }
}
