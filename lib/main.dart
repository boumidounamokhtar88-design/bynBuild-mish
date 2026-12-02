import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzd;
import 'package:timezone/timezone.dart' as tz;

const gold = Color(0xFFD4AF37);
const navy = Color(0xFF0F1B4D);
const purple = Color(0xFF5B3FA6);
const green = Color(0xFF0B4D3A);

late SharedPreferences prefs;
final notif = FlutterLocalNotificationsPlugin();
final tts = FlutterTts();
final app = AppState();

class Item {
  final String text, virtue, source;
  final int count;
  Item(this.text, this.count, this.virtue, this.source);
}

class Cat {
  final String id, name;
  final List<Item> items;
  Cat(this.id, this.name, this.items);
  int get minutes {
    var s = 0.0;
    for (final i in items) {
      s += i.count * max(3.0, i.text.split(' ').length * 0.6);
    }
    return max(1, (s / 60).ceil());
  }
}

final Map<String, Cat> cats = {};
List<List<String>> verses = [];
List<List<String>> hadiths = [];

const catOrder = ['morning', 'evening', 'sleep', 'wake', 'after_prayer', 'travel', 'karb', 'hamm', 'eat', 'enter_home', 'leave_home', 'enter_mosque', 'leave_mosque', 'khatm', 'ruqya', 'misc'];
const tracked = ['morning', 'evening', 'sleep', 'wake', 'after_prayer', 'enter_home', 'eat'];

String ev(String s) => s
    .replaceAll('اللهم بك أصبحنا وبك أمسينا، وبك نحيا وبك نموت، وإليك النشور', 'اللهم بك أمسينا وبك أصبحنا، وبك نحيا وبك نموت، وإليك المصير')
    .replaceAll('أصبحنا وأصبح الملك', 'أمسينا وأمسى الملك')
    .replaceAll('خير ما في هذا اليوم وخير ما بعده', 'خير ما في هذه الليلة وخير ما بعدها')
    .replaceAll('شر ما في هذا اليوم وشر ما بعده', 'شر ما في هذه الليلة وشر ما بعدها')
    .replaceAll('اللهم إني أصبحت', 'اللهم إني أمسيت')
    .replaceAll('ما أصبح بي', 'ما أمسى بي')
    .replaceAll('حين يصبح حفظ حتى يمسي', 'حين يمسي حفظ حتى يصبح');

Future<void> loadData() async {
  final j = jsonDecode(await rootBundle.loadString('assets/data/adhkar.json')) as Map<String, dynamic>;
  final defs = (j['defs'] as Map<String, dynamic>).map((k, v) => MapEntry(k, v as String));
  String sub(String s) {
    var r = s;
    defs.forEach((k, v) => r = r.replaceAll(k, v));
    return r;
  }

  for (final c in (j['cats'] as List)) {
    final items = (c['items'] as List).map((e) => Item(sub(e[0] as String), e[1] as int, e[2] as String, e[3] as String)).toList();
    cats[c['id'] as String] = Cat(c['id'] as String, c['name'] as String, items);
  }
  final m = cats['morning']!;
  cats['evening'] = Cat('evening', 'أذكار المساء', m.items.where((i) => !i.text.contains('علما نافعا')).map((i) => Item(ev(i.text), i.count, ev(i.virtue), i.source)).toList());
  verses = (j['verses'] as List).map((e) => [e[0] as String, e[1] as String]).toList();
  hadiths = (j['hadiths'] as List).map((e) => [e[0] as String, e[1] as String]).toList();
}

String tr(String a, String e) => app.en ? e : a;
String dk(DateTime d) => '${d.year}-${d.month}-${d.day}';

class AppState extends ChangeNotifier {
  bool get dark => prefs.getBool('dark') ?? false;
  double get font => prefs.getDouble('font') ?? 22;
  bool get en => prefs.getString('lang') == 'en';
  bool get notifOn => prefs.getBool('notif') ?? true;
  bool get sound => prefs.getBool('sound') ?? true;
  bool get vib => prefs.getBool('vib') ?? true;
  String get name => prefs.getString('name') ?? '';
  String get photo => prefs.getString('photo') ?? '';
  int get points => prefs.getInt('points') ?? 0;
  int time(String k, int def) => prefs.getInt('t_$k') ?? def;
  List<String> get favs => prefs.getStringList('favs') ?? [];

  Future<void> set(String k, Object v) async {
    if (v is bool) {
      await prefs.setBool(k, v);
    } else if (v is int) {
      await prefs.setInt(k, v);
    } else if (v is double) {
      await prefs.setDouble(k, v);
    } else if (v is String) {
      await prefs.setString(k, v);
    }
    notifyListeners();
  }

  void toggleFav(String id) {
    final l = favs.toList();
    if (l.contains(id)) {
      l.remove(id);
    } else {
      l.add(id);
    }
    prefs.setStringList('favs', l);
  }

  Set<String> doneOn(DateTime d) => (prefs.getStringList('done:${dk(d)}') ?? []).toSet();

  bool markDone(String id) {
    final now = DateTime.now();
    final d = doneOn(now);
    if (d.contains(id)) return false;
    d.add(id);
    prefs.setStringList('done:${dk(now)}', d.toList());
    prefs.setInt('points', points + 10);
    notifyListeners();
    return true;
  }

  int get progress => doneOn(DateTime.now()).where(tracked.contains).length;

  int get streak {
    final n = DateTime.now();
    var d = DateTime(n.year, n.month, n.day);
    if (doneOn(d).isEmpty) d = DateTime(d.year, d.month, d.day - 1);
    var c = 0;
    while (doneOn(d).isNotEmpty && c < 5000) {
      c++;
      d = DateTime(d.year, d.month, d.day - 1);
    }
    return c;
  }

  int get totalDays => prefs.getKeys().where((k) => k.startsWith('done:') && (prefs.getStringList(k) ?? []).isNotEmpty).length;
}

// ---------- Hijri (tabular) ----------
List<int> hijri(DateTime g) {
  final a = (14 - g.month) ~/ 12;
  final yy = g.year + 4800 - a;
  final mm = g.month + 12 * a - 3;
  final jd = g.day + (153 * mm + 2) ~/ 5 + 365 * yy + yy ~/ 4 - yy ~/ 100 + yy ~/ 400 - 32045;
  var l = jd - 1948440 + 10632;
  final n = (l - 1) ~/ 10631;
  l = l - 10631 * n + 354;
  final j = ((10985 - l) ~/ 5316) * ((50 * l) ~/ 17719) + (l ~/ 5670) * ((43 * l) ~/ 15238);
  l = l - ((30 - j) ~/ 15) * ((17719 * j) ~/ 50) - (j ~/ 16) * ((15238 * j) ~/ 43) + 29;
  final hm = (24 * l) ~/ 709;
  final hd = l - (709 * hm) ~/ 24;
  final hy = 30 * n + j - 30;
  return [hy, hm, hd];
}

