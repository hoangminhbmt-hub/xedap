import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:latlong2/latlong.dart';

import 'format.dart';
import 'models.dart';

/// Thời tiết lúc đạp, lấy từ Open-Meteo (miễn phí, không cần khoá; vào được trên VNPT).
/// Số liệu theo giờ của cả khu vực (ô vài km) – có thể lệch 1–2° so với cảm nhận trên đường.
class Weather {
  final double temp, tempMin, tempMax, feels, rain, wind, gust;
  final int humidity, code, windDir; // windDir: hướng gió THỔI TỚI (độ, 0 = từ phía Bắc)
  final double? uv;
  final int? aqi; // US AQI (mô hình, tham khảo)
  const Weather({
    required this.temp,
    required this.tempMin,
    required this.tempMax,
    required this.feels,
    required this.rain,
    required this.wind,
    required this.gust,
    required this.humidity,
    required this.code,
    required this.windDir,
    this.uv,
    this.aqi,
  });

  Map<String, dynamic> toJson() => {
        't': temp, 'tl': tempMin, 'th': tempMax, 'f': feels, 'r': rain, 'w': wind, 'g': gust,
        'h': humidity, 'c': code, 'd': windDir, if (uv != null) 'u': uv, if (aqi != null) 'q': aqi,
      };

  factory Weather.fromJson(Map<String, dynamic> j) {
    double d(String k) => (j[k] as num).toDouble();
    return Weather(
      temp: d('t'), tempMin: d('tl'), tempMax: d('th'), feels: d('f'), rain: d('r'),
      wind: d('w'), gust: d('g'), humidity: j['h'] as int, code: j['c'] as int,
      windDir: j['d'] as int, uv: (j['u'] as num?)?.toDouble(), aqi: j['q'] as int?,
    );
  }

  String get sky => skyText(code);
}

/// Mã thời tiết WMO -> chữ
String skyText(int c) => switch (c) {
      0 => 'trời quang',
      1 => 'ít mây',
      2 => 'mây rải rác',
      3 => 'nhiều mây',
      45 || 48 => 'sương mù',
      >= 51 && <= 57 => 'mưa phùn',
      >= 61 && <= 67 => 'mưa',
      >= 80 && <= 82 => 'mưa rào',
      >= 95 => 'dông',
      _ => 'nhiều mây',
    };

/// Hướng gió (độ) -> 8 hướng tiếng Việt
String windDirText(int deg) =>
    const ['B', 'ĐB', 'Đ', 'ĐN', 'N', 'TN', 'T', 'TB'][((deg % 360 + 22.5) ~/ 45) % 8];

String aqiText(int a) => a <= 50
    ? 'tốt'
    : a <= 100
        ? 'trung bình'
        : a <= 150
            ? 'kém'
            : a <= 200
                ? 'xấu'
                : 'rất xấu';

/// Phần quãng đường đi NGƯỢC gió (hướng đi lệch hướng gió thổi tới không quá 60°), 0..1.
double headwindShare(List<LatLng> pts, int windFromDeg) {
  const dist = Distance();
  var total = 0.0, against = 0.0;
  for (var i = 1; i < pts.length; i++) {
    final m = dist(pts[i - 1], pts[i]);
    if (m < 1) continue;
    total += m;
    final b = dist.bearing(pts[i - 1], pts[i]);
    var diff = (b - windFromDeg).abs() % 360;
    if (diff > 180) diff = 360 - diff;
    if (diff <= 60) against += m;
  }
  return total > 0 ? against / total : 0;
}

/// Hai dòng thời tiết cho ảnh chia sẻ / màn Tổng kết. Rỗng nếu chưa có.
/// Dòng 1: nhiệt độ, cảm giác, ẩm, bầu trời, mưa. Dòng 2: gió, ngược gió, UV, AQI.
(String temp, String rest1, String line2)? weatherLines(Ride r) {
  final w = r.weather;
  if (w == null) return null;
  final range = w.tempMax - w.tempMin >= 2;
  final temp = range ? '${w.tempMin.round()}–${w.tempMax.round()}°' : '${w.temp.round()}°';
  final rest1 = ' cảm giác ${w.feels.round()}° · ẩm ${w.humidity}% · ${w.sky} · '
      '${w.rain < 0.05 ? 'không mưa' : 'mưa ${fmtNum(w.rain)} mm'}';
  final parts = <String>[
    w.wind < 2
        ? 'lặng gió'
        : 'gió ${windDirText(w.windDir)} ${w.wind.round()} km/h, giật ${w.gust.round()}',
    if (w.wind >= 5) 'ngược gió ${(headwindShare(r.latLngs, w.windDir) * 100).round()}%',
    if (w.uv != null) 'UV ${w.uv!.round()}',
    if (w.aqi != null) 'AQI ${w.aqi} ${aqiText(w.aqi!)}',
  ];
  return (temp, rest1, parts.join(' · '));
}

