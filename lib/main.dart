import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'search.dart';

class Aya {
  Aya(List j) : sura = j[0], no = j[1], name = j[2], text = j[3];
  final int sura, no;
  final String name, text;
}

const gold = Color(0xFFD4AF6A);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final raw = await rootBundle.loadString('assets/data/quran.json');
  final q = [for (final j in jsonDecode(raw)) Aya(j)];
  final csv = await rootBundle.loadString('assets/data/athman.csv');
  final at = <int>[];
  for (final l in csv.split('\n')) {
    final p = l.trim().split(',');
    if (l.startsWith('#') || p.length != 2) continue;
    at.add(q.indexWhere((a) => a.sura == int.parse(p[0]) && a.no == int.parse(p[1])));
  }
  final prefs = await SharedPreferences.getInstance();
  WakelockPlus.enable();
  runApp(App(q, at.length == 480 ? at : null, prefs));
}

class App extends StatefulWidget {
  const App(this.q, this.athman, this.prefs, {super.key});
  final List<Aya> q;
  final List<int>? athman;
  final SharedPreferences prefs;
  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> {
  late bool dark = widget.prefs.getBool('dark') ?? true;
  @override
  Widget build(BuildContext context) {
    final bg = dark ? const Color(0xFF062A22) : const Color(0xFFF3F6EE);
    final ink = dark ? const Color(0xFFF5EFDC) : const Color(0xFF14241D);
    final accent = dark ? gold : const Color(0xFF0F5C47);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: dark ? Brightness.dark : Brightness.light,
        scaffoldBackgroundColor: bg,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F5C47),
            brightness: dark ? Brightness.dark : Brightness.light)
            .copyWith(primary: accent, surface: bg, onSurface: ink),
      ),
      builder: (c, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
      home: Reader(widget.q, widget.athman, widget.prefs, () {
        setState(() => dark = !dark);
        widget.prefs.setBool('dark', dark);
      }),
    );
  }
}

class Reader extends StatefulWidget {
  const Reader(this.q, this.athman, this.prefs, this.toggle, {super.key});
  final List<Aya> q;
  final List<int>? athman;
  final SharedPreferences prefs;
  final VoidCallback toggle;
  @override
  State<Reader> createState() => _ReaderState();
}

class _ReaderState extends State<Reader> {
  late final q = widget.q;
  late final p = widget.prefs;
  late final List<int> starts = widget.athman ??
      [for (var i = 0; i < q.length; i++) if (i == 0 || q[i].sura != q[i - 1].sura) i];
  bool get hasAthman => widget.athman != null;
  late int page = pageOf(p.getInt('aya') ?? 0);
  late double size = p.getDouble('size') ?? 30;
  late final scroll = ScrollController(initialScrollOffset: p.getDouble('off') ?? 0);
  final keys = <int, GlobalKey>{};
  final speech = SpeechToText();
  Timer? timer;
  double speed = 0.6;

  int pageOf(int i) => starts.lastIndexWhere((s) => s <= i);
  int get end => page + 1 < starts.length ? starts[page + 1] : q.length;
  String title(int n) => hasAthman
      ? 'الحزب ${n ~/ 8 + 1}، الثمن ${n % 8 + 1}'
      : 'سورة ${q[starts[n]].name}';

  void save() {
    p.setInt('aya', starts[page]);
    if (scroll.hasClients) p.setDouble('off', scroll.offset);
  }

  void stop() { timer?.cancel(); timer = null; }