const _wdA = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
const _wdE = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _gmA = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
const _gmE = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const _hmA = ['محرم', 'صفر', 'ربيع الأول', 'ربيع الآخر', 'جمادى الأولى', 'جمادى الآخرة', 'رجب', 'شعبان', 'رمضان', 'شوال', 'ذو القعدة', 'ذو الحجة'];
const _hmE = ['Muharram', 'Safar', 'Rabi I', 'Rabi II', 'Jumada I', 'Jumada II', 'Rajab', 'Shaban', 'Ramadan', 'Shawwal', 'Dhul Qadah', 'Dhul Hijjah'];

String dateText(DateTime n) {
  final h = hijri(n);
  final wd = (app.en ? _wdE : _wdA)[n.weekday - 1];
  final gm = (app.en ? _gmE : _gmA)[n.month - 1];
  final hm = (app.en ? _hmE : _hmA)[(h[1] - 1).clamp(0, 11)];
  return '$wd ${n.day} $gm ${n.year}${app.en ? "," : "،"} ${h[2]} $hm ${h[0]}';
}

// ---------- Notifications ----------
Future<void> scheduleAll() async {
  try {
    await notif.cancelAll();
    if (!app.notifOn) return;
    await _sched(1, 'morning', 360, 'أذكار الصباح', 'Morning adhkar');
    await _sched(2, 'evening', 990, 'أذكار المساء', 'Evening adhkar');
    await _sched(3, 'sleep', 1320, 'أذكار النوم', 'Bedtime adhkar');
  } catch (_) {}
}

Future<void> _sched(int id, String key, int def, String ar, String en) async {
  final m = app.time(key, def);
  final now = DateTime.now();
  var t = DateTime(now.year, now.month, now.day, m ~/ 60, m % 60);
  if (t.isBefore(now)) t = t.add(const Duration(days: 1));
  final z = tz.TZDateTime.from(t, tz.UTC);
  final details = NotificationDetails(
      android: AndroidNotificationDetails(app.sound ? 'mishkat_s' : 'mishkat_q', 'تذكير الأذكار',
          channelDescription: 'تذكيرات أذكار الصباح والمساء والنوم', importance: Importance.high, priority: Priority.high, playSound: app.sound));
  await notif.zonedSchedule(id, 'مشكاة', app.en ? "It's time for your light, $en are waiting" : 'حان وقت نورك، $ar تنتظرك', z, details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: DateTimeComponents.time);
}

Future<void> askPerm() async {
  try {
    final a = notif.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await a?.requestNotificationsPermission();
    await scheduleAll();
  } catch (_) {}
}

// ---------- Helpers ----------
Widget cardBox(BuildContext c, Widget child, {EdgeInsets? pad, Color? color}) => Container(
      padding: pad ?? const EdgeInsets.all(16),
      decoration: BoxDecoration(color: color ?? Theme.of(c).cardColor, borderRadius: BorderRadius.circular(22), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 12, offset: const Offset(0, 4))]),
      child: child,
    );

void toast(BuildContext c, String m) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

Future<void> openCat(BuildContext c, String id, {int start = 0}) => Navigator.push(c, MaterialPageRoute(builder: (_) => ReaderPage(id, start: start)));

Future<void> speak(BuildContext c, String t, {double pitch = 1.0, double rate = 0.4}) async {
  try {
    final ok = await tts.isLanguageAvailable('ar');
    if (ok == false || ok == 0) {
      if (c.mounted) toast(c, tr('ثبّت صوتًا عربيًا من إعدادات الهاتف (تحويل النص إلى كلام)', 'Install an Arabic voice in phone text-to-speech settings'));
      return;
    }
    await tts.stop();
    await tts.setLanguage('ar');
    await tts.setPitch(pitch);
    await tts.setSpeechRate(rate);
    await tts.speak(t);
  } catch (_) {
    if (c.mounted) toast(c, tr('تعذّر تشغيل الصوت', 'Could not play audio'));
  }
}

class Watch extends StatelessWidget {
  final Widget Function(BuildContext) builder;
  const Watch(this.builder, {super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: app, builder: (c, _) => builder(c));
}

// ---------- Main ----------
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  prefs = await SharedPreferences.getInstance();
  await loadData();
  try {
    tzd.initializeTimeZones();
    await notif.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    await tts.awaitSpeakCompletion(true);
  } catch (_) {}
  runApp(const MishkatApp());
}

class MishkatApp extends StatelessWidget {
  const MishkatApp({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: app,
      builder: (c, _) => MaterialApp(
            debugShowCheckedModeBanner: false,
            title: 'مشكاة',
            locale: Locale(app.en ? 'en' : 'ar'),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
            theme: ThemeData(
                useMaterial3: true,
                brightness: app.dark ? Brightness.dark : Brightness.light,
                colorSchemeSeed: purple,
                scaffoldBackgroundColor: app.dark ? const Color(0xFF0B0F24) : const Color(0xFFF4F2FA),
                cardColor: app.dark ? const Color(0xFF171C3F) : Colors.white),
            home: const Splash(),
          ));
}

// ---------- Splash ----------
class Splash extends StatefulWidget {
  const Splash({super.key});
  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> {
  Timer? t;
  @override
  void initState() {
    super.initState();
    t = Timer(const Duration(milliseconds: 3800), go);
  }

  void go() {
    t?.cancel();
    if (!mounted) return;
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const Shell()));
  }

