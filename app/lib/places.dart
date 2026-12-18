import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart' show Locale;
import 'package:geocoding/geocoding.dart';
import 'package:latlong2/latlong.dart';

import 'models.dart' show TrackPoint;

/// Địa danh tại một vị trí: tên đường, phường/xã, tỉnh/thành.
class Place {
  final String street, ward, province;
  const Place(this.street, this.ward, this.province);

  /// Dòng hiển thị: "Đường Lê Lợi · Phường Bến Thành · TP. Hồ Chí Minh"
  String get line => [street, ward, province].where((s) => s.isNotEmpty).join(' · ');
}

/// Mốc trên lộ trình: chỗ bắt đầu vào một đường hoặc phường/xã mới.
class PlaceMark {
  final String ward, province, street;
  final double km, lat, lng;
  final DateTime t;
  PlaceMark(this.ward, this.province, this.km, this.lat, this.lng, this.t, [this.street = '']);

  /// Cùng đường (hoặc không rõ đường) và cùng phường/xã: không cần mốc mới
  bool sameAs(Place r) =>
      ward == r.ward && province == r.province && (r.street.isEmpty || street == r.street);

  Map<String, dynamic> toJson() => {
        'w': ward,
        'p': province,
        if (street.isNotEmpty) 's': street,
        'k': km,
        'a': lat,
        'o': lng,
        't': t.millisecondsSinceEpoch
      };

  factory PlaceMark.fromJson(Map<String, dynamic> j) => PlaceMark(
        j['w'] as String,
        j['p'] as String,
        (j['k'] as num).toDouble(),
        (j['a'] as num).toDouble(),
        (j['o'] as num).toDouble(),
        DateTime.fromMillisecondsSinceEpoch(j['t'] as int),
        (j['s'] as String?) ?? '',
      );
}

/// "Đường Lê Duẩn" -> "Lê Duẩn"
String shortStreet(String s) {
  for (final p in const ['Đường ', 'đường ', 'Phố ', 'Quốc lộ ', 'Tỉnh lộ ']) {
    if (s.startsWith(p) && s.length > p.length) {
      return p.startsWith('Quốc') ? 'QL${s.substring(p.length)}' : p.startsWith('Tỉnh') ? 'TL${s.substring(p.length)}' : s.substring(p.length);
    }
  }
  return s;
}

/// Các đường đã đi, theo thứ tự, không lặp liền nhau
List<String> streetsOf(List<PlaceMark> marks) {
  final out = <String>[];
  for (final m in marks) {
    final s = shortStreet(m.street);
    if (s.isNotEmpty && !out.contains(s)) out.add(s);
  }
  return out;
}

/// Bỏ chữ "Phường", "Xã"... cho gọn: "Phường Bến Thành" -> "Bến Thành".
String shortPlace(String s) {
  const prefixes = [
    'Phường ', 'Xã ', 'Thị trấn ', 'Đặc khu ', 'Quận ', 'Huyện ', 'Thị xã ',
    'Thành phố ', 'Tỉnh ', 'TP. ', 'TP ', 'Tp. ',
  ];
  for (final p in prefixes) {
    if (s.startsWith(p) && s.length > p.length) {
      final rest = s.substring(p.length);
      // Giữ "Quận 1", "Phường 7": tên chỉ là số thì để nguyên
      return int.tryParse(rest) != null ? s : rest;
    }
  }
  return s;
}

/// "Bến Thành → Tân Định → Thảo Điền" (dài thì rút gọn ở giữa)
String routeText(List<PlaceMark> marks, {int max = 5}) {
  final names = <String>[];
  for (final m in marks) {
    final n = shortPlace(m.ward.isNotEmpty ? m.ward : m.province);
    if (n.isNotEmpty && (names.isEmpty || names.last != n)) names.add(n);
  }
  if (names.length <= max) return names.join(' → ');
  return '${names.take(max - 2).join(' → ')} → … → ${names.last}';
}

/// "từ Bến Thành đến Thủ Đức" (hoặc "ở Bến Thành" nếu chỉ một nơi); rỗng nếu chưa có
String fromTo(List<PlaceMark> marks) {
  if (marks.isEmpty) return '';
  String n(PlaceMark m) => shortPlace(m.ward.isNotEmpty ? m.ward : m.province);
  final a = n(marks.first), b = n(marks.last);
  return a == b ? 'ở $a' : 'từ $a đến $b';
}

/// Tra địa danh từ toạ độ: dịch vụ của Android trước, không có thì OpenStreetMap Nominatim.
class Geo {
  static final _geocoder = Geocoding(locale: const Locale('vi', 'VN'));
  static DateTime _lastOsm = DateTime(2000);

  static Future<Place?> lookup(double lat, double lng) async {
    try {
      final l = await _geocoder.placemarkFromCoordinates(lat, lng);
      if (l.isNotEmpty) {
        final p = l.first;
        final ward = _first([p.subLocality, p.locality, p.subAdministrativeArea]);
        final province = _first([p.administrativeArea]);
        if (ward.isNotEmpty || province.isNotEmpty) {
          return Place(_first([p.thoroughfare]), ward, province);
        }
      }
    } catch (_) {}
    return _nominatim(lat, lng);
  }

  static String _first(List<String?> l) =>
      l.firstWhere((s) => s != null && s.trim().isNotEmpty, orElse: () => '')!.trim();

