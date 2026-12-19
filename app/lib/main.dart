import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'forecast_reminder.dart';
import 'guard.dart';
import 'maintenance.dart';
import 'power.dart';
import 'screens/bike_alarm_screen.dart';
import 'screens/crash_screen.dart';
import 'screens/guard_screen.dart';
import 'screens/maintenance_screen.dart';
import 'screens/history_screen.dart';
import 'screens/ride_screen.dart';
import 'screens/settings_screen.dart';
import 'settings.dart';
import 'tracker.dart';
import 'voice.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppSettings.i.load();
  await Maintenance.i.load();
  Maintenance.i.flushZalo(); // tin Zalo còn tồn từ lúc mất sóng
  Voice.init();
  // báo thức đạp xe mở app (màn khoá / bấm thông báo) -> màn báo thức
  final launch = await initAlarmHandling(_onNotification);
  initForecastReminder(); // hẹn nhắc + báo thức (không chờ)
  runApp(const HanhTrinhApp());
  if (launch != null) {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _onNotification(launch),
    );
  }
}

final navKey = GlobalKey<NavigatorState>();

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
  void open() => navKey.currentState?.push(
    MaterialPageRoute(
      builder: (_) => BikeAlarmScreen(title: title, body: body, id: r.id),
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
  }

  bool _crashOpen = false;

  Future<void> _onCrash() async {
    if (_crashOpen) return;
    _crashOpen = true;
    await Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CrashScreen(test: Tracker.i.crashIsTest),
      ),
    );
    _crashOpen = false;
  }

  // Bấm "Tắt hẳn" trên thông báo: người dùng đã chọn rồi, tắt luôn không hỏi lại
  void _fromNotification() => shutdownApp();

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
            PowerStrip(onPower: () => showShutdownSheet(context)),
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