  @override
  void dispose() {
    t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: go,
        child: Stack(fit: StackFit.expand, children: [
          CustomPaint(painter: NightPainter()),
          SafeArea(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 2200),
              builder: (c, v, child) => Opacity(opacity: v, child: child),
              child: Column(children: [
                const SizedBox(height: 28),
                const Text('مشكاة', style: TextStyle(fontFamily: 'AmiriQuran', fontSize: 54, color: Colors.white, fontWeight: FontWeight.bold)),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 24, vertical: 4),
                  child: Text('مَثَلُ نُورِهِ كَمِشْكَاةٍ فِيهَا مِصْبَاحٌ', textAlign: TextAlign.center, style: TextStyle(fontFamily: 'AmiriQuran', fontSize: 24, color: Colors.white, height: 1.8)),
                ),
                const Spacer(),
                const Padding(
                  padding: EdgeInsets.fromLTRB(24, 0, 24, 32),
                  child: Text('وَاصْبِرْ لِحُكْمِ رَبِّكَ فَإِنَّكَ بِأَعْيُنِنَا وَسَبِّحْ بِحَمْدِ رَبِّكَ حِينَ تَقُومُ', textAlign: TextAlign.center, style: TextStyle(fontFamily: 'AmiriQuran', fontSize: 22, color: Colors.white, height: 1.9)),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class NightPainter extends CustomPainter {
  void palm(Canvas c, double x, double y, double h, Color col) {
    final trunk = Paint()..color = col..style = PaintingStyle.stroke..strokeWidth = h * 0.05..strokeCap = StrokeCap.round;
    final top = Offset(x + h * 0.08, y - h);
    c.drawPath(Path()..moveTo(x, y)..quadraticBezierTo(x - h * 0.05, y - h * 0.5, top.dx, top.dy), trunk);
    final f = Paint()..color = col..style = PaintingStyle.stroke..strokeWidth = h * 0.035..strokeCap = StrokeCap.round;
    for (var i = 0; i <= 6; i++) {
      final a = pi * i / 6;
      final end = Offset(top.dx + cos(a) * h * 0.5, top.dy + h * 0.12 + (1 - sin(a)) * h * 0.1);
      final ctrl = Offset(top.dx + cos(a) * h * 0.25, top.dy - h * 0.12 - sin(a) * h * 0.1);
      c.drawPath(Path()..moveTo(top.dx, top.dy)..quadraticBezierTo(ctrl.dx, ctrl.dy, end.dx, end.dy), f);
    }
  }

  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    c.drawRect(Offset.zero & s, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF050B24), Color(0xFF1B1647), Color(0xFF3A2A6B)]).createShader(Offset.zero & s));
    final r = Random(7);
    final sp = Paint();
    for (var i = 0; i < 80; i++) {
      sp.color = Colors.white.withOpacity(0.3 + r.nextDouble() * 0.7);
      c.drawCircle(Offset(r.nextDouble() * w, r.nextDouble() * h * 0.6), 0.5 + r.nextDouble() * 1.3, sp);
    }
    final mc = Offset(w * 0.8, h * 0.26);
    final moon = Path.combine(PathOperation.difference, Path()..addOval(Rect.fromCircle(center: mc, radius: w * 0.07)), Path()..addOval(Rect.fromCircle(center: mc.translate(w * 0.035, -w * 0.012), radius: w * 0.06)));
    c.drawPath(moon, Paint()..color = const Color(0xFFFFF3C4));
    c.drawPath(
        Path()
          ..moveTo(0, h * 0.72)
          ..quadraticBezierTo(w * 0.3, h * 0.64, w * 0.6, h * 0.72)
          ..quadraticBezierTo(w * 0.85, h * 0.78, w, h * 0.7)
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..close(),
        Paint()..color = const Color(0xFF1A1740));
    const dark = Color(0xFF0A0A22);
    final dp = Paint()..color = dark;
    final by = h * 0.705;
    final x0 = w * 0.06;
    c.drawRect(Rect.fromLTWH(x0, by - h * 0.05, w * 0.2, h * 0.05), dp);
    c.drawArc(Rect.fromLTWH(x0 + w * 0.03, by - h * 0.05 - w * 0.07, w * 0.14, w * 0.14), pi, pi, true, dp);
    c.drawRect(Rect.fromLTWH(x0 + w * 0.21, by - h * 0.13, w * 0.025, h * 0.13), dp);
    c.drawPath(Path()..moveTo(x0 + w * 0.2, by - h * 0.13)..lineTo(x0 + w * 0.2225, by - h * 0.16)..lineTo(x0 + w * 0.245, by - h * 0.13)..close(), dp);
    final wp = Paint()..color = const Color(0xFFFFD66B);
    for (var i = 0; i < 3; i++) {
      c.drawRect(Rect.fromLTWH(x0 + w * (0.03 + i * 0.06), by - h * 0.035, w * 0.02, h * 0.02), wp);
    }
    palm(c, w * 0.36, by + 4, h * 0.14, dark);
    palm(c, w * 0.41, by + 6, h * 0.11, dark);
    palm(c, w * 0.93, by - 4, h * 0.15, dark);
    c.drawPath(
        Path()
          ..moveTo(0, h * 0.84)
          ..quadraticBezierTo(w * 0.4, h * 0.76, w * 0.7, h * 0.85)
          ..quadraticBezierTo(w * 0.9, h * 0.9, w, h * 0.82)
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..close(),
        Paint()..color = const Color(0xFF0E0C2B));
    // mishkat
    final cx = w * 0.62, bot = h * 0.83, nw = w * 0.17, nh = h * 0.14;
    final gc = Offset(cx, bot - nh * 0.55);
    c.drawCircle(gc, w * 0.55, Paint()..shader = RadialGradient(colors: [Colors.white.withOpacity(0.55), Colors.white.withOpacity(0.0)]).createShader(Rect.fromCircle(center: gc, radius: w * 0.55)));
    Path niche(double inset) {
      final l = cx - nw / 2 + inset, rr = cx + nw / 2 - inset, top = bot - nh + inset;
      final d = rr - l;
      return Path()
        ..moveTo(l, bot)
        ..lineTo(l, top + d / 2)
        ..arcTo(Rect.fromLTWH(l, top, d, d), pi, pi, false)
        ..lineTo(rr, bot)
        ..close();
    }

    c.drawPath(niche(0), Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFE08A), Color(0xFFB8860B)]).createShader(Rect.fromLTWH(cx - nw / 2, bot - nh, nw, nh)));
    c.drawPath(niche(w * 0.012), Paint()..color = const Color(0xFFFFFFF2));
    c.drawCircle(gc, w * 0.05, Paint()..color = Colors.white..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14));
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

// ---------- Shell ----------
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int i = 0;
  @override
  void initState() {
    super.initState();
    askPerm();
  }

  Widget navItem(int n, IconData ic, String label) => Expanded(
        child: InkWell(
          onTap: () => setState(() => i = n),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(ic, color: i == n ? purple : Colors.grey),
            Text(label, style: TextStyle(fontSize: 11, color: i == n ? purple : Colors.grey, fontWeight: i == n ? FontWeight.bold : FontWeight.normal)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Watch((c) {
      final pages = [const HomePage(), const AdhkarTab(), const TasbihPage(), const ProfilePage()];
      return Scaffold(
        body: KeyedSubtree(key: ValueKey(i), child: pages[i]),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(color: Theme.of(c).cardColor, boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.08), blurRadius: 12)]),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 72,
              child: Row(children: [
                navItem(0, Icons.home_rounded, tr('الرئيسية', 'Home')),
                navItem(1, Icons.menu_book_rounded, tr('الأذكار', 'Adhkar')),
                Expanded(
                  child: InkWell(
                    onTap: () => setState(() => i = 2),
                    child: Center(
                      child: Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(shape: BoxShape.circle, gradient: const LinearGradient(colors: [Color(0xFFFFE08A), gold]), boxShadow: [BoxShadow(color: gold.withOpacity(0.5), blurRadius: 14)]),
                        child: const Icon(Icons.blur_circular_rounded, color: navy, size: 34),
                      ),
                    ),
                  ),
                ),
                navItem(3, Icons.person_rounded, tr('ملفي', 'Profile')),
              ]),
            ),
          ),
        ),
      );
    });
  }
}

