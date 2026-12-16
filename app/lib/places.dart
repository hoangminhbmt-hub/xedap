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

/// Mốc trên lộ trình: chỗ bắt đầu vào một phường/xã mới.
class PlaceMark {
  final String ward, province;
  final double km, lat, lng;
  final DateTime t;
  PlaceMark(this.ward, this.province, this.km, this.lat, this.lng, this.t);

  Map<String, dynamic> toJson() =>
      {'w': ward, 'p': province, 'k': km, 'a': lat, 'o': lng, 't': t.millisecondsSinceEpoch};

  factory PlaceMark.fromJson(Map<String, dynamic> j) => PlaceMark(
        j['w'] as String,
        j['p'] as String,
        (j['k'] as num).toDouble(),
        (j['a'] as num).toDouble(),
        (j['o'] as num).toDouble(),
        DateTime.fromMillisecondsSinceEpoch(j['t'] as int),
      );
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

enum LabelKind { start, mid, end }

class MapLabel {
  final LatLng pos;
  final String text;
  final LabelKind kind;
  const MapLabel(this.pos, this.text, this.kind);
}

/// Chọn tối đa [max] nhãn: điểm đầu, điểm cuối và các mốc giữa cách đều nhau;
/// bỏ nhãn đứng quá sát nhãn đã chọn (dưới 9% đường chéo khung lộ trình).
List<MapLabel> mapLabels(List<PlaceMark> marks, List<LatLng> route, {int max = 6}) {
  if (marks.isEmpty || route.length < 2) return [];
  String n(PlaceMark m) => shortPlace(m.ward.isNotEmpty ? m.ward : m.province);
  final startName = n(marks.first), endName = n(marks.last);
  final out = <MapLabel>[MapLabel(route.first, startName, LabelKind.start)];
  final end = MapLabel(route.last, endName == startName ? '' : endName, LabelKind.end);

  // Mốc giữa: bỏ mốc đầu (trùng điểm xuất phát), bỏ trùng tên với nhãn đã có
  final mids = <PlaceMark>[];
  for (final m in marks.skip(1)) {
    final t = n(m);
    if (t.isEmpty || t == startName || t == endName) continue;
    if (mids.any((x) => n(x) == t)) continue;
    mids.add(m);
  }
  final room = max - 2;
  final picked = mids.length <= room
      ? mids
      : [for (var i = 0; i < room; i++) mids[((i + 0.5) * mids.length / room).floor()]];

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
  bool clear(LatLng p) => out.every((l) => dist(l.pos, p) > diag * 0.09);

  if (end.text.isEmpty || clear(end.pos)) out.add(end);
  for (final m in picked) {
    final p = LatLng(m.lat, m.lng);
    if (clear(p)) out.add(MapLabel(p, n(m), LabelKind.mid));
  }
  return out;
}

/// Tra địa danh cho chuyến đã lưu (đi lúc mất mạng, chuyến cũ): lấy mẫu mỗi ~500 m, tối đa ~60 lần tra.
Future<List<PlaceMark>> lookupRoute(List<TrackPoint> pts,
    {void Function(int done, int total)? progress, bool Function()? alive}) async {
  if (pts.isEmpty) return [];
  const dist = Distance();
  final samples = <(int, double)>[(0, 0)];
  var d = 0.0, lastD = 0.0;
  for (var i = 1; i < pts.length; i++) {
    d += dist(LatLng(pts[i - 1].lat, pts[i - 1].lng), LatLng(pts[i].lat, pts[i].lng));
    if (d - lastD >= 500 || i == pts.length - 1) {
      samples.add((i, d));
      lastD = d;
    }
  }
  final step = samples.length > 60 ? samples.length / 60 : 1.0;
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
    if (marks.isNotEmpty && marks.last.ward == r.ward && marks.last.province == r.province) continue;
    marks.add(PlaceMark(r.ward, r.province, dd / 1000, p.lat, p.lng, p.time));
  }
  return marks;
}
