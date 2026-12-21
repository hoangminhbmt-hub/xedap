import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'weather.dart';

/// Dự báo đạp xe: thời tiết theo giờ tới 16 ngày (Open-Meteo), chất lượng không khí 5 ngày,
/// chấm điểm từng giờ (0–10) và chọn khung giờ tốt nhất mỗi ngày.

class HourFc {
  final DateTime t;
  final double temp, feels, rain, wind, gust, uv;
  final int pop, code, windDir; // pop: khả năng mưa (%)
  final int? aqi;
  final bool light; // trời sáng (từ rạng đông tới chạng vạng)
  const HourFc({
    required this.t,
    required this.temp,
    required this.feels,
    required this.rain,
    required this.wind,
    required this.gust,
    required this.uv,
    required this.pop,
    required this.code,
    required this.windDir,
    this.aqi,
    required this.light,
  });

  double get score => hourScore(this);
}

/// Khung giờ nên đạp: [from] tới [to] (giờ tròn), điểm = giờ kém nhất trong khung
class RideWindow {
  final DateTime from, to;
  final double score;
  final List<HourFc> hours;
  const RideWindow(this.from, this.to, this.score, this.hours);
}

class DayFc {
  final DateTime date, sunrise, sunset;
  final double tMin, tMax, rainSum;
  final int popMax, code;
  final List<HourFc> hours; // các giờ có dữ liệu của ngày (0..23)
  const DayFc({
    required this.date,
    required this.sunrise,
    required this.sunset,
    required this.tMin,
    required this.tMax,
    required this.rainSum,
    required this.popMax,
    required this.code,
    required this.hours,
  });
}

class Forecast {
  final DateTime fetched;
  final double lat, lng;
  final List<DayFc> days;
  const Forecast(this.fetched, this.lat, this.lng, this.days);
}

// ---------------------------------------------------------------- chấm điểm

/// Chấm cho đạp xe hay đi bộ (đặt theo lựa chọn trên màn Dự báo / chạy nền)
enum Sport { bike, walk }

extension SportX on Sport {
  /// "đạp" / "đi bộ" – ghép câu: "giờ đạp", "buổi đi bộ"
  String get verb => this == Sport.walk ? 'đi bộ' : 'đạp';

  /// "đạp xe" / "đi bộ"
  String get noun => this == Sport.walk ? 'đi bộ' : 'đạp xe';
}

// Mức trừ điểm theo môn: đi bộ ít bị gió ảnh hưởng, nhưng ở ngoài nắng lâu hơn (nóng, UV trừ nặng hơn)
bool get _walk => RidePref.sport == Sport.walk;

double _heatPen(HourFc h) => _walk
    ? (h.feels > 30 ? min(6.0, (h.feels - 30) * 1.0) : 0)
    : (h.feels > 31 ? min(5.0, (h.feels - 31) * 0.8) : 0);

double _coldPen(HourFc h) => _walk
    ? (h.temp < 15 ? min(3.0, (15 - h.temp) * 0.5) : 0)
    : (h.temp < 17 ? min(3.0, (17 - h.temp) * 0.5) : 0);

double _windPen(HourFc h) => _walk
    ? (h.wind > 35 ? min(2.0, (h.wind - 35) * 0.15) : 0) + (h.gust > 55 ? 1 : 0)
    : (h.wind > 22 ? min(3.0, (h.wind - 22) * 0.2) : 0) +
          (h.gust > 40 ? 1.5 : 0);

double _uvPen(HourFc h) => h.uv >= 8
    ? (_walk ? 3 : 2)
    : h.uv >= 6
    ? (_walk ? 1.5 : 1)
    : 0;

/// Điểm đạp xe / đi bộ một giờ (0–10): trừ dần theo mưa, nóng, lạnh, gió, UV, bụi, dông, trời tối.
double hourScore(HourFc h) {
  var s = 10.0;
  // Mưa: lấy mức nặng hơn giữa lượng mưa và khả năng mưa
  final rainPen = h.rain >= 1
      ? 7.0
      : h.rain >= 0.3
      ? 4.5
      : h.rain >= 0.1
      ? 2.5
      : 0.0;
  final popPen = h.pop >= 70
      ? 4.0
      : h.pop >= 50
      ? 2.5
      : h.pop >= 30
      ? 1.2
      : h.pop >= 15
      ? 0.4
      : 0.0;
  s -= max(rainPen, popPen);
  if (h.code >= 95) s -= 6; // dông
  s -= _heatPen(h) + _coldPen(h) + _windPen(h) + _uvPen(h);
  final q = h.aqi;
  if (q != null) {
    if (q > 150) {
      s -= 3;
    } else if (q > 100) {
      s -= 1.5;
    }
  }
  // trời tối: vẫn đạp được nếu có đèn, nhưng kém an toàn hơn.
  // Trong giờ đạp quen của người dùng thì không trừ (họ quen đạp sớm, chỉ nhắc bật đèn).
  if (!h.light && !RidePref.current.covers(h.t)) s -= 2.5;
  return s.clamp(0, 10).toDouble();
}