// ---------- Home ----------
class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomeState();
}

class _HomeState extends State<HomePage> {
  Timer? t;
  DateTime now = DateTime.now();
  @override
  void initState() {
    super.initState();
    t = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() => now = DateTime.now());
    });
  }

  @override
  void dispose() {
    t?.cancel();
    super.dispose();
  }

  Widget tile(String id, IconData ic, List<Color> cols) => InkWell(
        onTap: () async {
          await openCat(context, id);
          if (mounted) setState(() {});
        },
        borderRadius: BorderRadius.circular(24),
        child: Container(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: cols)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(ic, color: Colors.white, size: 46),
            const SizedBox(height: 10),
            Text(cats[id]!.name, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final slot = now.hour >= 4 && now.hour < 12 ? 'morning' : (now.hour >= 12 && now.hour < 21 ? 'evening' : 'sleep');
    final msg = {
      'morning': tr('حان الآن وقت أذكار الصباح', 'Time for morning adhkar'),
      'evening': tr('حان الآن وقت أذكار المساء', 'Time for evening adhkar'),
      'sleep': tr('حان الآن وقت أذكار النوم', 'Time for bedtime adhkar'),
    }[slot]!;
    final hh = now.hour.toString().padLeft(2, '0'), mm = now.minute.toString().padLeft(2, '0');
    final done = app.progress;
    final v = verses[now.difference(DateTime(now.year, 1, 1)).inDays % verses.length];
    final quick = [
      ['دعاء السفر', 'Travel dua', 'travel'],
      ['دعاء دخول المنزل', 'Entering home', 'enter_home'],
      ['دعاء الخروج من المنزل', 'Leaving home', 'leave_home'],
      ['دعاء الأكل', 'Eating', 'eat'],
      ['دعاء دخول المسجد', 'Entering mosque', 'enter_mosque'],
      ['دعاء الهم والحزن', 'Worry & sadness', 'hamm'],
    ];
    return SafeArea(
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('السلام عليكم ورحمة الله وبركاته', 'Peace be upon you'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 2),
            Text(dateText(now), style: TextStyle(fontSize: 13, color: Theme.of(context).hintColor)),
          ])),
          IconButton(onPressed: () => showReminders(context), icon: const Icon(Icons.notifications_rounded)),
          IconButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsPage())), icon: const Icon(Icons.settings_rounded)),
        ]),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(26), gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF0B4D3A), Color(0xFF05291F)])),
          child: Row(children: [
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$hh:$mm', style: const TextStyle(color: Colors.white, fontSize: 46, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(msg, style: const TextStyle(color: Colors.white, fontSize: 16)),
              const SizedBox(height: 14),
              ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: gold, foregroundColor: navy, shape: const StadiumBorder()),
                  onPressed: () async {
                    await openCat(context, slot);
                    if (mounted) setState(() {});
                  },
                  child: Text(tr('ابدأ الآن', 'Start now'), style: const TextStyle(fontWeight: FontWeight.bold))),
            ])),
            Icon(slot == 'morning' ? Icons.wb_sunny_rounded : (slot == 'evening' ? Icons.nightlight_round : Icons.bedtime_rounded), size: 70, color: Colors.white24),
          ]),
        ),
        const SizedBox(height: 14),
        cardBox(
            context,
            Column(children: [
              Row(children: [
                SizedBox(
                    width: 84,
                    height: 84,
                    child: Stack(alignment: Alignment.center, children: [
                      SizedBox(width: 84, height: 84, child: CircularProgressIndicator(value: done / tracked.length, strokeWidth: 9, color: gold, backgroundColor: gold.withOpacity(0.18))),
                      Text('$done/${tracked.length}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    ])),
                const SizedBox(width: 16),
                Expanded(child: Text(tr('أكملت اليوم $done من ${tracked.length} أذكار', 'Completed $done of ${tracked.length} today'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
              ]),
              const SizedBox(height: 14),
              LinearProgressIndicator(value: done / tracked.length, color: gold, backgroundColor: gold.withOpacity(0.18), minHeight: 7, borderRadius: BorderRadius.circular(8)),
            ])),
        const SizedBox(height: 14),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 1.15,
          children: [
            tile('morning', Icons.wb_twilight_rounded, const [Color(0xFFF59E0B), Color(0xFFB45309)]),
            tile('evening', Icons.nightlight_round, const [Color(0xFF5B3FA6), Color(0xFF2B1B6B)]),
            tile('sleep', Icons.king_bed_rounded, const [Color(0xFF1E3A8A), Color(0xFF0F1B4D)]),
            tile('after_prayer', Icons.mosque_rounded, const [Color(0xFF0E7490), Color(0xFF0B4D3A)]),
          ],
        ),
        const SizedBox(height: 20),
        Text(tr('أذكار سريعة', 'Quick adhkar'), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        SizedBox(
          height: 52,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: quick.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (c, k) => InkWell(
              onTap: () => openCat(context, quick[k][2]),
              borderRadius: BorderRadius.circular(16),
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                decoration: BoxDecoration(color: Theme.of(context).cardColor, borderRadius: BorderRadius.circular(16), border: Border.all(color: purple.withOpacity(0.25))),
                child: Text(app.en ? quick[k][1] : quick[k][0], style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(tr('وردك اليومي', 'Daily verse'), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF5B3FA6), Color(0xFF0F1B4D)])),
          child: Column(children: [
            Text(v[0], textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'AmiriQuran', fontSize: 24, color: Colors.white, height: 1.9)),
            const SizedBox(height: 8),
            Text(v[1], style: const TextStyle(color: gold, fontSize: 14)),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: '${v[0]} (${v[1]})'));
                    toast(context, tr('تم النسخ', 'Copied'));
                  },
                  icon: const Icon(Icons.copy_rounded, color: Colors.white70)),
              IconButton(onPressed: () => Share.share('${v[0]} (${v[1]})\n— مشكاة'), icon: const Icon(Icons.share_rounded, color: Colors.white70)),
            ]),
          ]),
        ),
        const SizedBox(height: 12),
      ]),
    );
  }
}

