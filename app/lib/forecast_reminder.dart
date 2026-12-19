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

/// Lịch nhắc đọc từ máy (dùng được cả khi chạy nền)
class RemindPlan {
  final bool on, prevDay;
  final int at, rideFrom, rideTo;
  final DateTime? planDate, remindDate;
  const RemindPlan({
    required this.on,
    required this.prevDay,
    required this.at,
    required this.rideFrom,
    required this.rideTo,
    this.planDate,
    this.remindDate,
  });

  static RemindPlan read(SharedPreferences p, [DateTime? now]) {
    final at = p.getInt('fcAt') ?? 1200, from = p.getInt('rideFrom') ?? 270;
    final to = p.getInt('rideTo') ?? 420;
    var pd = parseDay(p.getString('planDate'));
    // buổi hẹn đã qua -> về hằng ngày (kể cả khi không mở app)
    if (pd != null &&
        (now ?? DateTime.now()).isAfter(pd.add(Duration(minutes: to)))) {
      pd = null;
    }
    return RemindPlan(
      on: p.getBool('fcNotify') ?? true,
      prevDay: p.getBool('fcPrevDay') ?? (at >= from),
      at: at,
      rideFrom: from,
      rideTo: to,
      planDate: pd,
      remindDate: pd == null ? null : parseDay(p.getString('remindDate')),
    );
  }

  /// Lần nhắc tới sau [now]: (lúc nhắc, ngày đạp được báo); không có -> null
  (DateTime, DateTime)? next(DateTime now) {
    if (!on) return null;
    final today = DateTime(now.year, now.month, now.day);
    DateTime at0(DateTime d) => d.add(Duration(minutes: at));
    final pd = planDate, rd = remindDate;
    if (pd != null) {
      if (rd == null) return null;
      final t = at0(rd);
      return t.isAfter(now) ? (t, pd) : null;
    }
    var t = at0(today);
    if (!t.isAfter(now)) t = at0(today.add(const Duration(days: 1)));
    final d = DateTime(t.year, t.month, t.day);
    return (t, prevDay ? d.add(const Duration(days: 1)) : d);
  }

  /// Ngày đạp cần báo nếu nhắc chạy lúc [now] (trễ tối đa 3 giờ); không phải lúc -> null
  DateTime? dueNow(DateTime now) {
    if (!on) return null;
    final today = DateTime(now.year, now.month, now.day);
    final m = now.hour * 60 + now.minute;
    if (m < at - 10 || m > at + 180) return null;
    final pd = planDate;
    if (pd != null) return remindDate == today ? pd : null;
    return prevDay ? today.add(const Duration(days: 1)) : today;
  }
}

Future<void> scheduleEveningReminder() async {
  final p = await SharedPreferences.getInstance();
  final plan = RemindPlan.read(p);
  final now = DateTime.now();
  final nx = plan.next(now);
  DateTime when;
  if (nx != null) {
    // chạy sớm 2 phút cho kịp; dueNow vẫn nhận (±10 phút)
    when = nx.$1.subtract(const Duration(minutes: 2));
  } else if (plan.on && plan.planDate != null) {
    // đã nhắc buổi hẹn: thức dậy sau buổi đạp để quay về nhắc hằng ngày
    when = plan.planDate!.add(Duration(minutes: plan.rideTo + 1));
  } else {
    await Workmanager().cancelByUniqueName(_task);
    return;
  }
  var delay = when.difference(now);
  if (delay.isNegative) delay = Duration.zero;
  await Workmanager().registerOneOffTask(
    _task,
    _task,
    initialDelay: delay,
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
  final plan = RemindPlan.read(p);
  final rideDay = plan.dueNow(now);
  if (rideDay == null) return;
  final key = dayKey(now);
  if (p.getString('fcNotified') == key) return; // mỗi ngày một lần
  final pref = RidePref(plan.rideFrom, plan.rideTo);
  RidePref.current = pref;
  // vị trí: nơi xem dự báo gần nhất (chạy nền không lấy GPS)
  final old = await cachedForecast();
  if (old == null) return;
  final fc = await loadForecast(old.lat, old.lng);
  if (fc == null) return;
  final day = fc.days.where((d) => dayKey(d.date) == dayKey(rideDay));
  if (day.isEmpty) return;
  final (title, body) = planMessage(fc, day.first, pref);
  final n = await _plugin();
  await n.show(
    id: 7301,
    title: title,
    body: body,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        _channel.channelId,
        _channel.channelName,
        channelDescription: _channel.channelDescription,
        styleInformation: BigTextStyleInformation(body),
      ),
    ),
  );
  await p.setString('fcNotified', key);
}