enum Level { great, good, ok, bad }

Level levelOf(double score) => score >= 8
    ? Level.great
    : score >= 6.5
    ? Level.good
    : score >= 5
    ? Level.ok
    : Level.bad;

String levelText(Level l) => switch (l) {
  Level.great => 'Rất tốt',
  Level.good => 'Tốt',
  Level.ok => 'Được',
  Level.bad => 'Nên tránh',
};

/// Lý do chính khiến giờ này kém (để ghi "Mưa cả ngày", "Nắng nóng"...)
String? mainProblem(HourFc h) {
  final p = <(double, String)>[
    (
      max(
        h.rain >= 1
            ? 7.0
            : h.rain >= 0.3
            ? 4.5
            : h.rain >= 0.1
            ? 2.5
            : 0.0,
        h.pop >= 70
            ? 4.0
            : h.pop >= 50
            ? 2.5
            : h.pop >= 30
            ? 1.2
            : 0.0,
      ),
      'mưa',
    ),
    (h.code >= 95 ? 6 : 0, 'dông'),
    (_heatPen(h), 'nắng nóng'),
    (_coldPen(h), 'lạnh'),
    (_windPen(h), 'gió mạnh'),
    (_uvPen(h), 'UV cao'),
    ((h.aqi ?? 0) > 100 ? 2 : 0, 'bụi mịn'),
  ]..sort((a, b) => b.$1.compareTo(a.$1));
  return p.first.$1 >= 1 ? p.first.$2 : null;
}

/// Giờ đạp quen (phút trong ngày)
class RidePref {
  final int fromMin, toMin;
  const RidePref(this.fromMin, this.toMin);

  /// Giờ đạp đang dùng để chấm điểm (đặt từ Cài đặt khi mở app / đổi giờ / chạy nền)
  static RidePref current = const RidePref(270, 420);

  /// Đang chấm cho đạp xe hay đi bộ
  static Sport sport = Sport.bike;

  /// Giờ [t] (khung t..t+1h) có chạm khoảng giờ đạp không
  bool covers(DateTime t) {
    final a = t.hour * 60 + t.minute;
    return a < toMin && a + 60 > fromMin;
  }

  String get text => '${fmtMin(fromMin)}–${fmtMin(toMin)}';
}

/// 270 -> "4:30"
String fmtMin(int m) => '${m ~/ 60}:${two(m % 60)}';

/// Khung giờ tốt nhất trong ngày: 2 giờ liền nhau (kéo dài tới 3 giờ nếu giờ sau cũng tốt),
/// bắt đầu từ 4h tới 19h; khung trùng giờ đạp quen được cộng thêm 1 điểm khi so.
/// [after]: bỏ các giờ đã qua (hôm nay).
/// Đúng khung giờ đạp quen của ngày [d] (điểm = giờ kém nhất); thiếu dữ liệu -> null
RideWindow? prefWindow(DayFc d, RidePref pref) {
  if (pref.toMin <= pref.fromMin) return null;
  final byHour = {for (final h in d.hours) h.t.hour: h};
  final day0 = DateTime(d.date.year, d.date.month, d.date.day);
  final hs = <HourFc>[];
  for (var hr = pref.fromMin ~/ 60; hr * 60 < pref.toMin; hr++) {
    final h = byHour[hr];
    if (h == null) return null;
    hs.add(h);
  }
  if (hs.isEmpty) return null;
  return RideWindow(
    day0.add(Duration(minutes: pref.fromMin)),
    day0.add(Duration(minutes: pref.toMin)),
    hs.map((h) => h.score).reduce(min),
    hs,
  );
}

