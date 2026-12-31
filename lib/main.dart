import 'dart:async';
import 'dart:convert';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'search.dart';

class Aya {
  Aya(List j) : sura = j[0], no = j[1], name = j[2], text = j[3], pg = j.length > 4 ? j[4] : j[0];
  final int sura, no, pg;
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
  late final Map<int, int> tm = loadTm();
  bool get hasAthman => tm.isNotEmpty;

  Map<int, int> loadTm() {
    final m = <int, int>{
      if (widget.athman != null)
        for (var n = 0; n < 480; n++) n: widget.athman![n]
    };
    for (final e in p.getStringList('tm') ?? <String>[]) {
      final x = e.split(':');
      m[int.parse(x[0])] = int.parse(x[1]);
    }
    return m;
  }

  void saveTm() => p.setStringList('tm', [for (final e in tm.entries) '${e.key}:${e.value}']);

  void changed(int i) {
    saveTm();
    setState(() { starts = makeStarts(); page = pageOf(i); });
    if (byThumn) go(i);
  }

  Future<void> setThumn(int i) async {
    var last = -1;
    for (final e in tm.entries) {
      if (e.value < i && e.key > last) last = e.key;
    }
    final next = (last + 1).clamp(0, 479);
    var h = next ~/ 8 + 1, t = next % 8 + 1;
    final ok = await showDialog<bool>(context: context, builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        title: const Text('بداية ثمن'),
        content: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          const Text('الحزب'),
          DropdownButton<int>(value: h, onChanged: (v) => set(() => h = v!),
              items: [for (var n = 1; n <= 60; n++) DropdownMenuItem(value: n, child: Text('$n'))]),
          const Text('الثمن'),
          DropdownButton<int>(value: t, onChanged: (v) => set(() => t = v!),
              items: [for (var n = 1; n <= 8; n++) DropdownMenuItem(value: n, child: Text('$n'))]),
        ]),
        actions: [FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('حفظ'))],
      )));
    if (ok != true) return;
    final slot = (h - 1) * 8 + t - 1;
    final bad = tm.entries.any((e) => e.value != i &&
        ((e.key < slot && e.value > i) || (e.key > slot && e.value < i)));
    if (bad) return say('الرقم لا يوافق ترتيب العلامات الأخرى');
    tm.removeWhere((k, v) => v == i);
    tm[slot] = i;
    changed(i);
  }

  Future<void> paste(int i) async {
    final text = (await Clipboard.getData('text/plain'))?.text ?? '';
    var n = 0;
    for (final l in text.split('\n')) {
      final x = l.trim().split(',').map(int.tryParse).toList();
      if (x.length != 3 || x.contains(null) || x[0]! < 0 || x[0]! > 479) continue;
      final a = q.indexWhere((e) => e.sura == x[1] && e.no == x[2]);
      if (a >= 0) { tm[x[0]!] = a; n++; }
    }
    say('تم استيراد $n ثمنا');
    if (n > 0) changed(i);
  }

  void menu(int i) => showModalBottomSheet(context: context, builder: (c) {
    Widget item(String label, VoidCallback f) =>
        ListTile(title: Text(label), onTap: () { Navigator.pop(c); f(); });
    return SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
      item('علامة مرجعية (إضافة أو حذف)', () => mark(i)),
      item('بداية ثمن', () => setThumn(i)),
      if (tm.containsValue(i))
        item('حذف بداية الثمن', () { tm.removeWhere((k, v) => v == i); changed(i); }),
      item('نسخ جدول الأثمان (${tm.length})', () {
        final keys = tm.keys.toList()..sort();
        Clipboard.setData(ClipboardData(text: [
          for (final k in keys) '$k,${q[tm[k]!].sura},${q[tm[k]!].no}'
        ].join('\n')));
        say('تم النسخ، احفظه في رسالة');
      }),
      item('لصق جدول محفوظ', () => paste(i)),
    ]));
  });
  late bool byThumn = hasAthman && (p.getBool('thumn') ?? true);
  late List<int> starts = makeStarts();
  List<int> makeStarts() => byThumn
      ? ({0, ...tm.values}.toList()..sort())
      : [for (var i = 0; i < q.length; i++) if (i == 0 || q[i].pg != q[i - 1].pg) i];

  void setMode(bool thumn) {
    if (thumn && !hasAthman) return say('اضغط مطولا على آية واختر: بداية ثمن');
    final i = starts[page];
    stop();
    byThumn = thumn;
    starts = makeStarts();
    p.setBool('thumn', thumn);
    go(i);
  }

  String thumnName(int n) => 'الحزب ${n ~/ 8 + 1}، الثمن ${n % 8 + 1}';
  late int page = pageOf(p.getInt('aya') ?? 0);
  late double size = p.getDouble('size') ?? 30;
  late final scroll = ScrollController(initialScrollOffset: p.getDouble('off') ?? 0);
  final where = <int, (GlobalKey, int, int)>{};
  final taps = <LongPressGestureRecognizer>[];
  final speech = SpeechToText();
  Timer? timer;
  late int level = p.getInt('level') ?? 3;

  void faster(int d) {
    setState(() => level = (level + d).clamp(1, 10));
    p.setInt('level', level);
  }

  int pageOf(int i) => starts.lastIndexWhere((s) => s <= i);
  int get end => page + 1 < starts.length ? starts[page + 1] : q.length;
  String slotName(int i) {
    for (final e in tm.entries) {
      if (e.value == i) return thumnName(e.key);
    }
    return 'قبل أول ثمن معلّم';
  }

  String title(int n) => byThumn
      ? slotName(starts[n])
      : 'صفحة ${q[starts[n]].pg}، سورة ${q[starts[n]].name}';

  void save() {
    p.setInt('aya', starts[page]);
    if (scroll.hasClients) p.setDouble('off', scroll.offset);
  }

  void stop() {
    if (timer == null) return;
    timer!.cancel();
    timer = null;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  void go(int i) {
    stop();
    setState(() => page = pageOf(i));
    p.setInt('aya', starts[page]);
    p.setDouble('off', 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scroll.jumpTo(0);
      if (i != starts[page]) reveal(i);
    });
  }

  void auto() => setState(() {
        if (timer != null) { stop(); save(); return; }
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        var pos = scroll.offset;
        timer = Timer.periodic(const Duration(milliseconds: 50), (_) {
          if ((pos - scroll.offset).abs() > 2) pos = scroll.offset;
          pos += level * 0.2;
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
      if (!hasAthman) return say('لم تعلّم أي ثمن بعد');
      final th = t ?? int.tryParse(RegExp(r'(\d+) من').firstMatch(s)?[1] ?? '') ?? 1;
      if (h < 1 || h > 60 || th < 1 || th > 8) return say('الحزب من 1 إلى 60 والثمن من 1 إلى 8');
      final first = tm[(h - 1) * 8 + (a == null ? th - 1 : 0)];
      if (first == null) return say('هذا الثمن غير معلّم بعد');
      final limit = tm[h * 8] ?? q.length;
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
        for (final n in tm.keys.toList()..sort()) (thumnName(n), tm[n]!),
        for (var i = 0; i < q.length; i++)
          if (i == 0 || q[i].sura != q[i - 1].sura) ('سورة ${q[i].name}', i),
      ]);

  // تلوين علامات الوقف والسجدة
  List<TextSpan> spans(String t) {
    final out = <TextSpan>[];
    t.splitMapJoin(RegExp('[\u06D6-\u06DC\u06E9]'),
        onMatch: (m) { out.add(TextSpan(text: m[0], style: const TextStyle(color: Color(0xFFE09F3E)))); return ''; },
        onNonMatch: (s) { out.add(TextSpan(text: s)); return ''; });
    return out;
  }

  List<Widget> blocks() {
    for (final r in taps) { r.dispose(); }
    taps.clear();
    where.clear();
    final out = <Widget>[];
    final saved = marks;
    var i = starts[page];
    while (i < end) {
      final a = q[i];
      final key = GlobalKey();
      final parts = <TextSpan>[];
      var pos = 0;
      if (a.no == 1) {
        out.add(Padding(padding: const EdgeInsets.all(12),
            child: Text('سورة ${a.name}', textAlign: TextAlign.center,
                style: const TextStyle(color: gold, fontSize: 22))));
      }
      for (; i < end && q[i].sura == a.sura; i++) {
        final n = i;
        final t = '${q[n].text.replaceAll('\n', ' ').trim()} ';
        final tap = LongPressGestureRecognizer()..onLongPress = () => menu(n);
        taps.add(tap);
        where[n] = (key, pos, pos + t.length);
        pos += t.length;
        final color = saved.contains('$n') ? gold.withOpacity(.35)
            : t.contains('\u06E9') ? gold.withOpacity(.16) : null;
        for (final x in spans(t)) {
          parts.add(TextSpan(text: x.text, recognizer: tap,
              style: TextStyle(color: x.style?.color, backgroundColor: color)));
        }
      }
      out.add(Text.rich(TextSpan(children: parts), key: key,
          textAlign: TextAlign.justify,
          style: TextStyle(fontFamily: 'Warsh', fontSize: size, height: 1.9)));
    }
    return out;
  }

  void reveal(int i) {
    final w = where[i];
    if (w == null) return;
    RenderParagraph? para;
    void find(Element e) {
      final r = e.renderObject;
      if (r is RenderParagraph) { para ??= r; } else { e.visitChildren(find); }
    }
    w.$1.currentContext?.visitChildElements(find);
    final self = w.$1.currentContext?.findRenderObject();
    if (self is RenderParagraph) para = self;
    if (para == null) return;
    final box = para!.getBoxesForSelection(
        TextSelection(baseOffset: w.$2, extentOffset: w.$3));
    if (box.isEmpty) return;
    final y = RenderAbstractViewport.of(para!)
        .getOffsetToReveal(para!, 0, rect: box.first.toRect()).offset;
    scroll.jumpTo(y.clamp(0, scroll.position.maxScrollExtent));
  }

  void zoom(double d) {
    setState(() => size = (size + d).clamp(22, 56));
    p.setDouble('size', size);
  }

  Widget btn(IconData i, String tip, VoidCallback? f) =>
      IconButton(icon: Icon(i), tooltip: tip, onPressed: f);

  @override
  void dispose() { for (final r in taps) { r.dispose(); } stop(); scroll.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: timer != null ? null : AppBar(title: Text(title(page), style: const TextStyle(fontSize: 17)), actions: [
          btn(Icons.search, 'بحث', ask),
          btn(Icons.list, 'الفهرس', index),
          btn(Icons.bookmarks_outlined, 'العلامات', () => sheet([
                for (final m in marks.map(int.parse)) ('${q[m].name}، الآية ${q[m].no}', m)
              ])),
          btn(Icons.contrast, 'ليلي ونهاري', widget.toggle),
        ], bottom: PreferredSize(
          preferredSize: const Size.fromHeight(52),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('الثمن')),
                ButtonSegment(value: false, label: Text('صفحة المصحف')),
              ],
              selected: {byThumn},
              onSelectionChanged: (v) => setMode(v.first),
            ),
          ),
        )),
        body: SafeArea(
          bottom: false,
          child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: () { if (timer == null) auto(); },
          onTap: timer == null ? null : auto,
          child: NotificationListener<ScrollEndNotification>(
          onNotification: (_) { if (timer == null) save(); return false; },
          child: SingleChildScrollView(
            controller: scroll,
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
                children: blocks()),
          ),
        ))),
        bottomNavigationBar: SafeArea(
          child: timer != null
              ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  btn(Icons.remove, 'أبطأ', () => faster(-1)),
                  Text('السرعة $level'),
                  btn(Icons.add, 'أسرع', () => faster(1)),
                  btn(Icons.pause, 'إيقاف', auto),
                ])
              : Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            btn(Icons.arrow_back, 'السابق', page > 0 ? () => go(starts[page - 1]) : null),
            btn(Icons.text_decrease, 'تصغير', () => zoom(-2)),
            IconButton.filled(icon: Icon(timer == null ? Icons.play_arrow : Icons.pause), onPressed: auto),
            btn(Icons.text_increase, 'تكبير', () => zoom(2)),
            btn(Icons.arrow_forward, 'التالي', page + 1 < starts.length ? () => go(starts[page + 1]) : null),
          ]),
        ),
      );
}
