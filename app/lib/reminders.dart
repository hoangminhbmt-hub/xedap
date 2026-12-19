import 'dart:convert';

import 'forecast.dart';

/// Một lời nhắc: ngày (null = mỗi ngày) + giờ + loại (nhắc thường / báo thức).
/// Lời nhắc báo cho buổi đạp gần nhất bắt đầu sau giờ nhắc.
class Reminder {
  final String? date; // "2026-12-27"; null = mỗi ngày
  final int at; // phút trong ngày
  final bool
  alarm; // true = báo thức (đúng giờ, chuông báo thức, kêu đến khi tắt)
  const Reminder({this.date, required this.at, this.alarm = false});

  Reminder copyWith({
    String? date,
    bool clearDate = false,
    int? at,
    bool? alarm,
  }) => Reminder(
    date: clearDate ? null : (date ?? this.date),
    at: at ?? this.at,
    alarm: alarm ?? this.alarm,
  );

  Map<String, dynamic> toJson() => {'d': date, 'a': at, 'k': alarm};
  factory Reminder.fromJson(Map<String, dynamic> j) => Reminder(
    date: j['d'] as String?,
    at: j['a'] as int,
    alarm: j['k'] as bool? ?? false,
  );

  static List<Reminder> decode(String? s) {
    if (s == null || s.isEmpty) return [];
    try {
      return [
        for (final e in jsonDecode(s) as List)
          Reminder.fromJson(e as Map<String, dynamic>),
      ];
    } catch (_) {
      return [];
    }
  }

  static String encode(List<Reminder> l) =>
      jsonEncode([for (final r in l) r.toJson()]);

  DateTime _on(DateTime day) =>
      DateTime(day.year, day.month, day.day).add(Duration(minutes: at));

  /// Lần kêu tới, sau [now]; ngày cụ thể đã qua -> null
  DateTime? nextTime(DateTime now) {
    final d = parseDay(date);
    if (d != null) {
      final t = _on(d);
      return t.isAfter(now) ? t : null;
    }
    final t = _on(now);
    return t.isAfter(now) ? t : _on(now.add(const Duration(days: 1)));
  }

  /// Lần kêu vừa tới hạn quanh [now] (sớm 10 phút .. trễ 3 giờ); không có -> null
  DateTime? dueAround(DateTime now) {
    bool near(DateTime t) =>
        !now.isBefore(t.subtract(const Duration(minutes: 10))) &&
        !now.isAfter(t.add(const Duration(hours: 3)));
    final d = parseDay(date);
    if (d != null) {
      final t = _on(d);
      return near(t) ? t : null;
    }
    for (final day in [now, now.subtract(const Duration(days: 1))]) {
      final t = _on(day);
      if (near(t)) return t;
    }
    return null;
  }

  /// Ngày cụ thể đã qua hẳn (xoá được)
  bool expired(DateTime now) {
    final d = parseDay(date);
    return d != null && now.isAfter(_on(d).add(const Duration(hours: 3)));
  }
}

/// Lần chạy nền tới (WorkManager) sau [now]:
/// - 🔔 nhắc: đúng giờ nhắc (không chạy sớm, nên chạy xong là lần sau đã sang ngày khác –
///   không lặp, và lời nhắc đặt sát giờ, chỉ vài phút nữa, vẫn được hẹn);
/// - ⏰ báo thức: 60 phút trước, để làm mới dự báo (đã qua mốc đó thì thôi – báo thức vẫn kêu
///   bằng hẹn giờ chính xác của Android).
DateTime? nextRunTime(List<Reminder> list, DateTime now) {
  DateTime? best;
  for (final r in list) {
    var t = r.nextTime(now);
    if (t == null) continue;
    var run = r.alarm ? t.subtract(const Duration(minutes: 60)) : t;
    if (!run.isAfter(now)) {
      // đã trong giờ trước báo thức: hẹn làm mới cho lần báo thức sau (mỗi ngày)
      t = r.nextTime(t);
      if (t == null) continue;
      run = t.subtract(const Duration(minutes: 60));
    }
    if (best == null || run.isBefore(best)) best = run;
  }
  return best;
}

/// Lịch đạp: ngày đạp (null = hằng ngày) + giờ đạp
class RideSchedule {
  final DateTime? planDate;
  final int from, to;
  const RideSchedule(this.planDate, this.from, this.to);

  /// Buổi hẹn đã qua thì coi như hằng ngày
  factory RideSchedule.of(String? planDate, int from, int to, DateTime now) {
    var pd = parseDay(planDate);
    if (pd != null && now.isAfter(pd.add(Duration(minutes: to)))) pd = null;
    return RideSchedule(pd, from, to);
  }

  RidePref get pref => RidePref(from, to);

  /// Buổi đạp đầu tiên bắt đầu sau [t] (ngày của buổi đó); không còn buổi nào -> null
  DateTime? rideAfter(DateTime t) {
    DateTime start(DateTime d) =>
        DateTime(d.year, d.month, d.day).add(Duration(minutes: from));
    final pd = planDate;
    if (pd != null) return start(pd).isAfter(t) ? pd : null;
    final today = DateTime(t.year, t.month, t.day);
    return start(today).isAfter(t) ? today : today.add(const Duration(days: 1));
  }
}

/// "Mỗi ngày", "Hôm nay", "Ngày mai", "T7 27/12"
String reminderDay(Reminder r, DateTime now) {
  final d = parseDay(r.date);
  if (d == null) return 'Mỗi ngày';
  final today = DateTime(now.year, now.month, now.day);
  final diff = d.difference(today).inDays;
  return diff == 0
      ? 'Hôm nay'
      : diff == 1
      ? 'Ngày mai'
      : dayShort(d);
}
