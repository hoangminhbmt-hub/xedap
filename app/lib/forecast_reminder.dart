import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:workmanager/workmanager.dart';

import 'fc_place.dart';
import 'forecast.dart';
import 'reminders.dart';

/// Lời nhắc dự báo đạp xe (danh sách trong Cài đặt / bảng Lên lịch đạp):
/// - 🔔 Nhắc: WorkManager chạy nền (app tắt hẳn vẫn chạy, có thể trễ ít phút) -> tải dự báo,
///   thông báo bật lên có chuông + đọc to.
/// - ⏰ Báo thức: hẹn giờ chính xác của Android (AlarmManager) -> chuông báo thức kêu liên tục,
///   sáng màn hình khi khoá, nút Tắt / Báo lại 5 phút. Nội dung dự báo được làm mới ~1 giờ trước.
const _task = 'du_bao_toi';
const _chId = 'du_bao_2', _chName = 'Dự báo đạp xe';
const _chDesc = 'Nhắc thời tiết trước giờ đạp xe';
const _alarmCh = 'bao_thuc_dap_xe';
const alarmBaseId = 8100, snoozeId = 8199, _maxAlarms = 20;

@pragma('vm:entry-point')
void forecastDispatcher() {
  Workmanager().executeTask((task, input) async {
    DartPluginRegistrant.ensureInitialized();
    try {
      await runDueReminders();
    } catch (_) {}
    try {
      await scheduleEveningReminder();
    } catch (_) {}
    return true;
  });
}

/// Gọi lúc mở app: khởi động WorkManager, hẹn lại nhắc và báo thức
Future<void> initForecastReminder() async {
  try {
    await Workmanager().initialize(forecastDispatcher);
    await scheduleEveningReminder();
  } catch (_) {}
}

// ---------------------------------------------------------------- đọc lịch từ máy

/// Nơi đi xa đang chọn trên màn Dự báo (null = vị trí điện thoại)
FcPlace? _chosenPlace(SharedPreferences p) {
  final s = p.getString('fcPlace');
  if (s == null) return null;
  try {
    return FcPlace.fromJson(jsonDecode(s) as Map<String, dynamic>);
  } catch (_) {
    return null;
  }
}

/// Dự báo đã lưu, chỉ khi đúng nơi đang chọn (cách < 5 km)
Future<Forecast?> _cachedFor(FcPlace? pl) async {
  final fc = await cachedForecast();
  if (fc == null || pl == null) return fc;
  return (fc.lat - pl.lat).abs() < 0.05 && (fc.lng - pl.lng).abs() < 0.05
      ? fc
      : null;
}

class _Plan {
  final RideSchedule ride;
  final List<Reminder> list;
  const _Plan(this.ride, this.list);

  static _Plan read(SharedPreferences p, DateTime now) {
    // chấm cho đạp xe hay đi bộ (chọn trên màn Dự báo)
    RidePref.sport =
        Sport.values[(p.getInt('fcSport') ??
                ((p.getInt('mode') ?? 0) == 2 ? 1 : 0))
            .clamp(0, 1)];
    final raw = p.getString('fcReminders');
    final list = raw != null
        ? Reminder.decode(raw)
        : (p.getBool('fcNotify') ?? true)
        ? [Reminder(at: p.getInt('fcAt') ?? 1200)]
        : <Reminder>[];
    return _Plan(
      RideSchedule.of(
        p.getString('planDate'),
        p.getInt('rideFrom') ?? 270,
        p.getInt('rideTo') ?? 420,
        now,
      ),
      [
        for (final r in list)
          if (!r.expired(now)) r,
      ],
    );
  }
}

// ---------------------------------------------------------------- hẹn giờ

/// Hẹn lại tất cả: báo thức (giờ chính xác) + lần chạy nền tới của WorkManager
Future<void> scheduleEveningReminder() async {
  final p = await SharedPreferences.getInstance();
  final now = DateTime.now();
  final plan = _Plan.read(p, now);
  await _scheduleAlarms(p, plan, now);
  final when = nextRunTime(plan.list, now);
  if (when == null) {
    await Workmanager().cancelByUniqueName(_task);
    return;
  }
  await Workmanager().registerOneOffTask(
    _task,
    _task,
    initialDelay: when.difference(now),
    existingWorkPolicy: ExistingWorkPolicy.replace,
    constraints: Constraints(networkType: NetworkType.connected),
  );
}

