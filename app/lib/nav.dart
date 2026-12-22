import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'weather.dart' show getJson;

/// Chỉ đường đến một nơi: tính đường (BRouter), chỗ rẽ, câu đọc, phát hiện đi lệch.
enum Vehicle {
  car('Ô tô', 'car-fast', 'd', 'driving'),
  moto('Xe máy', 'moped', 'l', 'two-wheeler'),
  bike('Xe đạp', 'trekking', 'b', 'bicycling'),
  walk('Đi bộ', 'hiking-mountain', 'w', 'walking');

  final String label, profile, gCode, gMode;
  const Vehicle(this.label, this.profile, this.gCode, this.gMode);
}

/// Xe đạp xa hơn mức này (đường chim bay) thì không tính: quá sức, máy chủ cũng hay từ chối
const kBikeMax = 60000.0;
const kWalkMax = 15000.0;

/// [m] mét chim bay có quá xa với xe đạp / đi bộ không
bool tooFar(Vehicle v, double m) =>
    v == Vehicle.bike && m > kBikeMax || v == Vehicle.walk && m > kWalkMax;

const _dist = Distance();

/// Một chỗ rẽ. cmd là mã của BRouter.
class Turn {
  final int idx; // điểm thứ mấy trên đường
  final double at; // mét từ đầu đường
  final int cmd, exit;
  const Turn(this.idx, this.at, this.cmd, [this.exit = 0]);

  String get text => switch (cmd) {
    2 => 'Rẽ trái',
    3 => 'Chếch sang trái',
    4 => 'Rẽ ngoặt sang trái',
    5 => 'Rẽ phải',
    6 => 'Chếch sang phải',
    7 => 'Rẽ ngoặt sang phải',
    8 => 'Đi về bên trái',
    9 => 'Đi về bên phải',
    10 || 11 || 15 => 'Quay đầu xe',
    13 || 14 => exit == 0 ? 'Vào vòng xoay' : 'Vòng xoay, ra lối thứ $exit',
    17 => 'Ra lối bên trái',
    18 => 'Ra lối bên phải',
    _ => 'Đi thẳng',
  };
}

class NavRoute {
  final List<LatLng> points;
  final List<double> cum; // mét cộng dồn tới từng điểm
  final List<Turn> turns;
  final int seconds; // thời gian ước tính cả đường
  final double banned; // mét đường cấm xe máy (chỉ tính cho xe máy)
  const NavRoute(this.points, this.cum, this.turns, this.seconds, this.banned);
  double get meters => cum.last;
}

NavRoute? parseNav(Map<String, dynamic>? j, Vehicle v) {
  try {
    final f = (j!['features'] as List).first as Map;
    final p = f['properties'] as Map;
    final pts = [
      for (final c in (f['geometry'] as Map)['coordinates'] as List)
        LatLng(((c as List)[1] as num).toDouble(), (c[0] as num).toDouble()),
    ];
    if (pts.length < 2) return null;
    final cum = <double>[0];
    for (var i = 1; i < pts.length; i++) {
      cum.add(cum.last + _dist(pts[i - 1], pts[i]));
    }
    final turns = <Turn>[
      for (final h in (p['voicehints'] as List?) ?? const [])
        // 1, 16: đi thẳng; 12: ngoài đường -> không cần nhắc
        if (!const [1, 12, 16].contains((h as List)[1]) &&
            (h[0] as num) < pts.length)
          Turn(
            (h[0] as num).toInt(),
            cum[(h[0] as num).toInt()],
            (h[1] as num).toInt(),
            (h[2] as num).toInt().abs(),
          ),
    ];
    var banned = 0.0;
    if (v == Vehicle.moto) {
      for (final m in ((p['messages'] as List?) ?? const []).skip(1)) {
        final tags = ' ${(m as List)[9]} ';
        if (tags.contains(' motorcycle=no ') ||
            tags.contains(' motorroad=yes ') ||
            tags.contains(' highway=motorway ')) {
          banned += double.tryParse('${m[3]}') ?? 0;
        }
      }
    }
    final climb = double.tryParse('${p['filtered ascend']}') ?? 0;
    final km = cum.last / 1000;
    final sec = switch (v) {
      Vehicle.car => double.parse('${p['total-time']}'),
      // máy chủ tính xe máy như xe 50 phân khối chạy rất chậm -> tự ước tính
      Vehicle.moto => km / (km < 15 ? 28 : 40) * 3600,
      Vehicle.bike => km / 14 * 3600 + climb * 6,
      Vehicle.walk => km / 4.5 * 3600 + climb * 6,
    };
    return NavRoute(pts, cum, turns, sec.round(), banned);
  } catch (_) {
    return null;
  }
}

/// Đang tính đường để dẫn đi: danh sách chỗ ở tạm ngừng hỏi số km, nhường máy chủ cho việc chỉ đường
bool navBusy = false;