// ---------- Reminders & Settings ----------
void showReminders(BuildContext c) {
  showModalBottomSheet(
      context: c,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
            Widget row(String key, int def, String label) {
              final m = app.time(key, def);
              return ListTile(
                leading: const Icon(Icons.alarm_rounded),
                title: Text(label),
                trailing: Text('${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                onTap: () async {
                  final t = await showTimePicker(context: ctx, initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60));
                  if (t != null) {
                    await app.set('t_$key', t.hour * 60 + t.minute);
                    await scheduleAll();
                    setS(() {});
                  }
                },
              );
            }

            return SafeArea(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                SwitchListTile(
                    title: Text(tr('تفعيل التنبيهات', 'Enable reminders')),
                    value: app.notifOn,
                    onChanged: (v) async {
                      await app.set('notif', v);
                      if (v) await askPerm();
                      await scheduleAll();
                      setS(() {});
                    }),
                SwitchListTile(
                    title: Text(tr('صوت التنبيه', 'Alert sound')),
                    value: app.sound,
                    onChanged: (v) async {
                      await app.set('sound', v);
                      await scheduleAll();
                      setS(() {});
                    }),
                row('morning', 360, tr('أذكار الصباح', 'Morning')),
                row('evening', 990, tr('أذكار المساء', 'Evening')),
                row('sleep', 1320, tr('أذكار النوم', 'Bedtime')),
                const SizedBox(height: 8),
              ]),
            );
          }));
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    return Watch((c) => Scaffold(
          appBar: AppBar(title: Text(tr('الإعدادات', 'Settings'))),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            Text(tr('حجم الخط: ${app.font.round()}', 'Font size: ${app.font.round()}')),
            Slider(value: app.font, min: 16, max: 34, divisions: 18, onChanged: (v) => app.set('font', v)),
            Container(padding: const EdgeInsets.all(12), alignment: Alignment.center, child: Text('سبحان الله وبحمده', style: TextStyle(fontFamily: 'Amiri', fontSize: app.font))),
            SwitchListTile(title: Text(tr('الوضع الليلي', 'Dark mode')), value: app.dark, onChanged: (v) => app.set('dark', v)),
            SwitchListTile(title: Text(tr('اهتزاز عند كل 33 في السبحة', 'Vibrate every 33 in Tasbih')), value: app.vib, onChanged: (v) => app.set('vib', v)),
            ListTile(leading: const Icon(Icons.notifications_active_rounded), title: Text(tr('التنبيهات وصوتها', 'Reminders & sound')), onTap: () => showReminders(context)),
            ListTile(
              leading: const Icon(Icons.language_rounded),
              title: Text(tr('لغة التطبيق', 'App language')),
              trailing: SegmentedButton<String>(
                segments: const [ButtonSegment(value: 'ar', label: Text('العربية')), ButtonSegment(value: 'en', label: Text('EN'))],
                selected: {app.en ? 'en' : 'ar'},
                onSelectionChanged: (s) => app.set('lang', s.first),
              ),
            ),
            const SizedBox(height: 24),
            cardBox(
                c,
                Column(children: [
                  Text(tr('نبذة عن المطور', 'About the developer'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 8),
                  Text(tr('فكرة وتطوير التطبيق: بوميدونة مختار', 'Idea & development: Boumedouna Mokhtar'), textAlign: TextAlign.center),
                ])),
          ]),
        ));
  }
}

// ---------- Adhkar tab ----------
class AdhkarTab extends StatelessWidget {
  const AdhkarTab({super.key});
  Widget feat(BuildContext c, IconData ic, String label, List<Color> cols, Widget page) => Expanded(
        child: InkWell(
          onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => page)),
          borderRadius: BorderRadius.circular(18),
          child: Container(
            height: 88,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), gradient: LinearGradient(colors: cols)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(ic, color: Colors.white, size: 30),
              const SizedBox(height: 6),
              Text(label, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Text(tr('الأذكار', 'Adhkar'), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        Row(children: [
          feat(context, Icons.directions_car_rounded, tr('وضع القيادة', 'Driving'), const [Color(0xFF0E7490), Color(0xFF0F1B4D)], const DrivingPage()),
          const SizedBox(width: 10),
          feat(context, Icons.child_care_rounded, tr('وضع الأطفال', 'Kids'), const [Color(0xFFEC4899), Color(0xFF8B5CF6)], const KidsPage()),
          const SizedBox(width: 10),
          feat(context, Icons.emoji_events_rounded, tr('تحدي 30 يوم', '30-day'), const [Color(0xFFF59E0B), Color(0xFFB45309)], const ChallengePage()),
        ]),
        const SizedBox(height: 14),
        for (final id in catOrder)
          if (cats.containsKey(id))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: cardBox(
                  context,
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(backgroundColor: purple.withOpacity(0.12), child: const Icon(Icons.auto_awesome_rounded, color: purple)),
                    title: Text(cats[id]!.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(tr('${cats[id]!.items.length} ذكر · ${cats[id]!.minutes} دقيقة تقريبًا', '${cats[id]!.items.length} adhkar · ~${cats[id]!.minutes} min')),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => openCat(context, id),
                  ),
                  pad: const EdgeInsets.symmetric(horizontal: 14, vertical: 4)),
            ),
      ]),
    );
  }
}

// ---------- Reader ----------
class ReaderPage extends StatefulWidget {
  final String id;
  final int start;
  const ReaderPage(this.id, {super.key, this.start = 0});
  @override
  State<ReaderPage> createState() => _ReaderState();
}

class _ReaderState extends State<ReaderPage> {
  late final Cat cat = cats[widget.id]!;
  late int idx = widget.start;
  late int rem = cat.items[widget.start].count;

  @override
  void dispose() {
    tts.stop();
    super.dispose();
  }

  void go(int i) {
    tts.stop();
    setState(() {
      idx = i;
      rem = cat.items[i].count;
    });
  }

  void tapCount() {
    if (rem <= 0) return;
    HapticFeedback.selectionClick();
    setState(() => rem--);
    if (rem <= 0) {
      Future.delayed(const Duration(milliseconds: 280), () {
        if (!mounted) return;
        if (idx < cat.items.length - 1) {
          go(idx + 1);
        } else {
          finish();
        }
      });
    }
  }

