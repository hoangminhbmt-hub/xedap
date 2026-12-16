import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart' show Locale;
import 'package:geocoding/geocoding.dart';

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