/// Tính đường. Máy chủ bận thì thử lại. null = không tính được.
Future<NavRoute?> fetchNav(Vehicle v, LatLng a, LatLng b) async {
  String p(LatLng x) =>
      '${x.longitude.toStringAsFixed(6)},${x.latitude.toStringAsFixed(6)}';
  final spare = switch (v) {
    Vehicle.car => 'car-eco',
    Vehicle.walk => 'shortest',
    _ => v.profile,
  };
  // máy chủ miễn phí hay bận với đường xa: thử tối đa 4 lần, mỗi lần chờ lâu hơn
  for (final (i, profile) in [v.profile, spare, v.profile, spare].indexed) {
    if (i > 0) await Future<void>.delayed(Duration(seconds: i));
    final r = parseNav(
      await getJson(
        Uri.https('brouter.de', '/brouter', {
          'lonlats': '${p(a)}|${p(b)}',
          'profile': profile,
          'alternativeidx': '0',
          'format': 'geojson',
          'timode': '2',
        }),
      ),
      v,
    );
    if (r != null) return r;
  }
  return null;
}

/// "4 giờ 30 phút", "12 phút"
String durText(int seconds) {
  final m = max(1, (seconds / 60).round());
  if (m < 60) return '$m phút';
  final r = m % 60;
  return '${m ~/ 60} giờ${r == 0 ? '' : ' $r phút'}';
}

/// Trên màn hình: "120 m", "1,4 km", "181 km"
String distText(double m) {
  if (m < 995) return '${max(0, (m / 10).round() * 10)} m';
  final km = m / 1000;
  return '${km < 20 ? km.toStringAsFixed(1).replaceAll('.', ',') : km.round()} km';
}

/// Để đọc: "300 mét", "1,4 ki lô mét"
String distSay(double m) {
  final step = m < 100 ? 10 : 50;
  final r = max(10, (m / step).round() * step);
  if (r < 1000) return '$r mét';
  final s = (m / 1000).toStringAsFixed(m < 10000 ? 1 : 0).replaceAll('.', ',');
  return '${s.endsWith(',0') ? s.substring(0, s.length - 2) : s} ki lô mét';
}

// ---------------- Dẫn từng đoạn ----------------

/// Một lần định vị
class Fix {
  final LatLng pos;
  final double speed; // m/s
  final double acc; // sai số, mét
  final double? heading;
  final DateTime time;
  const Fix(this.pos, this.time, {this.speed = 0, this.acc = 5, this.heading});
}

/// Theo dõi vị trí trên đường đã tính; trả về câu cần đọc. Không đụng tới GPS / giọng đọc
/// nên thử được trên máy tính.
class NavGuide {
  final Vehicle v;
  NavRoute route;
  double along = 0; // đã đi được bao nhiêu mét trên đường
  LatLng snapped; // vị trí đã kéo về đường
  double roadBearing = 0;
  bool arrived = false, off = false;

  int _seg = 0;
  double _best = 0; // điểm xa nhất đã tới, để biết đang đi ngược
  DateTime? _offSince;
  final _far = <int>{}, _near = <int>{}; // chỗ rẽ đã nhắc
  int _saidStraight = -1;

  NavGuide(this.v, this.route) : snapped = route.points.first;

  void replace(NavRoute r) {
    route = r;
    along = _best = 0;
    _seg = 0;
    snapped = r.points.first;
    off = false;
    _offSince = null;
    _far.clear();
    _near.clear();
    _saidStraight = -1;
  }

  double get left => max(0, route.meters - along);
  int get secondsLeft => (route.seconds * left / route.meters).round();

  /// Thứ tự chỗ rẽ sắp tới (= turns.length nếu hết)
  int get nextIndex {
    final t = route.turns;
    for (var i = 0; i < t.length; i++) {
      if (t[i].at > along + 5) return i;
    }
    return t.length;
  }

  Turn? get next =>
      nextIndex < route.turns.length ? route.turns[nextIndex] : null;

  /// Chiếu vị trí lên các đoạn đường từ [from] tới [to]; trả (đoạn, mét lệch, mét dọc đường, điểm)
  (int, double, double, LatLng) _project(LatLng p, int from, int to) {
    final pts = route.points;
    const m = 111320.0;
    final kx = m * cos(p.latitude * pi / 180);
    var best = double.infinity, at = 0.0;
    var seg = from;
    var q = pts[from];
    for (var i = from; i < to; i++) {
      final a = pts[i], b = pts[i + 1];
      final ax = (a.longitude - p.longitude) * kx;
      final ay = (a.latitude - p.latitude) * m;
      final dx = (b.longitude - a.longitude) * kx;
      final dy = (b.latitude - a.latitude) * m;
      final l2 = dx * dx + dy * dy;
      final t = l2 == 0 ? 0.0 : (-(ax * dx + ay * dy) / l2).clamp(0.0, 1.0);
      final d = sqrt(pow(ax + t * dx, 2) + pow(ay + t * dy, 2));
      if (d < best) {
        best = d;
        seg = i;
        at = route.cum[i] + t * (route.cum[i + 1] - route.cum[i]);
        q = LatLng(
          a.latitude + t * (b.latitude - a.latitude),
          a.longitude + t * (b.longitude - a.longitude),
        );
      }
    }
    return (seg, best, at, q);
  }