  Future<void> finish() async {
    final first = app.markDone(cat.id);
    await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
              icon: const Icon(Icons.auto_awesome_rounded, color: gold, size: 40),
              title: Text(tr('أحسنت!', 'Well done!')),
              content: Text(tr('أكملت ${cat.name}. نورك اليوم اكتمل.${first ? "\n+10 نقاط" : ""}', 'You completed ${cat.name}. Your light is complete today.${first ? "\n+10 points" : ""}'), textAlign: TextAlign.center),
              actions: [
                TextButton(onPressed: () => Share.share(tr('أكملت ${cat.name} في تطبيق مشكاة ✨', 'I completed ${cat.name} in Mishkat ✨')), child: Text(tr('شارك إنجازك', 'Share'))),
                ElevatedButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('إغلاق', 'Close'))),
              ],
            ));
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final it = cat.items[idx];
    final n = cat.items.length;
    final fid = '${cat.id}:$idx';
    final fav = app.favs.contains(fid);
    final grey = Theme.of(context).hintColor;
    final full = '${it.text}${it.virtue.isNotEmpty ? "\n\n${it.virtue}" : ""}${it.source.isNotEmpty ? "\n${it.source}" : ""}\n— مشكاة';
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Row(children: [
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back_rounded)),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(cat.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                Text(tr('$n ذكر', '$n adhkar'), style: TextStyle(color: grey)),
              ])),
              TextButton.icon(onPressed: () => go(0), icon: const Icon(Icons.restart_alt_rounded), label: Text(tr('إعادة من البداية', 'Restart'))),
            ]),
            const SizedBox(height: 8),
            Expanded(
              child: cardBox(
                  context,
                  Column(children: [
                    Row(children: [
                      IconButton(onPressed: idx > 0 ? () => go(idx - 1) : null, icon: const Icon(Icons.chevron_right_rounded)),
                      Expanded(child: Text(tr('${idx + 1} من $n', '${idx + 1} of $n'), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold))),
                      IconButton(onPressed: idx < n - 1 ? () => go(idx + 1) : null, icon: const Icon(Icons.chevron_left_rounded)),
                    ]),
                    LinearProgressIndicator(value: (idx + 1) / n, color: gold, backgroundColor: gold.withOpacity(0.18), minHeight: 5, borderRadius: BorderRadius.circular(6)),
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Column(children: [
                            Text(it.text, textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Amiri', fontSize: app.font, height: 1.9)),
                            if (it.virtue.isNotEmpty) ...[const SizedBox(height: 14), Text(it.virtue, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: grey))],
                            if (it.source.isNotEmpty) ...[const SizedBox(height: 6), Text(it.source, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: grey))],
                          ]),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: double.infinity,
                      height: 60,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(backgroundColor: gold, foregroundColor: navy, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
                        onPressed: rem > 0 ? tapCount : null,
                        child: Text(rem <= 0 ? '✓' : (it.count > 1 ? tr('اضغط للعد · بقي $rem', 'Tap to count · $rem left') : tr('اضغط للإكمال', 'Tap to complete')), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                      IconButton(onPressed: () => speak(context, it.text), icon: const Icon(Icons.volume_up_rounded)),
                      IconButton(
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: full));
                            toast(context, tr('تم النسخ', 'Copied'));
                          },
                          icon: const Icon(Icons.copy_rounded)),
                      IconButton(onPressed: () => Share.share(full), icon: const Icon(Icons.share_rounded)),
                      IconButton(
                          onPressed: () => setState(() => app.toggleFav(fid)),
                          icon: Icon(fav ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: fav ? Colors.red : null)),
                    ]),
                  ])),
            ),
          ]),
        ),
      ),
    );
  }
}

// ---------- Tasbih ----------
const tasbihList = ['سبحان الله', 'الحمد لله', 'الله أكبر', 'لا إله إلا الله', 'أستغفر الله', 'لا حول ولا قوة إلا بالله', 'اللهم صل على محمد', 'سبحان الله وبحمده، سبحان الله العظيم'];

class TasbihPage extends StatefulWidget {
  const TasbihPage({super.key});
  @override
  State<TasbihPage> createState() => _TasbihState();
}

class _TasbihState extends State<TasbihPage> {
  int sel = prefs.getInt('tsel') ?? 0;
  int get cur => prefs.getInt('tc$sel') ?? 0;
  int dayCount(int i, DateTime d) => prefs.getInt('td$i:${dk(d)}') ?? 0;
  int get week {
    final n = DateTime.now();
    var s = 0;
    for (var k = 0; k < 7; k++) {
      s += dayCount(sel, DateTime(n.year, n.month, n.day - k));
    }
    return s;
  }

  void tap() {
    final c = cur + 1;
    final d = dayCount(sel, DateTime.now()) + 1;
    prefs.setInt('tc$sel', c);
    prefs.setInt('td$sel:${dk(DateTime.now())}', d);
    if (app.vib && c % 33 == 0) {
      HapticFeedback.heavyImpact();
    } else {
      HapticFeedback.selectionClick();
    }
    setState(() {});
    if (sel == 4) {
      final t = (prefs.getInt('istig') ?? 0) + 1;
      prefs.setInt('istig', t);
      if (t % 1000 == 0) {
        showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
                  icon: const Text('🌳', style: TextStyle(fontSize: 40)),
                  title: Text(tr('ما شاء الله!', 'Masha Allah!')),
                  content: Text(tr('لقد زرعت 1000 شجرة في الجنة بإذن الله', 'You have planted 1000 trees in Paradise, God willing'), textAlign: TextAlign.center),
                  actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('إغلاق', 'Close')))],
                ));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = dayCount(sel, DateTime.now());
    return SafeArea(
      child: Column(children: [
        const SizedBox(height: 12),
        SizedBox(
          height: 48,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: tasbihList.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (c, i) => ChoiceChip(
                label: Text(tasbihList[i]),
                selected: sel == i,
                onSelected: (_) {
                  prefs.setInt('tsel', i);
                  setState(() => sel = i);
                }),
          ),
        ),
        Expanded(
          child: Center(
            child: GestureDetector(
              onTap: tap,
              child: Container(
                width: 270,
                height: 270,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, gradient: const RadialGradient(colors: [Color(0xFFFFE9A6), gold, Color(0xFFB8860B)]), boxShadow: [BoxShadow(color: gold.withOpacity(0.45), blurRadius: 30, spreadRadius: 4)]),
                child: Text('$cur', style: const TextStyle(fontSize: 84, fontWeight: FontWeight.bold, color: navy)),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(tasbihList[sel], textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'Amiri', fontSize: 24)),
        ),
        const SizedBox(height: 8),
        Text(tr('هدفك 100، أكملت $d', 'Goal 100, done $d'), style: const TextStyle(fontWeight: FontWeight.bold)),
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 8, 32, 4),
          child: LinearProgressIndicator(value: (d / 100).clamp(0.0, 1.0), color: gold, backgroundColor: gold.withOpacity(0.18), minHeight: 7, borderRadius: BorderRadius.circular(8)),
        ),
        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          Column(children: [Text(tr('اليوم', 'Today'), style: TextStyle(color: Theme.of(context).hintColor)), Text('$d', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold))]),
          Column(children: [Text(tr('الأسبوع', 'Week'), style: TextStyle(color: Theme.of(context).hintColor)), Text('$week', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold))]),
          OutlinedButton.icon(
              onPressed: () {
                prefs.setInt('tc$sel', 0);
                setState(() {});
              },
              icon: const Icon(Icons.refresh_rounded),
              label: Text(tr('تصفير', 'Reset'))),
        ]),
        SwitchListTile(
            dense: true,
            title: Text(tr('اهتزاز عند كل 33', 'Vibrate every 33')),
            value: app.vib,
            onChanged: (v) async {
              await prefs.setBool('vib', v);
              setState(() {});
            }),
        const SizedBox(height: 4),
      ]),
    );
  }
}