tz.TZDateTime _tz(DateTime t) => tz.TZDateTime.from(t.toUtc(), tz.UTC);

/// Báo thức: nội dung lấy từ dự báo đã lưu (WorkManager làm mới ~1 giờ trước)
Future<void> _scheduleAlarms(
  SharedPreferences p,
  _Plan plan,
  DateTime now,
) async {
  final n = await _plugin();
  for (var i = 0; i < _maxAlarms; i++) {
    await n.cancel(id: alarmBaseId + i);
  }
  final pl = _chosenPlace(p);
  final fc = await _cachedFor(pl);
  RidePref.current = plan.ride.pref;
  var i = 0;
  for (final r in plan.list) {
    if (!r.alarm || i >= _maxAlarms) continue;
    final t = r.nextTime(now);
    if (t == null) continue;
    final (title, body) = _alarmText(fc, plan.ride, t, place: pl?.short);
    try {
      await n.zonedSchedule(
        id: alarmBaseId + i,
        title: title,
        body: body,
        scheduledDate: _tz(t),
        notificationDetails: _alarmDetails(body),
        androidScheduleMode: AndroidScheduleMode.alarmClock,
        matchDateTimeComponents: r.date == null
            ? DateTimeComponents.time
            : null,
        payload: jsonEncode({'alarm': true, 't': title, 'b': body}),
      );
    } catch (_) {}
    i++;
  }
}

(String, String) _alarmText(
  Forecast? fc,
  RideSchedule ride,
  DateTime at, {
  String? place,
}) {
  final day = ride.rideAfter(at);
  final v = RidePref.sport.verb;
  final title = '⏰ Dậy ${RidePref.sport.noun} – ${ride.pref.text}';
  if (day == null) return (title, 'Không có buổi $v nào sau giờ này.');
  final head =
      '${place == null ? '' : '$place · '}${dayShort(day)}, ${ride.pref.text}';
  final d = fc?.days.where((x) => dayKey(x.date) == dayKey(day));
  if (fc == null || d == null || d.isEmpty) {
    return (title, 'Buổi $v $head. Chưa có dự báo cho ngày này.');
  }
  final (_, body) = planMessage(fc, d.first, ride.pref);
  return (title, '$head: $body');
}

NotificationDetails _alarmDetails(String body) => NotificationDetails(
  android: AndroidNotificationDetails(
    _alarmCh,
    'Báo thức đạp xe',
    channelDescription: 'Báo thức gọi dậy đạp xe, kèm dự báo',
    importance: Importance.max,
    priority: Priority.max,
    category: AndroidNotificationCategory.alarm,
    fullScreenIntent: true,
    audioAttributesUsage: AudioAttributesUsage.alarm,
    sound: const UriAndroidNotificationSound(
      'content://settings/system/alarm_alert',
    ),
    playSound: true,
    enableVibration: true,
    autoCancel: false,
    ongoing: true,
    timeoutAfter: 10 * 60 * 1000, // kêu tối đa 10 phút
    additionalFlags: Int32List.fromList([
      4,
    ]), // FLAG_INSISTENT: chuông kêu lặp đến khi tắt
    styleInformation: BigTextStyleInformation(body),
    actions: const [
      AndroidNotificationAction('tat', 'Tắt', showsUserInterface: true),
      AndroidNotificationAction('bao_lai', 'Báo lại 5 phút'),
    ],
  ),
);

/// Báo lại sau 5 phút (dùng cả trong nền khi bấm nút trên thông báo)
Future<void> snoozeAlarm(String title, String body) async {
  final n = await _plugin();
  await n.zonedSchedule(
    id: snoozeId,
    title: title,
    body: body,
    scheduledDate: _tz(DateTime.now().add(const Duration(minutes: 5))),
    notificationDetails: _alarmDetails(body),
    androidScheduleMode: AndroidScheduleMode.alarmClock,
    payload: jsonEncode({'alarm': true, 't': title, 'b': body}),
  );
}

Future<void> stopAlarm(int? id) async {
  final n = await _plugin();
  if (id != null) await n.cancel(id: id);
}

/// Bấm "Báo lại 5 phút" khi app đang tắt: Android chạy hàm này trong nền
@pragma('vm:entry-point')
void alarmActionBackground(NotificationResponse r) async {
  DartPluginRegistrant.ensureInitialized();
  if (r.actionId != 'bao_lai') return;
  try {
    final j = jsonDecode(r.payload ?? '{}') as Map<String, dynamic>;
    if (r.id != null) await (await _plugin()).cancel(id: r.id!);
    await snoozeAlarm(
      j['t'] as String? ?? 'Dậy tập thể dục',
      j['b'] as String? ?? '',
    );
  } catch (_) {}
}

