import 'dart:convert';
import 'dart:io';

import 'package:latlong2/latlong.dart';

import 'models.dart';
import 'places.dart';
import 'storage.dart';

/// Địa điểm nổi bật dọc cung đường (chợ, trường, chùa, bệnh viện…), lấy từ OpenStreetMap.
class Poi {
  final String name, icon;
  final int prio; // 1 = nổi bật nhất
  final double lat, lng;
  final int idx; // vị trí gần nhất trên đường đi (để rải đều)
  const Poi(this.name, this.icon, this.prio, this.lat, this.lng, this.idx);

  Map<String, dynamic> toJson() => {'n': name, 'i': icon, 'p': prio, 'a': lat, 'o': lng, 'x': idx};
  factory Poi.fromJson(Map<String, dynamic> j) => Poi(
        j['n'] as String,
        j['i'] as String,
        j['p'] as int,
        (j['a'] as num).toDouble(),
        (j['o'] as num).toDouble(),
        (j['x'] as int?) ?? 0,
      );
}

/// (biểu tượng, mức nổi bật) theo thẻ OpenStreetMap; null = bỏ qua
(String, int)? _kind(Map<String, dynamic> t) {
  final a = t['amenity'], tr = t['tourism'], l = t['leisure'], s = t['shop'];
  if (t['historic'] != null) return ('🏛', 1);
  switch (tr) {
    case 'attraction' || 'viewpoint':
      return ('📸', 1);
    case 'museum':
      return ('🏛', 1);
    case 'hotel':
      return ('🏨', 3);
  }
  switch (a) {
    case 'marketplace':
      return ('🛒', 1);
    case 'hospital':
      return ('🏥', 1);
    case 'university' || 'college':
      return ('🎓', 1);
    case 'bus_station':
      return ('🚌', 1);
    case 'townhall':
      return ('🏢', 2);
    case 'place_of_worship':
      return (t['religion'] == 'christian' ? '⛪' : '🛕', 2);
    case 'school':
      return ('🏫', 2);
    case 'fuel':
      return ('⛽', 2);
    case 'police' || 'post_office' || 'bank':
      return ('🏢', 3);
    case 'cafe':
      return ('☕', 4);
    case 'restaurant':
      return ('🍜', 4);
  }
  if (l == 'park') return ('🌳', 1);
  if (l == 'stadium') return ('🏟', 1);
  if (t['natural'] == 'water') return ('💧', 1);
  if (s == 'mall' || s == 'supermarket') return ('🛍', 2);
  return null;
}

const _servers = [
  'overpass.kumi.systems',
  'overpass.private.coffee',
  'overpass-api.de',
];

/// Tìm địa điểm cách đường đi dưới [radius] m. null = không tải được (thử lại sau).
Future<List<Poi>?> fetchPois(List<LatLng> route, {int radius = 70}) async {
  if (route.length < 2) return const [];
  // Bớt điểm: tối đa ~120 điểm cho câu hỏi gọn
  final step = route.length > 120 ? route.length / 120 : 1.0;
  final pts = [for (var k = 0.0; k < route.length; k += step) route[k.floor()], route.last];
  final coords = pts.map((p) => '${p.latitude.toStringAsFixed(5)},${p.longitude.toStringAsFixed(5)}').join(',');
  final a = 'around:$radius,$coords';
  final q = '[out:json][timeout:25];('
      'nwr($a)[name][amenity~"^(marketplace|hospital|university|college|school|bus_station|townhall|'
      'place_of_worship|fuel|police|post_office|bank|cafe|restaurant)\$"];'
      'nwr($a)[name][tourism~"^(attraction|museum|viewpoint|hotel)\$"];'
      'nwr($a)[name][historic];'
      'nwr($a)[name][leisure~"^(park|stadium)\$"];'
      'nwr($a)[name][shop~"^(mall|supermarket)\$"];'
      'nwr($a)[name][natural=water];'
      ');out center tags 300;';

  for (final host in _servers) {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.postUrl(Uri.https(host, '/api/interpreter'));
      req.headers.set(HttpHeaders.userAgentHeader, 'HanhTrinh/1.5 (Android app)');
      req.headers.contentType = ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
      req.write('data=${Uri.encodeQueryComponent(q)}');
      final res = await req.close().timeout(const Duration(seconds: 35));
      if (res.statusCode != 200) continue;
      final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
      return _parse((j['elements'] as List?) ?? [], route);
    } catch (_) {
      // thử máy chủ khác
    } finally {
      client.close(force: true);
    }
  }
  return null;
}