RideWindow? bestWindow(DayFc d, RidePref pref, {DateTime? after}) {
  final byHour = {for (final h in d.hours) h.t.hour: h};
  // Đúng giờ đạp quen mà trời tốt thì đề xuất luôn khung đó
  final pw = prefWindow(d, pref);
  if (pw != null &&
      pw.score >= 6.5 &&
      (after == null || !pw.from.isBefore(after))) {
    return pw;
  }
  RideWindow? best;
  var bestKey = -1.0;
  for (var s = 4; s <= 19; s++) {
    final a = byHour[s], b = byHour[s + 1];
    if (a == null || b == null) continue;
    if (after != null && a.t.isBefore(after)) continue;
    final sc = min(a.score, b.score);
    final from = s * 60, to = (s + 2) * 60;
    final overlap = max(0, min(to, pref.toMin) - max(from, pref.fromMin));
    final key =
        sc +
        (overlap >= 60
            ? 1.0
            : overlap > 0
            ? 0.5
            : 0);
    if (key > bestKey + 1e-9) {
      bestKey = key;
      best = RideWindow(a.t, b.t.add(const Duration(hours: 1)), sc, [a, b]);
    }
  }
  if (best == null) return null;
  // kéo dài 1 giờ nếu giờ kế tiếp cũng tốt gần bằng
  final next = byHour[best.to.hour];
  if (next != null &&
      best.to.day == d.date.day &&
      next.score >= best.score - 0.5 &&
      best.to.hour <= 21) {
    best = RideWindow(
      best.from,
      best.to.add(const Duration(hours: 1)),
      min(best.score, next.score),
      [...best.hours, next],
    );
  }
  return best;
}

/// Lý do chung cả ngày (giờ sáng): "mưa cả ngày", "nắng nóng"...
String dayProblem(DayFc d) {
  final counts = <String, int>{};
  for (final h in d.hours) {
    if (!h.light) continue;
    final p = mainProblem(h);
    if (p != null) counts[p] = (counts[p] ?? 0) + 1;
  }
  if (counts.isEmpty) return 'thời tiết xấu';
  final top = counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
  return top == 'mưa' ? 'mưa nhiều' : top;
}

// ---------------------------------------------------------------- tải và đọc

const _cacheKey = 'forecast_cache';

/// Tải dự báo cho vị trí; lỗi mạng thì trả bản lưu lần trước (nếu có).
Future<Forecast?> loadForecast(
  double lat,
  double lng, {
  bool useCache = true,
}) async {
  final q = {
    'latitude': lat.toStringAsFixed(3),
    'longitude': lng.toStringAsFixed(3),
    'timezone': 'auto',
  };
  final wxF = getJson(
    Uri.https('api.open-meteo.com', '/v1/forecast', {
      ...q,
      'forecast_days': '16',
      'hourly':
          'temperature_2m,apparent_temperature,precipitation_probability,precipitation,'
          'weather_code,wind_speed_10m,wind_gusts_10m,wind_direction_10m,uv_index',
      'daily':
          'sunrise,sunset,temperature_2m_max,temperature_2m_min,precipitation_sum,'
          'precipitation_probability_max,weather_code',
    }),
  );
  final aqF = getJson(
    Uri.https('air-quality-api.open-meteo.com', '/v1/air-quality', {
      ...q,
      'forecast_days': '5',
      'hourly': 'us_aqi',
    }),
  );
  final wx = await wxF, aq = await aqF;
  final now = DateTime.now();
  if (wx != null) {
    final raw = {
      'at': now.toIso8601String(),
      'lat': lat,
      'lng': lng,
      'wx': wx,
      'aq': aq,
    };
    try {
      (await SharedPreferences.getInstance()).setString(
        _cacheKey,
        jsonEncode(raw),
      );
    } catch (_) {}
    return parseForecast(wx, aq, now, lat, lng);
  }
  return useCache ? cachedForecast() : null;
}

Future<Forecast?> cachedForecast() async {
  try {
    final s = (await SharedPreferences.getInstance()).getString(_cacheKey);
    if (s == null) return null;
    final j = jsonDecode(s) as Map<String, dynamic>;
    return parseForecast(
      j['wx'] as Map<String, dynamic>,
      j['aq'] as Map<String, dynamic>?,
      DateTime.parse(j['at'] as String),
      (j['lat'] as num).toDouble(),
      (j['lng'] as num).toDouble(),
    );
  } catch (_) {
    return null;
  }
}