// ---------- Profile ----------
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfileState();
}

class _ProfileState extends State<ProfilePage> {
  Future<void> pick() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 512);
      if (x == null) return;
      final dir = await getApplicationDocumentsDirectory();
      final p = '${dir.path}/avatar_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await File(x.path).copy(p);
      await app.set('photo', p);
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) toast(context, tr('تعذّر اختيار الصورة', 'Could not pick image'));
    }
  }

  Future<void> editName() async {
    final ctl = TextEditingController(text: app.name);
    await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
              title: Text(tr('اسمك', 'Your name')),
              content: TextField(controller: ctl, autofocus: true),
              actions: [
                ElevatedButton(
                    onPressed: () async {
                      await app.set('name', ctl.text.trim());
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    child: Text(tr('حفظ', 'Save')))
              ],
            ));
    if (mounted) setState(() {});
  }

  Widget stat(String v, String l) => Expanded(
      child: cardBox(
          context,
          Column(children: [
            Text(v, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: purple)),
            const SizedBox(height: 2),
            Text(l, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
          ]),
          pad: const EdgeInsets.all(12)));

  Widget calendar() {
    final n = DateTime.now();
    final first = DateTime(n.year, n.month, 1);
    final offset = (first.weekday % 7 + 1) % 7;
    final days = DateTime(n.year, n.month + 1, 0).day;
    final heads = app.en ? ['S', 'S', 'M', 'T', 'W', 'T', 'F'] : ['س', 'ح', 'ن', 'ث', 'ر', 'خ', 'ج'];
    final cells = <Widget>[for (final h in heads) Center(child: Text(h, style: const TextStyle(fontWeight: FontWeight.bold))), for (var i = 0; i < offset; i++) const SizedBox()];
    for (var d = 1; d <= days; d++) {
      final dt = DateTime(n.year, n.month, d);
      final done = app.doneOn(dt).isNotEmpty;
      final future = dt.isAfter(DateTime(n.year, n.month, n.day));
      cells.add(Container(
        margin: const EdgeInsets.all(3),
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, color: done ? green : (future ? Colors.transparent : Colors.grey.withOpacity(0.25))),
        child: Text('$d', style: TextStyle(fontSize: 12, color: done ? Colors.white : null)),
      ));
    }
    return GridView.count(crossAxisCount: 7, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), children: cells);
  }

  @override
  Widget build(BuildContext context) {
    final favs = app.favs;
    final n = DateTime.now();
    return SafeArea(
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Center(
            child: GestureDetector(
          onTap: pick,
          child: CircleAvatar(
            radius: 50,
            backgroundColor: purple.withOpacity(0.15),
            backgroundImage: app.photo.isNotEmpty && File(app.photo).existsSync() ? FileImage(File(app.photo)) : null,
            child: app.photo.isNotEmpty && File(app.photo).existsSync() ? null : const Icon(Icons.add_a_photo_rounded, size: 36, color: purple),
          ),
        )),
        const SizedBox(height: 8),
        Center(
            child: TextButton.icon(
                onPressed: editName,
                icon: const Icon(Icons.edit_rounded, size: 18),
                label: Text(app.name.isEmpty ? tr('أضف اسمك', 'Add your name') : app.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)))),
        const SizedBox(height: 8),
        Row(children: [
          stat('${app.streak}', tr('واظبت يوم متتالي', 'Day streak')),
          const SizedBox(width: 10),
          stat('${app.points}', tr('رصيد الإنجاز', 'Points')),
          const SizedBox(width: 10),
          stat('${app.totalDays}', tr('أيام الإنجاز', 'Active days')),
        ]),
        const SizedBox(height: 16),
        Text('${(app.en ? _gmE : _gmA)[n.month - 1]} ${n.year}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        cardBox(context, calendar(), pad: const EdgeInsets.all(8)),
        const SizedBox(height: 16),
        Text(tr('الأذكار المفضلة', 'Favorites'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        if (favs.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(tr('اضغط على القلب داخل أي ذكر لإضافته هنا', 'Tap the heart on any dhikr to add it here'), style: TextStyle(color: Theme.of(context).hintColor))),
        for (final f in favs)
          if (cats.containsKey(f.split(':')[0]) && int.parse(f.split(':')[1]) < cats[f.split(':')[0]]!.items.length)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: cardBox(
                  context,
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(cats[f.split(':')[0]]!.items[int.parse(f.split(':')[1])].text, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'Amiri', fontSize: 17)),
                    subtitle: Text(cats[f.split(':')[0]]!.name),
                    onTap: () async {
                      await openCat(context, f.split(':')[0], start: int.parse(f.split(':')[1]));
                      if (mounted) setState(() {});
                    },
                  ),
                  pad: const EdgeInsets.symmetric(horizontal: 14, vertical: 2)),
            ),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsPage())), icon: const Icon(Icons.settings_rounded), label: Text(tr('الإعدادات', 'Settings'))),
      ]),
    );
  }
}

// ---------- Driving mode ----------
class DrivingPage extends StatefulWidget {
  const DrivingPage({super.key});
  @override
  State<DrivingPage> createState() => _DrivingState();
}

class _DrivingState extends State<DrivingPage> {
  String id = 'morning';
  bool run = false;
  String text = '';

  Future<void> start() async {
    try {
      final ok = await tts.isLanguageAvailable('ar');
      if (ok == false || ok == 0) {
        if (mounted) toast(context, tr('ثبّت صوتًا عربيًا من إعدادات الهاتف (تحويل النص إلى كلام)', 'Install an Arabic voice in phone text-to-speech settings'));
        return;
      }
      await tts.setLanguage('ar');
      await tts.setPitch(1.0);
      await tts.setSpeechRate(0.38);
    } catch (_) {
      return;
    }
    setState(() => run = true);
    for (final it in cats[id]!.items) {
      for (var r = 0; r < min(it.count, 3); r++) {
        if (!run || !mounted) return;
        setState(() => text = it.text);
        await tts.speak(it.text);
        await Future.delayed(const Duration(seconds: 2));
      }
    }
    if (mounted) {
      setState(() {
        run = false;
        text = '';
      });
    }
  }

