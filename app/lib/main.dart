import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'app_lock.dart';
import 'error_log.dart';
import 'forecast_reminder.dart';
import 'guard.dart';
import 'link.dart';
import 'maintenance.dart';
import 'power.dart';
import 'screens/bike_alarm_screen.dart';
import 'screens/chore_ask.dart';
import 'screens/crash_screen.dart';
import 'screens/guard_screen.dart';
import 'screens/maintenance_screen.dart';
import 'screens/history_screen.dart';
import 'screens/lock_screen.dart';
import 'screens/ride_screen.dart';
import 'screens/settings_screen.dart';
import 'settings.dart';
import 'tracker.dart';
import 'voice.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ErrorLog.install(); // ghi lỗi vào nhật ký (Cài đặt → Thử nghiệm)
  await AppSettings.i.load();
  // phần nối xe chạy ở tầng Android: gửi cài đặt nhắc tắt app sang, đổi thì gửi lại
  (int, bool)? sent;
  void syncOff() {
    final s = AppSettings.i, v = (s.offMin, s.offSay && s.voice);
    if (v == sent) return;
    sent = v;
    Guard.offPrefs(v.$1, v.$2);
  }

  syncOff();
  AppSettings.i.addListener(syncOff);
  Guard.i.offKeep.addListener(Tracker.i.offNag.keepOn);
  await Maintenance.i.load();
  await AppLock.i.load();
  // đăng ký trước MaterialApp: nút Back khi đang khoá không lùi màn phía sau
  WidgetsBinding.instance.addObserver(_LockWatch());
  Maintenance.i.flushZalo(); // tin Zalo còn tồn từ lúc mất sóng
  Voice.init();
  // báo thức đạp xe mở app (màn khoá / bấm thông báo) -> màn báo thức
  final launch = await initAlarmHandling(_onNotification);
  initForecastReminder(); // hẹn nhắc + báo thức (không chờ)
  Link.start(); // dùng nhiều máy (không chờ)
  runApp(const HanhTrinhApp());
  if (launch != null) {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _onNotification(launch),
    );
  }
}

final navKey = GlobalKey<NavigatorState>();
final _lockNav = GlobalKey<NavigatorState>();

/// Rời app -> khoá ngay; nút Back khi đang khoá
class _LockWatch with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden) {
      AppLock.i.left();
    } else if (s == AppLifecycleState.resumed) {
      AppLock.i.back();
    }
  }

  @override
  Future<bool> didPopRoute() async {
    if (!AppLock.i.showing) return false;
    await _lockNav.currentState?.maybePop(); // đóng bảng SOS nếu đang mở
    return true;
  }
}

/// Màn khoá che lên toàn app (có Navigator riêng để mở bảng SOS)
Widget _lockGate(BuildContext context, Widget? child) => ListenableBuilder(
  listenable: AppLock.i,
  builder: (context, _) => Stack(
    children: [
      ?child,
      if (AppLock.i.showing)
        Positioned.fill(
          // HeroControllerScope.none: KHÔNG dùng chung bộ chuyển cảnh với app – nếu dùng chung,
          // đóng màn khoá sẽ làm hỏng mọi màn / bảng mở sau đó (lỗi nút Tắt hẳn ở 1.13.0)
          child: HeroControllerScope.none(
            child: Navigator(
              key: _lockNav,
              onGenerateRoute: (_) =>
                  MaterialPageRoute(builder: (_) => const LockScreen()),
            ),
          ),
        ),
    ],
  ),
);

/// Bấm vào thông báo: báo thức -> màn báo thức (nút Tắt trên thông báo: đọc dự báo luôn)
void _onNotification(NotificationResponse r) {
  Map<String, dynamic> j;
  try {
    j = jsonDecode(r.payload ?? '') as Map<String, dynamic>;
  } catch (_) {
    return;
  }
  if (j['alarm'] != true) return;
  final title = j['t'] as String? ?? 'Dậy đạp xe',
      body = j['b'] as String? ?? '';
  if (r.actionId == 'tat') {
    stopAlarm(r.id);
    Guard.alarmDone();
    speakForecast(body);
    return;
  }
  // màn báo thức hiện trên màn khoá
  void open() => AppLock.i.over(
    () async => navKey.currentState?.push(
      MaterialPageRoute(
        builder: (_) => BikeAlarmScreen(title: title, body: body, id: r.id),
      ),
    ),
  );
  if (navKey.currentState != null) {
    open();
  } else {
    WidgetsBinding.instance.addPostFrameCallback((_) => open());
  }
}