List<Poi> _parse(List elements, List<LatLng> route) {
  const dist = Distance();
  final seen = <String>{};
  final out = <Poi>[];
  for (final e in elements) {
    final m = e as Map<String, dynamic>;
    final t = (m['tags'] as Map?)?.cast<String, dynamic>() ?? {};
    final name = (t['name:vi'] ?? t['name']) as String?;
    if (name == null || name.trim().isEmpty) continue;
    final k = _kind(t);
    if (k == null) continue;
    final c = (m['center'] as Map?)?.cast<String, dynamic>();
    final lat = ((m['lat'] ?? c?['lat']) as num?)?.toDouble();
    final lng = ((m['lon'] ?? c?['lon']) as num?)?.toDouble();
    if (lat == null || lng == null) continue;
    if (!seen.add(name.trim().toLowerCase())) continue;
    // điểm gần nhất trên đường đi
    final p = LatLng(lat, lng);
    var best = 0;
    var bestD = double.infinity;
    final step = route.length > 400 ? route.length ~/ 400 : 1;
    for (var i = 0; i < route.length; i += step) {
      final d = dist(route[i], p);
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    out.add(Poi(name.trim(), k.$1, k.$2, lat, lng, best));
  }
  return _order(out, route.length);
}

/// Sắp theo mức nổi bật; cùng mức thì rải đều dọc đường (mỗi đoạn lấy một cái rồi vòng lại).
List<Poi> _order(List<Poi> pois, int n) {
  final out = <Poi>[];
  for (var prio = 1; prio <= 4; prio++) {
    final buckets = <int, List<Poi>>{};
    for (final p in pois.where((p) => p.prio == prio)) {
      buckets.putIfAbsent(n <= 1 ? 0 : p.idx * 10 ~/ n, () => []).add(p);
    }
    final keys = buckets.keys.toList()..sort();
    var added = true;
    while (added) {
      added = false;
      for (final k in keys) {
        final b = buckets[k]!;
        if (b.isNotEmpty) {
          out.add(b.removeAt(0));
          added = true;
        }
      }
    }
  }
  return out.take(80).toList();
}

/// Nhãn địa điểm, theo thứ tự ưu tiên (bộ xếp nhãn sẽ bỏ cái nào chạm nhau).
List<MapLabel> poiLabels(List<Poi>? pois) => [
      for (final p in pois ?? const <Poi>[])
        MapLabel(LatLng(p.lat, p.lng), '${p.icon} ${p.name}', LabelKind.poi),
    ];

/// Bổ sung cho chuyến đã lưu: tên đường (nếu thiếu) và địa điểm (nếu chưa tìm).
class Enrich {
  static final _running = <String, Future<Ride>>{};

  static bool needed(Ride r) =>
      r.points.length > 10 && (r.pois == null || streetsOf(r.places).length < 2 && !r.streetsTried);

  /// Chạy một lần cho mỗi chuyến (gọi lại khi đang chạy thì dùng chung kết quả)
  static Future<Ride> run(Ride r, {void Function(String msg)? progress}) =>
      _running[r.id] ??= _run(r, progress).whenComplete(() => _running.remove(r.id));

  static Future<Ride> _run(Ride r, void Function(String)? progress) async {
    var out = r;
    var changed = false;
    if (streetsOf(r.places).length < 2 && !r.streetsTried) {
      final marks = await lookupRoute(r.points,
          progress: (n, t) => progress?.call('Đang tra tên đường $n/$t…'));
      out = out.copyWith(
          places: streetsOf(marks).length > streetsOf(r.places).length ? marks : null,
          streetsTried: true);
      changed = true;
    }
    if (r.pois == null) {
      progress?.call('Đang tìm địa điểm dọc đường…');
      final p = await fetchPois(out.latLngs);
      if (p != null) {
        out = out.copyWith(pois: p);
        changed = true;
      }
    }
    if (changed) await RideStore.save(out);
    return out;
  }
}