/// Đọc JSON Open-Meteo (giờ địa phương vì timezone=auto)
Forecast? parseForecast(
  Map<String, dynamic> wx,
  Map<String, dynamic>? aq,
  DateTime fetched,
  double lat,
  double lng,
) {
  final h = wx['hourly'] as Map<String, dynamic>?,
      dl = wx['daily'] as Map<String, dynamic>?;
  if (h == null || dl == null) return null;
  List<double?> col(Map<String, dynamic> m, String k) => [
    for (final v in (m[k] as List?) ?? const []) (v as num?)?.toDouble(),
  ];
  final times = (h['time'] as List).cast<String>().map(DateTime.parse).toList();
  final temp = col(h, 'temperature_2m'), feels = col(h, 'apparent_temperature');
  final pop = col(h, 'precipitation_probability'),
      rain = col(h, 'precipitation');
  final code = col(h, 'weather_code'), ws = col(h, 'wind_speed_10m');
  final gust = col(h, 'wind_gusts_10m'),
      wd = col(h, 'wind_direction_10m'),
      uv = col(h, 'uv_index');
  double? at(List<double?> c, int i) => i < c.length ? c[i] : null;

  final aqi = <DateTime, int>{};
  final ah = aq?['hourly'] as Map<String, dynamic>?;
  if (ah != null) {
    final at2 = (ah['time'] as List)
        .cast<String>()
        .map(DateTime.parse)
        .toList();
    final av = col(ah, 'us_aqi');
    for (var i = 0; i < at2.length && i < av.length; i++) {
      final v = av[i];
      if (v != null) aqi[at2[i]] = v.round();
    }
  }

  final dDates = (dl['time'] as List)
      .cast<String>()
      .map(DateTime.parse)
      .toList();
  final rise = (dl['sunrise'] as List)
      .cast<String>()
      .map(DateTime.parse)
      .toList();
  final set = (dl['sunset'] as List)
      .cast<String>()
      .map(DateTime.parse)
      .toList();
  final tMax = col(dl, 'temperature_2m_max'),
      tMin = col(dl, 'temperature_2m_min');
  final rSum = col(dl, 'precipitation_sum'),
      pMax = col(dl, 'precipitation_probability_max');
  final dCode = col(dl, 'weather_code');

  final days = <DayFc>[];
  for (var k = 0; k < dDates.length; k++) {
    final d = dDates[k];
    final r = rise[k], s = set[k];
    // trời sáng: từ 25 phút trước khi mặt trời mọc tới 20 phút sau khi lặn
    final dawn = r.subtract(const Duration(minutes: 25)),
        dusk = s.add(const Duration(minutes: 20));
    final hours = <HourFc>[];
    for (var i = 0; i < times.length; i++) {
      final t = times[i];
      if (t.year != d.year || t.month != d.month || t.day != d.day) continue;
      final te = at(temp, i);
      if (te == null) continue;
      final mid = t.add(const Duration(minutes: 30));
      hours.add(
        HourFc(
          t: t,
          temp: te,
          feels: at(feels, i) ?? te,
          rain: at(rain, i) ?? 0,
          wind: at(ws, i) ?? 0,
          gust: at(gust, i) ?? 0,
          uv: at(uv, i) ?? 0,
          pop: (at(pop, i) ?? 0).round(),
          code: (at(code, i) ?? 0).round(),
          windDir: (at(wd, i) ?? 0).round(),
          aqi: aqi[t],
          light: mid.isAfter(dawn) && mid.isBefore(dusk),
        ),
      );
    }
    if (hours.isEmpty) continue;
    days.add(
      DayFc(
        date: d,
        sunrise: r,
        sunset: s,
        tMin: at(tMin, k) ?? hours.map((e) => e.temp).reduce(min),
        tMax: at(tMax, k) ?? hours.map((e) => e.temp).reduce(max),
        rainSum: at(rSum, k) ?? 0,
        popMax: (at(pMax, k) ?? 0).round(),
        code: (at(dCode, k) ?? 0).round(),
        hours: hours,
      ),
    );
  }
  return days.isEmpty ? null : Forecast(fetched, lat, lng, days);
}

// ---------------------------------------------------------------- chữ hiển thị

const _wd = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

String two(int n) => n.toString().padLeft(2, '0');
String hm(DateTime t) => '${t.hour}:${two(t.minute)}';

/// "CN 20/12"
String dayShort(DateTime d) => '${_wd[d.weekday - 1]} ${d.day}/${d.month}';

