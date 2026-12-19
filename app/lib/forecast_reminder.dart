import 'dart:ui';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'forecast.dart';

/// Nhắc theo giờ người dùng chọn: thông báo bật lên có chuông + đọc to bằng giọng tiếng Việt.
/// Chạy nền bằng WorkManager (app đã tắt hẳn vẫn chạy; máy tiết kiệm pin có thể trễ ít phút);
/// trễ quá 3 giờ thì bỏ.
const _task = 'du_bao_toi';
// kênh mới, mức cao: bật lên giữa màn hình, có chuông (kênh cũ 'du_bao' chỉ hiện im lặng trên thanh)
const _chId = 'du_bao_2', _chName = 'Dự báo đạp xe';
const _chDesc = 'Nhắc thời tiết trước giờ đạp xe';

@pragma('vm:entry-point')
void forecastDispatcher() {
  Workmanager().executeTask((task, input) async {
    DartPluginRegistrant.ensureInitialized();
    try {
      await runEveningReminder();
    } catch (_) {}
    try {
      // bỏ qua lần nhắc vừa chạy (tránh hẹn lại ngay lập tức nếu chạy sớm vài phút)
      await scheduleEveningReminder(
        after: DateTime.now().add(const Duration(minutes: 15)),
      );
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

Future<void> scheduleEveningReminder({DateTime? after}) async {
  final p = await SharedPreferences.getInstance();
  final plan = RemindPlan.read(p);
  final now = DateTime.now();
  final nx = plan.next(after ?? now);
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

/// Hiện thông báo (bật lên, có chuông) và đọc to (nếu bật giọng đọc)
Future<void> _notify(SharedPreferences p, String title, String body) async {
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
  if (p.getBool('fcVoice') ?? true) {
    try {
      final tts = FlutterTts();
      await tts.setLanguage('vi-VN');
      await tts.setSpeechRate(p.getDouble('voiceRate') ?? 0.5);
      await tts.setVolume(1.0);
      await tts.awaitSpeakCompletion(true);
      // chờ chuông thông báo kêu xong rồi mới đọc
      await Future.delayed(const Duration(milliseconds: 1500));
      await tts.speak(toSpeech('$title. $body'));
    } catch (_) {}
  }
}

/// Báo cho buổi đạp ngày [rideDay]: tải dự báo (lỗi mạng thì dùng bản lưu) -> thông báo + đọc.
/// Trả lời kết quả (để ghi nhật ký / hiện cho người dùng).
Future<String> _remind(
  SharedPreferences p,
  DateTime rideDay,
  RidePref pref,
) async {
  RidePref.current = pref;
  // vị trí: nơi xem dự báo gần nhất (chạy nền không lấy GPS)
  final old = await cachedForecast();
  if (old == null) return 'chưa có dự báo – hãy mở màn Dự báo một lần';
  final fc = await loadForecast(old.lat, old.lng);
  if (fc == null) return 'không tải được dự báo';
  final day = fc.days.where((d) => dayKey(d.date) == dayKey(rideDay));
  if (day.isEmpty) return 'dự báo chưa có ngày ${dayShort(rideDay)}';
  final (title, body) = planMessage(fc, day.first, pref);
  await _notify(p, title, body);
  final net = fc.fetched.isAfter(
    DateTime.now().subtract(const Duration(minutes: 5)),
  );
  return 'đã báo buổi đạp ${dayShort(rideDay)}${net ? '' : ' (mất mạng, dùng dự báo cũ)'}';
}

/// Nút "Thử nhắc ngay": báo luôn cho buổi đạp [rideDay]
Future<String> testReminder(DateTime rideDay, RidePref pref) async {
  final p = await SharedPreferences.getInstance();
  await askNotificationPermission();
  final r = await _remind(p, rideDay, pref);
  await _log(p, 'thử: $r');
  return r;
}

Future<void> runEveningReminder() async {
  final now = DateTime.now();
  final p = await SharedPreferences.getInstance();
  final plan = RemindPlan.read(p);
  final rideDay = plan.dueNow(now);
  if (rideDay == null) {
    if (plan.on && plan.planDate == null)
      await _log(p, 'chạy nền nhưng chưa tới giờ nhắc');
    return;
  }
  // mỗi giờ nhắc chỉ báo một lần (đổi giờ nhắc để thử lại trong ngày vẫn được)
  final key = '${dayKey(now)} ${plan.at}';
  if (p.getString('fcNotified') == key) return;
  final r = await _remind(p, rideDay, RidePref(plan.rideFrom, plan.rideTo));
  await _log(p, r);
  if (r.startsWith('đã báo')) await p.setString('fcNotified', key);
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
