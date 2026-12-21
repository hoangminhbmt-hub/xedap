import 'weather.dart' show getJson;

/// Nơi xem dự báo (đi du lịch). null trong Cài đặt = vị trí điện thoại.
class FcPlace {
  final String name; // "Đà Lạt, Lam Dong"
  final double lat, lng;
  const FcPlace(this.name, this.lat, this.lng);

  /// Tên ngắn (trước dấu phẩy) cho tiêu đề lời nhắc: "Đà Lạt"
  String get short => name.split(',').first.trim();

  bool same(FcPlace o) =>
      (lat - o.lat).abs() < 0.005 && (lng - o.lng).abs() < 0.005;

  Map<String, dynamic> toJson() => {'n': name, 'a': lat, 'o': lng};
  factory FcPlace.fromJson(Map<String, dynamic> j) => FcPlace(
    j['n'] as String,
    (j['a'] as num).toDouble(),
    (j['o'] as num).toDouble(),
  );
}

const _from =
    'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ'
    'ÀÁẠẢÃÂẦẤẬẨẪĂẰẮẶẲẴÈÉẸẺẼÊỀẾỆỂỄÌÍỊỈĨÒÓỌỎÕÔỒỐỘỔỖƠỜỚỢỞỠÙÚỤỦŨƯỪỨỰỬỮỲÝỴỶỸĐÐ';
const _to =
    'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd'
    'AAAAAAAAAAAAAAAAAEEEEEEEEEEEIIIIIOOOOOOOOOOOOOOOOOUUUUUUUUUUUYYYYYDD';

/// Bỏ dấu tiếng Việt: "Đà Lạt" -> "Da Lat"
String unaccent(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    final i = _from.indexOf(c);
    b.write(i < 0 ? c : _to[i]);
  }
  return b.toString();
}

/// Kết quả tra cứu Open-Meteo -> danh sách nơi (Việt Nam trước, thành phố / thị xã trước)
/// [hint]: phần chữ bị bỏ khi tìm lại (thường là tên tỉnh) – nơi có tỉnh khớp được xếp lên đầu.
List<FcPlace> parseGeocode(
  List<Map<String, dynamic>> results, {
  String hint = '',
}) {
  final h = unaccent(hint).toLowerCase().trim();
  final seen = <FcPlace>[];
  final scored = <(int, int, FcPlace)>[];
  var k = 0;
  for (final r in results) {
    final name = (r['name'] as String? ?? '').replaceAll('Ð', 'Đ');
    if (name.isEmpty || r['latitude'] == null) continue;
    final admin = (r['admin1'] as String? ?? '').replaceAll('Ð', 'Đ');
    final cc = r['country_code'] as String? ?? '';
    final p = FcPlace(
      [
        name,
        if (admin.isNotEmpty && admin != name) admin,
        if (cc != 'VN' && cc.isNotEmpty) cc,
      ].join(', '),
      (r['latitude'] as num).toDouble(),
      (r['longitude'] as num).toDouble(),
    );
    if (seen.any((e) => e.same(p) || e.name == p.name))
      continue; // trùng chỗ hoặc trùng tên
    seen.add(p);
    final fc = r['feature_code'] as String? ?? '';
    final a = unaccent(admin).toLowerCase();
    final hit =
        h.isNotEmpty && a.isNotEmpty && (a.contains(h) || h.contains(a));
    final rank =
        (hit ? 0 : 4) + (cc == 'VN' ? 0 : 2) + (fc.startsWith('PPL') ? 0 : 1);
    scored.add((rank, k++, p));
  }
  scored.sort(
    (a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2),
  );
  return [for (final s in scored) s.$3];
}

/// Các lần tìm thử: dịch vụ chỉ nhận tên MỘT nơi, nên gõ kèm tỉnh ("Bù Đăng Bình Phước",
/// "Bù Đăng, Bình Phước") thì bỏ dần chữ ở cuối: (tên tìm, phần bị bỏ).
List<(String, String)> searchTries(String q) {
  final parts = q.split(',');
  final rest = parts.skip(1).join(' ').trim();
  final words = parts.first
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  return [
    // tên nhiều chữ thì giữ ít nhất 2 chữ (một chữ như "Bù" ra kết quả lung tung)
    for (var n = words.length; n >= (words.length >= 2 ? 2 : 1); n--)
      if (words.take(n).join(' ').length >= 2)
        (
          words.take(n).join(' '),
          [...words.skip(n), if (rest.isNotEmpty) rest].join(' '),
        ),
  ];
}

/// Tìm nơi theo tên (cần mạng). Tìm cả tên có dấu và không dấu (dữ liệu thường không dấu);
/// không ra thì bỏ dần chữ ở cuối (tên tỉnh) rồi tìm lại.
Future<List<FcPlace>?> searchPlaces(String q) async {
  q = q.trim();
  if (q.length < 2) return const [];
  var offline = true;
  for (final (name, hint) in searchTries(q)) {
    final r = await _search(name, hint);
    if (r != null) offline = false;
    if (r != null && r.isNotEmpty) return r;
  }
  return offline ? null : const [];
}

Future<List<FcPlace>?> _search(String q, String hint) async {
  Future<Map<String, dynamic>?> one(String name) => getJson(
    Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
      'name': name,
      'count': '8',
      'language': 'vi',
    }),
  );
  final plain = unaccent(q);
  final res = await Future.wait([one(q), if (plain != q) one(plain)]);
  if (res.every((r) => r == null)) return null; // mất mạng
  return parseGeocode([
    for (final r in res)
      for (final x in (r?['results'] as List?) ?? const [])
        (x as Map).cast<String, dynamic>(),
  ], hint: hint).take(8).toList();
}