  /// Nhận vị trí mới, trả câu cần đọc (null = im lặng).
  String? update(Fix f) {
    if (arrived) return null;
    final n = route.points.length - 1;
    final limit = max(v == Vehicle.car ? 45.0 : 35.0, min(f.acc * 1.5, 90.0));

    // Tìm quanh chỗ vừa đi trước, để đường vòng lại / cắt nhau không bị nhảy
    var lo = _seg, hi = _seg;
    while (lo > 0 && along - route.cum[lo] < 150) {
      lo--;
    }
    while (hi < n && route.cum[hi] - along < 1200) {
      hi++;
    }
    var r = _project(f.pos, lo, max(hi, lo + 1));
    if (r.$2 > limit) {
      final all = _project(f.pos, 0, n);
      if (all.$2 <= limit) r = all;
    }

    final back = r.$2 <= limit && r.$3 < _best - 100; // đang đi ngược lại
    if (r.$2 > limit || back) {
      // sai số GPS lớn thì chưa kết luận
      if (f.acc <= 60) _offSince ??= f.time;
    } else {
      _offSince = null;
    }
    off =
        _offSince != null &&
        f.time.difference(_offSince!).inMilliseconds >= 4000;
    if (r.$2 > limit) return null; // giữ nguyên tiến độ, không nhắc rẽ sai chỗ

    _seg = r.$1;
    along = r.$3;
    snapped = r.$4;
    _best = max(_best, along);
    roadBearing =
        (_dist.bearing(route.points[_seg], route.points[_seg + 1]) + 360) % 360;

    if (left < 25 || _dist(f.pos, route.points.last) < 25) {
      arrived = true;
      return 'Đã đến nơi';
    }
    return off ? null : _prompt(f.speed);
  }

  String? _prompt(double speed) {
    final i = nextIndex;
    final t = route.turns;
    if (i >= t.length) {
      if (_saidStraight == i) return null;
      _saidStraight = i;
      return left > 150 ? 'Đi tiếp ${distSay(left)} là đến nơi' : null;
    }
    final d = t[i].at - along;
    // chạy nhanh thì nhắc sớm hơn
    final (nearMin, farMin) = switch (v) {
      Vehicle.car => (60.0, 300.0),
      Vehicle.moto => (45.0, 200.0),
      Vehicle.bike => (30.0, 120.0),
      Vehicle.walk => (15.0, 60.0),
    };
    final near = (speed * 7).clamp(nearMin, 220.0);
    final far = (speed * 28).clamp(farMin, 900.0);
    final low = t[i].text[0].toLowerCase() + t[i].text.substring(1);
    if (d <= near) {
      if (!_near.add(i)) return null;
      _far.add(i);
      _saidStraight = i;
      // hai chỗ rẽ sát nhau: báo luôn chỗ sau
      if (i + 1 < t.length && t[i + 1].at - t[i].at < near) {
        final n = t[i + 1].text;
        return '${t[i].text}, rồi ${n[0].toLowerCase()}${n.substring(1)}';
      }
      return t[i].text;
    }
    if (d <= far) {
      _saidStraight = i;
      // vừa mới qua chỗ rẽ trước, còn quá gần thì để câu "gần" nói
      return _far.add(i) && d > near * 1.4 ? 'Còn ${distSay(d)}, $low' : null;
    }
    if (_saidStraight != i) {
      _saidStraight = i;
      return 'Đi thẳng ${distSay(d)}';
    }
    return null;
  }
}

// ---------------- Mở Google Maps ----------------

/// Mở thẳng app Google Maps, dẫn đường luôn
Uri googleNav(Vehicle v, LatLng b) => Uri.parse(
  'google.navigation:q=${b.latitude},${b.longitude}&mode=${v.gCode}',
);

/// Dự phòng khi máy không có app Google Maps
Uri googleWeb(Vehicle v, LatLng b) =>
    Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': '${b.latitude},${b.longitude}',
      'travelmode': v.gMode,
    });

// ---------------- Nhớ lựa chọn ----------------

class NavPrefs {
  /// Loại xe đang chọn, dùng chung cho mọi nút Google Maps
  static final current = ValueNotifier(Vehicle.car);

  static Future<Vehicle> vehicle() async {
    final p = await SharedPreferences.getInstance();
    return current.value =
        Vehicle.values[(p.getInt('navVehicle') ?? 0).clamp(
          0,
          Vehicle.values.length - 1,
        )];
  }

  static Future<void> setVehicle(Vehicle v) async {
    current.value = v;
    await (await SharedPreferences.getInstance()).setInt('navVehicle', v.index);
  }

  static Future<bool> sound() async =>
      (await SharedPreferences.getInstance()).getBool('navSound') ?? true;

  static Future<void> setSound(bool x) async =>
      (await SharedPreferences.getInstance()).setBool('navSound', x);
}
