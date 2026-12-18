import 'package:flutter/material.dart';

import 'guard.dart';
import 'maintenance.dart';
import 'power.dart';
import 'screens/crash_screen.dart';
import 'screens/guard_screen.dart';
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
  Voice.init();
  runApp(const HanhTrinhApp());
}

class HanhTrinhApp extends StatelessWidget {
  const HanhTrinhApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hành Trình',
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