  void stop() {
    run = false;
    tts.stop();
    if (mounted) setState(() => text = '');
  }

  @override
  void dispose() {
    run = false;
    tts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ids = ['morning', 'evening', 'sleep', 'after_prayer', 'travel'];
    return Scaffold(
      backgroundColor: const Color(0xFF0B0F24),
      appBar: AppBar(title: Text(tr('وضع القيادة', 'Driving mode')), backgroundColor: Colors.transparent, foregroundColor: Colors.white),
      body: SafeArea(
        child: Column(children: [
          Wrap(spacing: 8, children: [for (final i in ids) ChoiceChip(label: Text(cats[i]!.name), selected: id == i, onSelected: run ? null : (_) => setState(() => id = i))]),
          Expanded(
            child: Center(
                child: Padding(
              padding: const EdgeInsets.all(20),
              child: SingleChildScrollView(
                  child: Text(run ? text : tr('اضغط ابدأ ثم أعد خلف القارئ.\nيُقرأ كل ذكر حتى 3 مرات.', 'Press start and repeat after the voice.\nEach dhikr is read up to 3 times.'),
                      textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Amiri', fontSize: run ? 28 : 18, color: Colors.white, height: 1.9))),
            )),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: SizedBox(
              width: double.infinity,
              height: 80,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: run ? Colors.red : gold, foregroundColor: run ? Colors.white : navy, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))),
                onPressed: run ? stop : start,
                icon: Icon(run ? Icons.stop_rounded : Icons.play_arrow_rounded, size: 36),
                label: Text(run ? tr('إيقاف', 'Stop') : tr('ابدأ القراءة', 'Start'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

// ---------- Kids mode ----------
class KidsPage extends StatelessWidget {
  const KidsPage({super.key});
  @override
  Widget build(BuildContext context) {
    const kids = [
      ['🌅', 'الصباح', 'Morning', 'morning', 0xFFF59E0B],
      ['🌙', 'المساء', 'Evening', 'evening', 0xFF8B5CF6],
      ['🛏️', 'النوم', 'Sleep', 'sleep', 0xFF3B82F6],
      ['🍽️', 'الأكل', 'Eating', 'eat', 0xFFEF4444],
      ['🏠', 'دخول المنزل', 'Home', 'enter_home', 0xFF10B981],
      ['🚪', 'الخروج', 'Going out', 'leave_home', 0xFF06B6D4],
      ['🕌', 'دخول المسجد', 'Mosque', 'enter_mosque', 0xFFEC4899],
      ['🤲', 'بعد الصلاة', 'After prayer', 'after_prayer', 0xFF84CC16],
    ];
    return Scaffold(
      appBar: AppBar(title: Text(tr('وضع الأطفال', 'Kids mode'))),
      body: GridView.count(
        padding: const EdgeInsets.all(16),
        crossAxisCount: 2,
        crossAxisSpacing: 14,
        mainAxisSpacing: 14,
        children: [
          for (final k in kids)
            InkWell(
              borderRadius: BorderRadius.circular(28),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => KidsDetail(k[3] as String, k[0] as String, Color(k[4] as int)))),
              child: Container(
                decoration: BoxDecoration(color: Color(k[4] as int), borderRadius: BorderRadius.circular(28)),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(k[0] as String, style: const TextStyle(fontSize: 60)),
                  const SizedBox(height: 6),
                  Text(app.en ? k[2] as String : k[1] as String, style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold)),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}

class KidsDetail extends StatelessWidget {
  final String id, emoji;
  final Color color;
  const KidsDetail(this.id, this.emoji, this.color, {super.key});
  @override
  Widget build(BuildContext context) {
    final items = cats[id]!.items;
    return Scaffold(
      backgroundColor: color.withOpacity(0.12),
      appBar: AppBar(title: Text('$emoji ${cats[id]!.name}')),
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: items.length,
        itemBuilder: (c, i) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(26), border: Border.all(color: color, width: 3)),
            child: Column(children: [
              Text(emoji, style: const TextStyle(fontSize: 44)),
              const SizedBox(height: 6),
              Text(items[i].text, textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'Amiri', fontSize: 26, height: 1.9, color: Colors.black87)),
              const SizedBox(height: 8),
              FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: color), onPressed: () => speak(context, items[i].text, pitch: 1.7, rate: 0.33), icon: const Icon(Icons.volume_up_rounded), label: Text(tr('استمع وردّد', 'Listen & repeat'))),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---------- 30-day challenge ----------
class ChallengePage extends StatelessWidget {
  const ChallengePage({super.key});
  @override
  Widget build(BuildContext context) {
    final days = min(app.totalDays, 30);
    return Scaffold(
      appBar: AppBar(title: Text(tr('تحدي 30 يوم', '30-day challenge'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        cardBox(
            context,
            Column(children: [
              Text(tr('أكملت $days من 30 يومًا', '$days of 30 days'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              LinearProgressIndicator(value: days / 30, color: gold, backgroundColor: gold.withOpacity(0.18), minHeight: 8, borderRadius: BorderRadius.circular(8)),
              const SizedBox(height: 8),
              Text(tr('كل يوم تكمل فيه أذكارك يُفتح لك حديث جديد', 'Each day you complete adhkar unlocks a new hadith'), textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).hintColor)),
            ])),
        const SizedBox(height: 12),
        for (var i = 0; i < min(30, hadiths.length); i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: cardBox(
                context,
                i < days
                    ? ExpansionTile(
                        shape: const Border(),
                        tilePadding: EdgeInsets.zero,
                        leading: const Icon(Icons.lock_open_rounded, color: green),
                        title: Text(tr('اليوم ${i + 1}', 'Day ${i + 1}'), style: const TextStyle(fontWeight: FontWeight.bold)),
                        children: [
                          Text(hadiths[i][0], textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'Amiri', fontSize: 22, height: 1.9)),
                          const SizedBox(height: 6),
                          Text(hadiths[i][1], style: TextStyle(color: Theme.of(context).hintColor)),
                          IconButton(onPressed: () => Share.share('${hadiths[i][0]}\n(${hadiths[i][1]})\n— مشكاة'), icon: const Icon(Icons.share_rounded)),
                        ],
                      )
                    : ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.lock_rounded, color: Colors.grey), title: Text(tr('اليوم ${i + 1}', 'Day ${i + 1}')), subtitle: Text(tr('أكمل أذكارك لتفتحه', 'Complete adhkar to unlock'))),
                pad: const EdgeInsets.symmetric(horizontal: 14, vertical: 4)),
          ),
      ]),
    );
  }
}