// ---------------------------------------------------------------- thông báo

FlutterLocalNotificationsPlugin? _n;

/// Khởi tạo gói thông báo một lần; [onTap] (chỉ app đang mở) nhận bấm thông báo / nút Tắt
Future<FlutterLocalNotificationsPlugin> _plugin({
  void Function(NotificationResponse)? onTap,
}) async {
  if (_n != null && onTap == null) return _n!;
  final n = FlutterLocalNotificationsPlugin();
  await n.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    ),
    onDidReceiveNotificationResponse: onTap,
    onDidReceiveBackgroundNotificationResponse: alarmActionBackground,
  );
  return _n = n;
}

/// Gọi trong main(): nhận bấm báo thức; trả về báo thức đã mở app (nếu có)
Future<NotificationResponse?> initAlarmHandling(
  void Function(NotificationResponse) onTap,
) async {
  try {
    final n = await _plugin(onTap: onTap);
    final d = await n.getNotificationAppLaunchDetails();
    return d?.didNotificationLaunchApp == true ? d!.notificationResponse : null;
  } catch (_) {
    return null;
  }
}

/// Xin quyền thông báo (Android 13+), báo thức chính xác và hiện toàn màn hình
Future<void> askNotificationPermission({bool alarm = false}) async {
  try {
    final a = (await _plugin())
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await a?.requestNotificationsPermission();
    if (alarm) {
      if (await a?.canScheduleExactNotifications() == false) {
        await a?.requestExactAlarmsPermission();
      }
      await a?.requestFullScreenIntentPermission();
    }
  } catch (_) {}
}

/// Ghi "Lần nhắc gần nhất" để người dùng (và người sửa app) biết nhắc có chạy không
Future<void> _log(SharedPreferences p, String what) async {
  final n = DateTime.now();
  await p.setString(
    'fcLog',
    '${n.hour}:${two(n.minute)} ${n.day}/${n.month} – $what',
  );
}

/// Dòng "Lần nhắc gần nhất: ..." (null = chưa lần nào)
Future<String?> lastReminderLog() async =>
    (await SharedPreferences.getInstance()).getString('fcLog');

/// Đọc to bằng giọng tiếng Việt (nếu bật)
Future<void> speakForecast(String text) async {
  final p = await SharedPreferences.getInstance();
  if (!(p.getBool('fcVoice') ?? true)) return;
  try {
    final tts = FlutterTts();
    await tts.setLanguage('vi-VN');
    await tts.setSpeechRate(p.getDouble('voiceRate') ?? 0.5);
    await tts.setVolume(1.0);
    await tts.awaitSpeakCompletion(true);
    await tts.speak(toSpeech(text));
  } catch (_) {}
}

/// Hiện thông báo (bật lên, có chuông) và đọc to
Future<void> _notify(String title, String body) async {
  final n = await _plugin();
  await n.show(
    id: 7301,
    title: title,
    body: body,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        _chId,
        _chName,
        channelDescription: _chDesc,
        importance: Importance.high,
        priority: Priority.high,
        styleInformation: BigTextStyleInformation(body),
      ),
    ),
  );
  await Future.delayed(const Duration(milliseconds: 1500)); // chờ chuông xong
  await speakForecast('$title. $body');
}

/// Báo cho buổi đạp ngày [rideDay]: tải dự báo (lỗi mạng thì dùng bản lưu) -> thông báo + đọc
Future<String> _remind(DateTime rideDay, RidePref pref) async {
  RidePref.current = pref;
  // vị trí: nơi đi xa đang chọn; không thì nơi xem dự báo gần nhất (chạy nền không lấy GPS)
  final pl = _chosenPlace(await SharedPreferences.getInstance());
  final old = await cachedForecast();
  final at = pl != null
      ? (pl.lat, pl.lng)
      : old == null
      ? null
      : (old.lat, old.lng);
  if (at == null) return 'chưa có dự báo – hãy mở màn Dự báo một lần';
  var fc = await loadForecast(at.$1, at.$2, useCache: false);
  fc ??= await _cachedFor(pl);
  if (fc == null) return 'không tải được dự báo';
  final day = fc.days.where((d) => dayKey(d.date) == dayKey(rideDay));
  if (day.isEmpty) return 'dự báo chưa có ngày ${dayShort(rideDay)}';
  final (title, body) = planMessage(fc, day.first, pref, place: pl?.short);
  await _notify(title, body);
  final net = fc.fetched.isAfter(
    DateTime.now().subtract(const Duration(minutes: 5)),
  );
  return 'đã báo buổi ${RidePref.sport.verb} ${dayShort(rideDay)}'
      '${pl == null ? '' : ' (${pl.short})'}${net ? '' : ' (mất mạng, dùng dự báo cũ)'}';
}