/// "Sáng mai", "Chiều nay", "Sáng T3 22/12"
String windowTitle(RideWindow w, DateTime now) {
  final h = w.from.hour;
  final part = h < 11
      ? 'Sáng'
      : h < 14
      ? 'Trưa'
      : h < 18
      ? 'Chiều'
      : 'Tối';
  final today = DateTime(now.year, now.month, now.day);
  final d = DateTime(w.from.year, w.from.month, w.from.day);
  final diff = d.difference(today).inDays;
  return diff == 0
      ? '$part nay'
      : diff == 1
      ? '$part mai'
      : '$part ${dayShort(d)}';
}

/// "20–23° · gió Đ 9 km/h · mưa 5%"
String windowLine1(RideWindow w) {
  final ts = w.hours.map((e) => e.temp.round());
  final lo = ts.reduce(min), hi = ts.reduce(max);
  final wind = w.hours.map((e) => e.wind).reduce(max);
  final pop = w.hours.map((e) => e.pop).reduce(max);
  final dir = windDirText(w.hours.first.windDir);
  return '${lo == hi ? '$lo' : '$lo–$hi'}° · '
      '${wind < 2 ? 'lặng gió' : 'gió $dir ${wind.round()} km/h'} · mưa $pop%';
}

/// "UV thấp · AQI 25 tốt"
String windowLine2(RideWindow w, DayFc d) {
  final uv = w.hours.map((e) => e.uv).reduce(max);
  final uvT = uv < 3
      ? 'UV thấp'
      : uv < 6
      ? 'UV vừa'
      : uv < 8
      ? 'UV cao'
      : 'UV rất cao';
  final aq = [for (final h in w.hours) ?h.aqi];
  final parts = [
    uvT,
    if (aq.isNotEmpty) 'AQI ${aq.reduce(max)} ${aqiText(aq.reduce(max))}',
    if (w.hours.any((h) => !h.light)) 'trời còn tối – bật đèn',
  ];
  return parts.join(' · ');
}

/// Lời nhắc cho buổi đạp ngày [d], giờ [pref]: (tiêu đề, nội dung).
/// Buổi đó xấu thì gợi ý giờ khác trong ngày, hoặc ngày gần đó đẹp hơn.
/// [place]: tên nơi xem dự báo (đi xa) – ghi vào tiêu đề.
(String, String) planMessage(
  Forecast fc,
  DayFc d,
  RidePref pref, {
  String? place,
}) {
  final title =
      'Dự báo buổi ${RidePref.sport.verb}${place == null ? '' : ' – $place'} '
      '${dayShort(d.date)}, ${pref.text}';
  final w = prefWindow(d, pref);
  if (w != null && w.score >= 6.5) {
    final dark = w.hours.any((h) => !h.light);
    return (
      title,
      '${levelText(levelOf(w.score))}: ${windowLine1(w)}.'
          '${dark ? ' Trời còn tối – nhớ bật đèn.' : ''}',
    );
  }
  // vấn đề chính của giờ đó
  String? prob;
  if (w != null) {
    final worst = w.hours.reduce((a, b) => a.score <= b.score ? a : b);
    prob = mainProblem(worst);
  }
  prob ??= dayProblem(d);
  final head = '${levelText(levelOf(w?.score ?? 0))} – giờ đó $prob.';
  final alt = bestWindow(d, pref);
  if (alt != null && alt.score >= 6.5) {
    return (
      title,
      '$head Trong ngày nên ${RidePref.sport == Sport.walk ? 'đi' : 'đạp'} ${hm(alt.from)}–${hm(alt.to)} '
          '(${levelText(levelOf(alt.score)).toLowerCase()}): ${windowLine1(alt)}.',
    );
  }
  final k = fc.days.indexWhere((x) => x.date == d.date);
  for (var j = k + 1; k >= 0 && j < fc.days.length && j <= k + 3; j++) {
    final pw = prefWindow(fc.days[j], pref);
    if (pw != null && pw.score >= 6.5) {
      return (
        title,
        '$head ${dayShort(fc.days[j].date)} ${pref.text} '
            '${levelText(levelOf(pw.score)).toLowerCase()} hơn: ${windowLine1(pw)}.',
      );
    }
  }
  return (title, '$head Nên nghỉ hoặc tập trong nhà.');
}

/// "2026-12-21" <-> DateTime
String dayKey(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';
DateTime? parseDay(String? s) => s == null ? null : DateTime.tryParse(s);