String _date(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// GET JSON (Open-Meteo...): lỗi mạng / mã lỗi -> null
Future<Map<String, dynamic>?> getJson(Uri uri, {int seconds = 12}) =>
    _get(uri, seconds: seconds);

Future<Map<String, dynamic>?> _get(Uri uri, {int seconds = 12}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client.getUrl(uri);
    req.headers.set(HttpHeaders.userAgentHeader, 'HanhTrinh/1.9 (Android app)');
    final res = await req.close().timeout(Duration(seconds: seconds));
    if (res.statusCode != 200) return null;
    return jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// Lấy thời tiết cho chuyến đi (giờ đạp, ở điểm giữa lộ trình). null = chưa lấy được (mất mạng).
Future<Weather?> fetchWeather(Ride r) async {
  if (r.points.length < 2) return null;
  final mid = r.points[r.points.length ~/ 2];
  final t0 = r.points.first.time, t1 = r.points.last.time;
  final recent = DateTime.now().difference(t0).inDays < 80;
  final q = {
    'latitude': mid.lat.toStringAsFixed(3),
    'longitude': mid.lng.toStringAsFixed(3),
    'start_date': _date(t0),
    'end_date': _date(t1),
    'timezone': 'auto',
  };
  final wxF = _get(Uri.https(recent ? 'api.open-meteo.com' : 'archive-api.open-meteo.com',
      recent ? '/v1/forecast' : '/v1/archive', {
    ...q,
    'hourly': 'temperature_2m,apparent_temperature,relative_humidity_2m,precipitation,weather_code,'
        'wind_speed_10m,wind_direction_10m,wind_gusts_10m${recent ? ',uv_index' : ''}',
  }));
  // Chất lượng không khí chỉ có cho khoảng 3 tháng gần đây
  final aqF = recent
      ? _get(Uri.https('air-quality-api.open-meteo.com', '/v1/air-quality', {...q, 'hourly': 'us_aqi'}))
      : Future<Map<String, dynamic>?>.value(null);
  final wx = await wxF, aq = await aqF;
  final h = wx?['hourly'] as Map<String, dynamic>?;
  if (h == null) return null;
  final times = (h['time'] as List).cast<String>().map(DateTime.parse).toList();
  final from = DateTime(t0.year, t0.month, t0.day, t0.hour);
  final idx = [
    for (var i = 0; i < times.length; i++)
      if (!times[i].isBefore(from) && !times[i].isAfter(t1)) i
  ];
  if (idx.isEmpty) return null;
  List<double?> col(Map<String, dynamic> m, String k) =>
      [for (final v in (m[k] as List?) ?? const []) (v as num?)?.toDouble()];
  final temp = col(h, 'temperature_2m'), feels = col(h, 'apparent_temperature');
  final hum = col(h, 'relative_humidity_2m'), rain = col(h, 'precipitation');
  final code = col(h, 'weather_code'), ws = col(h, 'wind_speed_10m');
  final wd = col(h, 'wind_direction_10m'), gust = col(h, 'wind_gusts_10m'), uv = col(h, 'uv_index');
  double? at(List<double?> c, int i) => i < c.length ? c[i] : null;
  final vals = <double>[for (final i in idx) ?at(temp, i)];
  if (vals.isEmpty) return null;
  final m = idx[idx.length ~/ 2]; // giờ giữa chuyến
  double avg(List<double?> c) {
    final v = [for (final i in idx) ?at(c, i)];
    return v.isEmpty ? 0 : v.reduce((a, b) => a + b) / v.length;
  }

  double? maxOf(List<double?> c) {
    final v = [for (final i in idx) ?at(c, i)];
    return v.isEmpty ? null : v.reduce(max);
  }

  int? aqi;
  final ah = aq?['hourly'] as Map<String, dynamic>?;
  if (ah != null) {
    final at2 = (ah['time'] as List).cast<String>().map(DateTime.parse).toList();
    final av = col(ah, 'us_aqi');
    final hits = [
      for (var i = 0; i < at2.length; i++)
        if (!at2[i].isBefore(from) && !at2[i].isAfter(t1) && i < av.length) ?av[i]
    ];
    if (hits.isNotEmpty) aqi = hits.reduce(max).round();
  }

  return Weather(
    temp: at(temp, m) ?? vals.first,
    tempMin: vals.reduce(min),
    tempMax: vals.reduce(max),
    feels: at(feels, m) ?? at(temp, m) ?? vals.first,
    rain: [for (final i in idx) at(rain, i) ?? 0].fold(0.0, (a, b) => a + b),
    wind: avg(ws),
    gust: maxOf(gust) ?? avg(ws),
    humidity: (at(hum, m) ?? 0).round(),
    // bầu trời: lấy giờ "xấu" nhất (mã WMO càng cao càng xấu: mưa, dông…)
    code: (maxOf(code) ?? 3).round(),
    windDir: (at(wd, m) ?? 0).round(),
    uv: recent ? maxOf(uv) : null,
    aqi: aqi,
  );
}