class HanhTrinhApp extends StatelessWidget {
  const HanhTrinhApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hành Trình',
      navigatorKey: navKey,
      builder: _lockGate,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: kBg,
        colorScheme: const ColorScheme.dark(
          primary: kAccent,
          onPrimary: Colors.black,
          secondary: kStart,
          surface: kPanel,
          error: kDanger,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: kBg,
          centerTitle: false,
        ),
      ),
      home: const Home(),
    );
  }
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    Guard.i.openTab.addListener(_openTab);
    Guard.i.shutdownReq.addListener(_fromNotification);
    Guard.i.init();
    // Cho phép thông báo (nhắc bảo dưỡng tự động) – Android 13 trở lên mới hỏi
    Guard.askPerms(['android.permission.POST_NOTIFICATIONS']);
    Tracker.i.crash.addListener(_onCrash);
    Link.view.addListener(_askChores);
    AppLock.i.addListener(_askChores);
    _askChores();
  }

  @override
  void dispose() {
    Link.view.removeListener(_askChores);
    AppLock.i.removeListener(_askChores);
    super.dispose();
  }

  bool _asking = false;

  /// Việc bảo dưỡng vừa bấm Xong bên Nhắc việc: hỏi đếm lại km, từng việc một.
  /// Đang khóa, đang đạp hay đang xem màn khác thì chờ
  void _askChores() {
    if (_asking || Link.asking.isEmpty) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _askAll())
      ..ensureVisualUpdate(); // màn hình đang đứng yên thì không tự có khung mới
  }

  Future<void> _askAll() async {
    if (_asking) return;
    _asking = true;
    try {
      while (mounted &&
          !AppLock.i.showing &&
          !Tracker.i.active &&
          (ModalRoute.of(context)?.isCurrent ?? false)) {
        final item = Link.asking.firstOrNull;
        if (item == null) break;
        await askChore(context, item);
      }
    } finally {
      _asking = false;
    }
  }

  bool _crashOpen = false;

  Future<void> _onCrash() async {
    if (_crashOpen) return;
    _crashOpen = true;
    // đếm ngược té ngã hiện trên màn khoá
    await AppLock.i.over(
      () => Navigator.of(context).push(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => CrashScreen(test: Tracker.i.crashIsTest),
        ),
      ),
    );
    _crashOpen = false;
  }

  // Bấm "Tắt hẳn" trên thông báo: người dùng đã chọn rồi, tắt luôn không hỏi lại
  void _fromNotification() => shutdownApp();

  /// Nút "Tắt hẳn": ghi lại lần bấm; bảng hỏi lỗi thì báo lỗi lên màn hình và hỏi bằng hộp đơn giản
  Future<void> _power(BuildContext context) async {
    ErrorLog.add('bấm Tắt hẳn');
    try {
      await showShutdownSheet(context);
    } catch (e, st) {
      ErrorLog.add('bảng Tắt hẳn lỗi', e, st);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: kDanger,
          duration: const Duration(seconds: 15),
          content: Text('Lỗi nút Tắt hẳn: $e'),
        ),
      );
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Tắt hẳn ứng dụng?'),
          content: const Text('Ứng dụng sẽ đóng và không chạy nền nữa.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Không'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('TẮT HẲN'),
            ),
          ],
        ),
      );
      if (ok == true) await shutdownApp();
    }
  }

  void _openTab() {
    if (Guard.i.openTab.value == 'guard') setState(() => _tab = 1);
    // Bấm thông báo nhắc bảo dưỡng
    if (Guard.i.openTab.value == 'maint') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const MaintenanceScreen()));
        }
      });
    }
    // Lối tắt "Tắt hẳn" khi nhấn giữ biểu tượng app
    if (Guard.i.openTab.value == 'shutdown') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showShutdownSheet(context);
      });
    }
    Guard.i.openTab.value = null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          const RideScreen(),
          const GuardScreen(),
          const HistoryScreen(),
          const SettingsScreen(),
        ],
      ),
      bottomNavigationBar: ListenableBuilder(
        listenable: Guard.i,
        builder: (context, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PowerStrip(onPower: () => _power(context)),
            NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              backgroundColor: kPanel,
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.speed),
                  label: 'Chạy',
                ),
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: Guard.i.guard || Guard.i.siren,
                    backgroundColor: Guard.i.siren
                        ? kDanger
                        : const Color(0xFF2ECC71),
                    child: const Icon(Icons.shield_outlined),
                  ),
                  label: 'Canh xe',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.history),
                  label: 'Lịch sử',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.tune),
                  label: 'Cài đặt',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
