import 'dart:ui';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'forecast.dart';

/// Nhắc tối hôm trước (20:00): "Sáng mai 6:00–8:00 rất tốt…".
/// Chạy nền bằng WorkManager (máy có thể chạy trễ ít phút khi tiết kiệm pin);
/// quá 23h mới chạy thì bỏ, khỏi báo nửa đêm.
const _task = 'du_bao_toi';
const _channel = AndroidNotificationDetails(
  'du_bao',
  'Dự báo đạp xe',
  channelDescription: 'Nhắc giờ đạp xe đẹp trời vào tối hôm trước',
  importance: Importance.defaultImportance,
  priority: Priority.defaultPriority,
  styleInformation: BigTextStyleInformation(''),
);

@pragma('vm:entry-point')
void forecastDispatcher() {
  Workmanager().executeTask((task, input) async {
    DartPluginRegistrant.ensureInitialized();
    try {
      await runEveningReminder();
    } catch (_) {}
    try {
      await scheduleEveningReminder();
    } catch (_) {}
    return true;
  });
}

/// Gọi lúc mở app: khởi động WorkManager và hẹn lần nhắc tới
Future<void> initForecastReminder() async {
  try {
    await Workmanager().initialize(forecastDispatcher);
    await scheduleEveningReminder();
  } catch (_) {}
}

Future<void> scheduleEveningReminder() async {
  final p = await SharedPreferences.getInstance();
  if (!(p.getBool('fcNotify') ?? true)) {
    await Workmanager().cancelByUniqueName(_task);
    return;
  }
  final now = DateTime.now();
  var at = DateTime(now.year, now.month, now.day, 20);
  if (!at.isAfter(now.add(const Duration(minutes: 5))))
    at = at.add(const Duration(days: 1));
  await Workmanager().registerOneOffTask(
    _task,
    _task,
    initialDelay: at.difference(now),
    existingWorkPolicy: ExistingWorkPolicy.replace,
    constraints: Constraints(networkType: NetworkType.connected),
  );
}

/// Xin quyền thông báo (Android 13+)
Future<void> askNotificationPermission() async {
  try {
    await _plugin().then(
      (n) => n
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission(),
    );
  } catch (_) {}
}

Future<FlutterLocalNotificationsPlugin> _plugin() async {
  final n = FlutterLocalNotificationsPlugin();
  await n.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    ),
  );
  return n;
}

Future<void> runEveningReminder() async {
  final now = DateTime.now();
  if (now.hour < 19 || now.hour >= 23) return;
  final p = await SharedPreferences.getInstance();
  if (!(p.getBool('fcNotify') ?? true)) return;
  final today = '${now.year}-${now.month}-${now.day}';
  if (p.getString('fcNotified') == today) return; // mỗi tối một lần
  // vị trí: nơi xem dự báo gần nhất (chạy nền không lấy GPS)
  final old = await cachedForecast();
  if (old == null) return;
  final fc = await loadForecast(old.lat, old.lng);
  if (fc == null) return;
  final tmr = now.add(const Duration(days: 1));
  final day = fc.days.where(
    (d) =>
        d.date.year == tmr.year &&
        d.date.month == tmr.month &&
        d.date.day == tmr.day,
  );
  if (day.isEmpty) return;
  final pref = RidePref(p.getInt('rideFrom') ?? 270, p.getInt('rideTo') ?? 420);
  final text = reminderText(day.first, pref);
  final n = await _plugin();
  await n.show(
    id: 7301,
    title: 'Dự báo đạp xe ngày mai',
    body: text,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        _channel.channelId,
        _channel.channelName,
        channelDescription: _channel.channelDescription,
        styleInformation: BigTextStyleInformation(text),
      ),
    ),
  );
  await p.setString('fcNotified', today);
}
