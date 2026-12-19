import 'dart:ui';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'forecast.dart';

/// Nhắc theo giờ người dùng chọn (mặc định 20:00 tối hôm trước): "Sáng mai 6:00–8:00 rất tốt…".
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
  final m =
      p.getInt('fcAt') ?? 1200; // giờ nhắc (phút trong ngày), mặc định 20:00
  var at = DateTime(now.year, now.month, now.day, m ~/ 60, m % 60);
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
  final p = await SharedPreferences.getInstance();
  if (!(p.getBool('fcNotify') ?? true)) return;
  // chỉ báo quanh giờ đã hẹn (máy tiết kiệm pin có thể chạy trễ); trễ quá 3 giờ thì bỏ
  final at = p.getInt('fcAt') ?? 1200;
  final nowM = now.hour * 60 + now.minute;
  if (nowM < at - 10 || nowM > at + 180) return;
  final pref = RidePref(p.getInt('rideFrom') ?? 270, p.getInt('rideTo') ?? 420);
  RidePref.current = pref;
  // nhắc trước giờ đạp trong ngày -> báo cho hôm nay; sau giờ đạp -> báo cho ngày mai
  final forToday = at < pref.fromMin;
  final today = '${now.year}-${now.month}-${now.day}';
  if (p.getString('fcNotified') == today) return; // mỗi ngày một lần
  // vị trí: nơi xem dự báo gần nhất (chạy nền không lấy GPS)
  final old = await cachedForecast();
  if (old == null) return;
  final fc = await loadForecast(old.lat, old.lng);
  if (fc == null) return;
  final tmr = forToday ? now : now.add(const Duration(days: 1));
  final day = fc.days.where(
    (d) =>
        d.date.year == tmr.year &&
        d.date.month == tmr.month &&
        d.date.day == tmr.day,
  );
  if (day.isEmpty) return;
  final text = reminderText(day.first, pref, today: forToday);
  final n = await _plugin();
  await n.show(
    id: 7301,
    title: forToday ? 'Dự báo đạp xe hôm nay' : 'Dự báo đạp xe ngày mai',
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
