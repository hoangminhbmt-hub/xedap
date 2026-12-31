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

/// Tên đường thưa: có quãng > [gapKm] không biết đang trên đường nào (kể cả đầu / cuối chuyến)
bool streetsSparse(List<PlaceMark> marks, double totalKm, {double gapKm = 0.7}) {
  final ks = [for (final m in marks) if (m.street.isNotEmpty) m.km]..sort();
  if (ks.isEmpty) return totalKm > gapKm;
  var prev = 0.0;
  for (final k in [...ks, totalKm]) {
    if (k - prev > gapKm) return true;
    prev = k;
  }
  return false;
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

/// "Bến Thành → Tân Định → Thảo Điền" (dài thì rút gọn ở giữa). Mỗi nơi chỉ ghi một lần –
/// đi dọc ranh giới hai phường hay bị ghi qua lại (A → B → A → B); đi vòng về chỗ cũ thì
/// thêm nơi cuối: "A → B → A".
String routeText(List<PlaceMark> marks, {int max = 5}) {
  final names = <String>[];
  for (final m in marks) {
    final n = shortPlace(m.ward.isNotEmpty ? m.ward : m.province);
    if (n.isNotEmpty && !names.contains(n)) names.add(n);
  }
  if (marks.isNotEmpty && names.length > 1) {
    final last = shortPlace(marks.last.ward.isNotEmpty ? marks.last.ward : marks.last.province);
    if (last.isNotEmpty && last != names.last) names.add(last);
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

/// Tra địa danh từ toạ độ: dịch vụ của Android trước (tối đa 5 giây), không có thì Photon
/// (dữ liệu OpenStreetMap, không bị nhà mạng chặn như nominatim.openstreetmap.org).
class Geo {
  static final _geocoder = Geocoding(locale: const Locale('vi', 'VN'));
  static int _photonFails = 0;
  static DateTime _photonOffUntil = DateTime(2000);

  /// [needStreet]: Android trả về không có tên đường thì hỏi thêm Photon lấy tên đường.
  static Future<Place?> lookup(double lat, double lng, {bool needStreet = false}) async {
    Place? g;
    try {
      final l = await _geocoder
          .placemarkFromCoordinates(lat, lng)
          .timeout(const Duration(seconds: 5));
      if (l.isNotEmpty) {
        final p = l.first;
        final ward = _first([p.subLocality, p.locality, p.subAdministrativeArea]);
        final province = _first([p.administrativeArea]);
        if (ward.isNotEmpty || province.isNotEmpty) {
          g = Place(_first([p.thoroughfare]), ward, province);
        }
      }
    } catch (_) {}
    if (g != null && (g.street.isNotEmpty || !needStreet)) return g;
    final o = await photon(lat, lng);
    if (g == null) return o;
    return o == null || o.street.isEmpty ? g : Place(o.street, g.ward, g.province);
  }

  static String _first(List<String?> l) =>
      l.firstWhere((s) => s != null && s.trim().isNotEmpty, orElse: () => '')!.trim();

  /// Photon (komoot): tra ngược toạ độ -> đường, khu vực, tỉnh. Lỗi 3 lần liền thì nghỉ 5 phút.
  static Future<Place?> photon(double lat, double lng) async {
    if (DateTime.now().isBefore(_photonOffUntil)) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final uri = Uri.https('photon.komoot.io', '/reverse', {'lat': '$lat', 'lon': '$lng'});
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader, 'HanhTrinh/1.8 (Android app)');
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) throw const HttpException('photon');
      final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
      _photonFails = 0;
      final f = (j['features'] as List?) ?? const [];
      if (f.isEmpty) return null;
      return parsePhoton(((f.first as Map)['properties'] as Map).cast<String, dynamic>());
    } catch (_) {
      if (++_photonFails >= 3) {
        _photonFails = 0;
        _photonOffUntil = DateTime.now().add(const Duration(minutes: 5));
      }
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Place? parsePhoton(Map<String, dynamic> a) {
    String s(String k) => (a[k] as String? ?? '').trim();
    final street = s('type') == 'street' ? s('name') : s('street');
    final ward = _first([s('district') == s('city') ? null : s('district'), s('city'), s('county')]);
    final province = s('state');
    if (street.isEmpty && ward.isEmpty && province.isEmpty) return null;
    return Place(street, ward, province);
  }
}

// ---------------- Nhãn địa danh trên ảnh ----------------

/// seg: km một đoạn đường dài ("Y Jút · 3,6 km"), vẽ thành viên thuốc tối nằm trên đường đi
/// heart: chỗ nhịp tim cao nhất (ảnh chia sẻ), chữ là số nhịp
enum LabelKind { start, mid, end, loop, poi, seg, heart }

class MapLabel {
  final LatLng pos;
  final String text;
  final LabelKind kind;
  /// Độ nổi bật của địa điểm (1 = chợ, di tích… 4 = quán xá); 0 = nhãn lộ trình, luôn hiện.
  /// Bản đồ trong app dùng để hiện dần địa điểm khi phóng to (như Google Maps).
  final int prio;
  const MapLabel(this.pos, this.text, this.kind, {this.prio = 0});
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

/// Tra tên đường cho chuyến đã lưu (đi lúc mất mạng, lúc đi chưa ghi đủ): lấy mẫu dọc đường
/// tối đa [maxLookups] điểm, bỏ qua chỗ đã biết tên đường trong [known], tra 4 điểm cùng lúc.
/// Kết quả gộp với [known], xếp theo km.
Future<List<PlaceMark>> lookupRoute(List<TrackPoint> pts,
    {List<PlaceMark> known = const [],
    int maxLookups = 50,
    void Function(int done, int total)? progress,
    bool Function()? alive}) async {
  if (pts.isEmpty) return [...known];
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
  // Bỏ mẫu nằm gần chỗ đã biết tên đường (trong vòng 200 m)
  final withStreet = known.where((m) => m.street.isNotEmpty).toList();
  final todo = [
    for (final s in samples)
      if (!withStreet.any((m) => dist(LatLng(m.lat, m.lng), LatLng(pts[s.$1].lat, pts[s.$1].lng)) < 200)) s
  ];
  if (todo.isEmpty) return [...known];
  final step = todo.length > maxLookups ? todo.length / maxLookups : 1.0;
  final picked = [for (var k = 0.0; k < todo.length; k += step) todo[k.floor()]];
  if (picked.last != todo.last && picked.length < maxLookups + 1) picked.add(todo.last);

  final found = <PlaceMark>[];
  var done = 0;
  progress?.call(0, picked.length);
  for (var n = 0; n < picked.length; n += 4) {
    if (alive != null && !alive()) break;
    final batch = picked.sublist(n, n + 4 > picked.length ? picked.length : n + 4);
    final res = await Future.wait([
      for (final (i, _) in batch) Geo.lookup(pts[i].lat, pts[i].lng, needStreet: true),
    ]);
    for (var k = 0; k < batch.length; k++) {
      final r = res[k];
      if (r == null) continue;
      final (i, dd) = batch[k];
      final p = pts[i];
      found.add(PlaceMark(r.ward, r.province, dd / 1000, p.lat, p.lng, p.time, r.street));
    }
    done += batch.length;
    progress?.call(done, picked.length);
  }
  return mergeMarks(known, found);
}

/// Gộp hai danh sách mốc, xếp theo km, bỏ mốc trùng liền kề.
List<PlaceMark> mergeMarks(List<PlaceMark> a, List<PlaceMark> b) {
  final all = [...a, ...b]..sort((x, y) => x.km.compareTo(y.km));
  final out = <PlaceMark>[];
  for (final m in all) {
    if (out.isNotEmpty) {
      final l = out.last;
      if (l.ward == m.ward && l.province == m.province && (m.street.isEmpty || l.street == m.street)) continue;
    }
    out.add(m);
  }
  return out;
}