  /// OpenStreetMap Nominatim: tối đa 1 yêu cầu/giây theo quy định sử dụng.
  static Future<Place?> _nominatim(double lat, double lng) async {
    final wait = const Duration(milliseconds: 1100) - DateTime.now().difference(_lastOsm);
    if (wait > Duration.zero) await Future.delayed(wait);
    _lastOsm = DateTime.now();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
        'format': 'jsonv2',
        'lat': '$lat',
        'lon': '$lng',
        'zoom': '18',
        'accept-language': 'vi',
      });
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader, 'HanhTrinh/1.2 (Android app)');
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
      final a = (j['address'] as Map?)?.cast<String, dynamic>() ?? {};
      String pick(List<String> keys) => _first([for (final k in keys) a[k] as String?]);
      final ward = pick(['suburb', 'quarter', 'village', 'town', 'city_district', 'municipality']);
      final province = pick(['state', 'city', 'province']);
      if (ward.isEmpty && province.isEmpty) return null;
      return Place(pick(['road']), ward, province);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}

// ---------------- Nhãn địa danh trên ảnh ----------------

enum LabelKind { start, mid, end, loop, poi }

class MapLabel {
  final LatLng pos;
  final String text;
  final LabelKind kind;
  const MapLabel(this.pos, this.text, this.kind);
}

/// Chọn tối đa [max] nhãn: điểm đầu, điểm cuối và các mốc giữa cách đều nhau.
/// Đi trong 1–2 phường/xã thì mốc giữa là tên đường; đi xa thì là tên phường/xã.
/// Điểm đầu và cuối gần nhau (đi vòng) thì gộp một nhãn; bỏ nhãn đứng quá sát nhau.
List<MapLabel> mapLabels(List<PlaceMark> marks, List<LatLng> route, {int max = 6}) {
  if (marks.isEmpty || route.length < 2) return [];
  String area(PlaceMark m) => shortPlace(m.ward.isNotEmpty ? m.ward : m.province);
  final areas = {for (final m in marks) area(m)}..remove('');
  final byStreet = areas.length <= 2 && marks.any((m) => m.street.isNotEmpty);
  String mid(PlaceMark m) => byStreet ? shortStreet(m.street) : area(m);

  var minLat = route.first.latitude, maxLat = minLat;
  var minLng = route.first.longitude, maxLng = minLng;
  for (final p in route) {
    minLat = p.latitude < minLat ? p.latitude : minLat;
    maxLat = p.latitude > maxLat ? p.latitude : maxLat;
    minLng = p.longitude < minLng ? p.longitude : minLng;
    maxLng = p.longitude > maxLng ? p.longitude : maxLng;
  }
  const dist = Distance();
  final diag = dist(LatLng(minLat, minLng), LatLng(maxLat, maxLng));
  final gap = diag * 0.12; // điểm đầu-cuối gần hơn mức này: coi là đi vòng

  final startName = area(marks.first), endName = area(marks.last);
  final out = <MapLabel>[];
  if (dist(route.first, route.last) < gap) {
    // Đi vòng: một nhãn "● A 🏁" (hoặc "● A → B 🏁" nếu khác nơi)
    out.add(MapLabel(route.first,
        endName == startName ? startName : '$startName → $endName', LabelKind.loop));
  } else {
    out.add(MapLabel(route.first, startName, LabelKind.start));
    out.add(MapLabel(route.last, endName == startName ? '' : endName, LabelKind.end));
  }

  final used = {startName, endName};
  final mids = <PlaceMark>[];
  for (final m in marks.skip(byStreet ? 0 : 1)) {
    final t = mid(m);
    if (t.isEmpty || used.contains(t)) continue;
    used.add(t);
    mids.add(m);
  }
  final room = max - out.length;
  final picked = mids.length <= room
      ? mids
      : [for (var i = 0; i < room; i++) mids[((i + 0.5) * mids.length / room).floor()]];
  for (final m in picked) {
    final p = LatLng(m.lat, m.lng);
    // Chống đè chữ được xử lý khi vẽ (placeLabels); ở đây chỉ bỏ mốc gần như trùng chỗ
    if (out.every((l) => dist(l.pos, p) > diag * 0.04)) out.add(MapLabel(p, mid(m), LabelKind.mid));
  }
  return out;
}

/// Tra địa danh cho chuyến đã lưu (đi lúc mất mạng, chuyến cũ): lấy mẫu mỗi ~250 m, tối đa ~80 lần tra.
Future<List<PlaceMark>> lookupRoute(List<TrackPoint> pts,
    {void Function(int done, int total)? progress, bool Function()? alive}) async {
  if (pts.isEmpty) return [];
  const dist = Distance();
  final samples = <(int, double)>[(0, 0)];
  var d = 0.0, lastD = 0.0;
  for (var i = 1; i < pts.length; i++) {
    d += dist(LatLng(pts[i - 1].lat, pts[i - 1].lng), LatLng(pts[i].lat, pts[i].lng));
    if (d - lastD >= 250 || i == pts.length - 1) {
      samples.add((i, d));
      lastD = d;
    }
  }
  final step = samples.length > 80 ? samples.length / 80 : 1.0;
  final picked = [for (var k = 0.0; k < samples.length; k += step) samples[k.floor()]];
  if (picked.last != samples.last) picked.add(samples.last);
  final marks = <PlaceMark>[];
  for (var n = 0; n < picked.length; n++) {
    if (alive != null && !alive()) return marks;
    progress?.call(n + 1, picked.length);
    final (i, dd) = picked[n];
    final p = pts[i];
    final r = await Geo.lookup(p.lat, p.lng);
    if (r == null) continue;
    if (marks.isNotEmpty && marks.last.sameAs(r)) continue;
    marks.add(PlaceMark(r.ward, r.province, dd / 1000, p.lat, p.lng, p.time, r.street));
  }
  return marks;
}