  void go(int i) {
    stop();
    setState(() => page = pageOf(i));
    p.setInt('aya', starts[page]);
    p.setDouble('off', 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scroll.jumpTo(0);
      final c = keys[i]?.currentContext;
      if (i != starts[page] && c != null) Scrollable.ensureVisible(c);
    });
  }

  void auto() => setState(() {
        if (timer != null) return stop();
        var pos = scroll.offset;
        timer = Timer.periodic(const Duration(milliseconds: 50), (_) {
          if ((pos - scroll.offset).abs() > 2) pos = scroll.offset;
          pos += speed;
          scroll.jumpTo(pos.clamp(0, scroll.position.maxScrollExtent));
          if (pos >= scroll.position.maxScrollExtent) setState(stop);
        });
      });

  void say(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  void search(String input) {
    final s = digits(input);
    final h = after(s, 'حزب'), t = after(s, 'ثمن') ?? after(s, 'الثمن'),
        a = after(s, 'ايه');
    if (h != null) {
      if (!hasAthman) return say('أضف جدول الأثمان لتفعيل البحث بالحزب');
      final th = t ?? int.tryParse(RegExp(r'(\d+) من').firstMatch(s)?[1] ?? '') ?? 1;
      if (h < 1 || h > 60 || th < 1 || th > 8) return say('الحزب من 1 إلى 60 والثمن من 1 إلى 8');
      final first = starts[(h - 1) * 8 + (a == null ? th - 1 : 0)];
      final limit = h == 60 ? q.length : starts[h * 8];
      if (a == null) return go(first);
      if (a < 1 || first + a > limit) return say('لا توجد هذه الآية في الحزب');
      return go(first + a - 1);
    }
    var best = -1, len = 0;
    for (var i = 0; i < q.length; i++) {
      final n = plain(q[i].name).trim();
      if (n.length > len && s.contains(n)) { best = q[i].sura; len = n.length; }
    }
    var i = best > 0 ? q.indexWhere((x) => x.sura == best && x.no == (a ?? 1)) : -1;
    if (i < 0 && s.trim().length > 2) i = q.indexWhere((x) => plain(x.text).contains(s.trim()));
    i < 0 ? say('لم أجد: $input') : go(i);
  }

  Future<void> ask() async {
    final c = TextEditingController();
    final r = await showDialog<String>(context: context, builder: (d) => AlertDialog(
      title: const Text('ابحث'),
      content: TextField(controller: c, autofocus: true,
        onSubmitted: (v) => Navigator.pop(d, v),
        decoration: InputDecoration(hintText: 'ثمن 1 من الحزب 28',
          suffixIcon: IconButton(icon: const Icon(Icons.mic), onPressed: () async {
            if (!await speech.initialize()) return say('الصوت غير متاح على هذا الجهاز');
            speech.listen(
              onResult: (x) => c.text = x.recognizedWords,
              listenOptions: SpeechListenOptions(partialResults: true),
              localeId: 'ar_SA');
          }))),
      actions: [FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('ابحث'))],
    ));
    speech.stop();
    if (r != null && r.trim().isNotEmpty) search(r);
  }

  List<String> get marks => p.getStringList('marks') ?? [];

  void mark(int i) {
    final m = marks;
    m.contains('$i') ? m.remove('$i') : m.add('$i');
    setState(() { p.setStringList('marks', m); });
  }

  void sheet(List<(String, int)> items) => showModalBottomSheet(
      context: context,
      builder: (c) => items.isEmpty
          ? const Center(child: Text('اضغط مطولا على آية لحفظ علامة'))
          : ListView(children: [
              for (final e in items)
                ListTile(title: Text(e.$1), onTap: () { Navigator.pop(c); go(e.$2); })
            ]));

  void index() => sheet([
        for (var i = 0; i < q.length; i++)
          if (i == 0 || q[i].sura != q[i - 1].sura) ('سورة ${q[i].name}', i),
        if (hasAthman)
          for (var n = 0; n < 480; n++) (title(n), starts[n]),
      ]);

  // تلوين علامات الوقف والسجدة
  List<TextSpan> spans(String t) {
    final out = <TextSpan>[];
    t.splitMapJoin(RegExp('[\u06D6-\u06DC\u06E9]'),
        onMatch: (m) { out.add(TextSpan(text: m[0], style: const TextStyle(color: Color(0xFFE09F3E)))); return ''; },
        onNonMatch: (s) { out.add(TextSpan(text: s)); return ''; });
    return out;
  }

  Widget aya(int i) {
    final a = q[i];
    final sajda = a.text.contains('\u06E9');
    return GestureDetector(
      key: keys[i] = GlobalKey(),
      onLongPress: () => mark(i),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (a.no == 1) Padding(padding: const EdgeInsets.all(12),
            child: Text('سورة ${a.name}', textAlign: TextAlign.center,
                style: const TextStyle(color: gold, fontSize: 22))),
        Container(
          color: sajda ? gold.withOpacity(.16) : null,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text.rich(TextSpan(children: spans(a.text)),
              textAlign: TextAlign.justify,
              style: TextStyle(fontFamily: 'Warsh', fontSize: size, height: 1.9)),
        ),
        if (sajda) const Text('سجدة تلاوة', style: TextStyle(color: gold)),
        if (marks.contains('$i')) const Icon(Icons.bookmark, color: gold, size: 18),
      ]),
    );
  }

  void zoom(double d) {
    setState(() => size = (size + d).clamp(22, 56));
    p.setDouble('size', size);
  }

  Widget btn(IconData i, String tip, VoidCallback? f) =>
      IconButton(icon: Icon(i), tooltip: tip, onPressed: f);

  @override
  void dispose() { stop(); scroll.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title(page), style: const TextStyle(fontSize: 17)), actions: [
          btn(Icons.search, 'بحث', ask),
          btn(Icons.list, 'الفهرس', index),
          btn(Icons.bookmarks_outlined, 'العلامات', () => sheet([
                for (final m in marks.map(int.parse)) ('${q[m].name}، الآية ${q[m].no}', m)
              ])),
          btn(Icons.contrast, 'ليلي ونهاري', widget.toggle),
        ]),
        body: NotificationListener<ScrollEndNotification>(
          onNotification: (_) { if (timer == null) save(); return false; },
          child: SingleChildScrollView(
            controller: scroll,
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [for (var i = starts[page]; i < end; i++) aya(i)]),
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            btn(Icons.arrow_back, 'السابق', page > 0 ? () => go(starts[page - 1]) : null),
            btn(Icons.text_decrease, 'تصغير', () => zoom(-2)),
            GestureDetector(
              onLongPress: () { speed = speed > 1.5 ? 0.3 : speed + 0.3; say('سرعة التمرير ${(speed / 0.3).round()}'); },
              child: IconButton.filled(icon: Icon(timer == null ? Icons.play_arrow : Icons.pause), onPressed: auto)),
            btn(Icons.text_increase, 'تكبير', () => zoom(2)),
            btn(Icons.arrow_forward, 'التالي', page + 1 < starts.length ? () => go(starts[page + 1]) : null),
          ]),
        ),
      );
}