/// Nút "Thử nhắc ngay": báo luôn cho buổi đạp [rideDay]
Future<String> testReminder(DateTime rideDay, RidePref pref) async {
  final p = await SharedPreferences.getInstance();
  await askNotificationPermission();
  final r = await _remind(rideDay, pref);
  await _log(p, 'thử: $r');
  return r;
}

/// Chạy nền: làm mới dự báo (cho báo thức) và báo các lời nhắc thường tới hạn
Future<void> runDueReminders() async {
  final now = DateTime.now();
  final p = await SharedPreferences.getInstance();
  final plan = _Plan.read(p, now);
  final fired = p.getStringList('fcFired') ?? [];
  var any = false;
  for (final r in plan.list) {
    if (r.alarm) continue;
    final t = r.dueAround(now);
    if (t == null) continue;
    final key = '${dayKey(t)} ${r.at}';
    if (fired.contains(key)) continue;
    final day = plan.ride.rideAfter(t);
    if (day == null) continue;
    any = true;
    final res = await _remind(day, plan.ride.pref);
    await _log(p, res);
    if (res.startsWith('đã báo')) {
      fired.add(key);
      while (fired.length > 30) {
        fired.removeAt(0);
      }
      await p.setStringList('fcFired', fired);
    }
  }
  if (!any) {
    // làm mới dự báo cho báo thức sắp tới
    final pl = _chosenPlace(p);
    final old = await cachedForecast();
    if (pl != null) {
      await loadForecast(pl.lat, pl.lng);
    } else if (old != null) {
      await loadForecast(old.lat, old.lng);
    }
    if (plan.list.any((r) => r.alarm))
      await _log(p, 'đã làm mới dự báo cho báo thức');
  }
}

/// Chữ hiển thị -> câu đọc tiếng Việt: "T6 25/12" -> "thứ Sáu ngày 25 tháng 12",
/// "4:30–7:00" -> "4 giờ 30 đến 7 giờ", "21–23°" -> "21 đến 23 độ", "gió Đ 10 km/h" -> "gió Đông 10 ki lô mét giờ"
String toSpeech(String s) {
  const wd = {
    'T2': 'thứ Hai',
    'T3': 'thứ Ba',
    'T4': 'thứ Tư',
    'T5': 'thứ Năm',
    'T6': 'thứ Sáu',
    'T7': 'thứ Bảy',
    'CN': 'Chủ nhật',
  };
  const dir = {
    'ĐB': 'Đông Bắc',
    'ĐN': 'Đông Nam',
    'TB': 'Tây Bắc',
    'TN': 'Tây Nam',
    'Đ': 'Đông',
    'T': 'Tây',
    'N': 'Nam',
    'B': 'Bắc',
  };
  var t = s;
  t = t.replaceAllMapped(
    RegExp(r'\b(T[2-7]|CN) (\d{1,2})/(\d{1,2})'),
    (m) => '${wd[m[1]]} ngày ${m[2]} tháng ${m[3]}',
  );
  t = t.replaceAllMapped(
    RegExp(r'gió (ĐB|ĐN|TB|TN|Đ|T|N|B) '),
    (m) => 'gió ${dir[m[1]]} ',
  );
  t = t.replaceAllMapped(
    RegExp(r'(\d{1,2}):(\d{2})'),
    (m) => m[2] == '00' ? '${m[1]} giờ' : '${m[1]} giờ ${int.parse(m[2]!)}',
  );
  t = t
      .replaceAll('–', ' đến ')
      .replaceAll('°', ' độ')
      .replaceAll('km/h', 'ki lô mét giờ')
      .replaceAll('%', ' phần trăm')
      .replaceAll('AQI', 'chỉ số bụi')
      .replaceAll('UV', 'tia cực tím')
      .replaceAll(' · ', ', ');
  return t.replaceAll(RegExp(r' {2,}'), ' ');
}
