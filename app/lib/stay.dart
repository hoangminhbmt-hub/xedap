import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fc_place.dart';
import 'poi.dart';
import 'weather.dart' show getJson;

/// Mục Du lịch: chỗ ở quanh nơi muốn đạp xe (dữ liệu OpenStreetMap), đường đạp xe về chỗ ở
/// (BRouter), và link sang trang đặt phòng. App KHÔNG có giá, phòng trống, điểm đánh giá.
class Stay {
  final String name, type; // type: thẻ tourism của OpenStreetMap
  final double lat, lng;
  final String? phone;
  const Stay(this.name, this.type, this.lat, this.lng, {this.phone});

  LatLng get pos => LatLng(lat, lng);
  bool get isHotel => type == 'hotel';
  String get typeText => switch (type) {
    'hotel' => 'Khách sạn',
    'apartment' => 'Căn hộ',
    'chalet' => 'Nhà nguyên căn',
    'hostel' => 'Nhà nghỉ (hostel)',
    _ => 'Nhà nghỉ',
  };

  bool same(Stay o) =>
      name == o.name &&
      (lat - o.lat).abs() < 0.0005 &&
      (lng - o.lng).abs() < 0.0005;

  Map<String, dynamic> toJson() => {
    'n': name,
    't': type,
    'a': lat,
    'o': lng,
    if (phone != null) 'p': phone,
  };
  factory Stay.fromJson(Map<String, dynamic> j) => Stay(
    j['n'] as String,
    j['t'] as String,
    (j['a'] as num).toDouble(),
    (j['o'] as num).toDouble(),
    phone: j['p'] as String?,
  );
}

const _dist = Distance();

/// Khoảng cách đường chim bay (mét)
double straight(LatLng a, LatLng b) => _dist(a, b);

/// 640 -> "0,6 km"
String kmText(double m) =>
    '${(m / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';

List<Stay> parseStays(List elements) {
  final out = <Stay>[];
  for (final e in elements) {
    final m = (e as Map).cast<String, dynamic>();
    final t = (m['tags'] as Map?)?.cast<String, dynamic>() ?? {};
    final name = ((t['name:vi'] ?? t['name']) as String? ?? '').trim();
    final c = (m['center'] as Map?)?.cast<String, dynamic>();
    final lat = ((m['lat'] ?? c?['lat']) as num?)?.toDouble();
    final lng = ((m['lon'] ?? c?['lon']) as num?)?.toDouble();
    if (name.isEmpty || lat == null || lng == null) continue;
    final ph =
        (t['phone'] ?? t['contact:phone'] ?? t['contact:mobile']) as String?;
    // nhiều số cách nhau bằng ; -> lấy số đầu, chỉ giữ chữ số và dấu +
    final phone = ph
        ?.split(RegExp('[;,/]'))
        .first
        .replaceAll(RegExp(r'[^0-9+]'), '');
    final s = Stay(
      name,
      t['tourism'] as String? ?? 'hotel',
      lat,
      lng,
      phone: phone == null || phone.length < 8 ? null : phone,
    );
    // cùng tên, cách < 100 m: một chỗ được vẽ 2 lần (điểm + toà nhà)
    final k = out.indexWhere(
      (x) =>
          unaccent(x.name).toLowerCase() == unaccent(name).toLowerCase() &&
          straight(x.pos, s.pos) < 100,
    );
    if (k < 0) {
      out.add(s);
    } else if (out[k].phone == null && s.phone != null) {
      out[k] = s;
    }
  }
  return out;
}

/// Chỗ ở quanh [c] trong [radius] mét. null = không tải được.
Future<List<Stay>?> fetchStays(LatLng c, {int radius = 5000}) async {
  final e = await overpass(
    '[out:json][timeout:25];nwr(around:$radius,'
    '${c.latitude.toStringAsFixed(5)},${c.longitude.toStringAsFixed(5)})[name]'
    '[tourism~"^(hotel|guest_house|hostel|motel|apartment|chalet)\$"];'
    'out center tags 1500;',
  );
  return e == null ? null : parseStays(e);
}

enum StayFilter { all, hotel, other }

/// Lọc theo khoảng cách, loại; gần nhất lên đầu
List<(Stay, double)> nearest(
  List<Stay> all,
  LatLng from, {
  required int radius,
  StayFilter filter = StayFilter.all,
}) => [
  for (final s in all)
    if (filter == StayFilter.all || s.isHotel == (filter == StayFilter.hotel))
      (s, straight(from, s.pos)),
].where((x) => x.$2 <= radius).toList()..sort((a, b) => a.$2.compareTo(b.$2));

/// Đường đạp xe
class BikeRoute {
  final List<LatLng> points;
  final double meters, climb;
  const BikeRoute(this.points, this.meters, this.climb);

  /// Phút ước tính: 14 km/h trên đường bằng, thêm 1 phút cho mỗi 10 m leo
  int get minutes =>
      (meters / 1000 / 14 * 60 + climb / 10).ceil().clamp(1, 9999);
}

BikeRoute? parseRoute(Map<String, dynamic>? j) {
  try {
    final f = (j!['features'] as List).first as Map;
    final p = f['properties'] as Map;
    final pts = [
      for (final c in (f['geometry'] as Map)['coordinates'] as List)
        LatLng(((c as List)[1] as num).toDouble(), (c[0] as num).toDouble()),
    ];
    if (pts.length < 2) return null;
    return BikeRoute(
      pts,
      double.parse('${p['track-length']}'),
      double.tryParse('${p['filtered ascend']}') ?? 0,
    );
  } catch (_) {
    return null;
  }
}

Future<BikeRoute?> fetchRoute(LatLng a, LatLng b) async {
  String p(LatLng x) =>
      '${x.longitude.toStringAsFixed(6)},${x.latitude.toStringAsFixed(6)}';
  return parseRoute(
    await getJson(
      Uri.https('brouter.de', '/brouter', {
        'lonlats': '${p(a)}|${p(b)}',
        'profile': 'trekking',
        'alternativeidx': '0',
        'format': 'geojson',
      }),
    ),
  );
}

// ---------------- Số km đường đi của cả danh sách ----------------

/// Đọc trả lời của máy chủ: số mét từ nơi đạp xe đến từng chỗ (null = không có đường tới).
/// Trả về null khi trả lời hỏng hoặc thiếu.
List<double?>? parseRoadTable(Map<String, dynamic>? j, int n) {
  try {
    final row = (j!['distances'] as List).first as List;
    if (j['code'] != 'Ok' || row.length != n + 1) return null;
    return [for (final x in row.skip(1)) (x as num?)?.toDouble()];
  } catch (_) {
    return null;
  }
}

/// Số mét đường xe đạp từ [from] đến từng nơi, hỏi gộp một lần (tối đa [roadBatch] nơi).
/// Hỏi nhiều lần liền nhau thì máy chủ giữ lại khoảng 10 giây, nên đừng chia nhỏ.
const roadBatch = 300;
Future<List<double?>?> fetchRoadTable(LatLng from, List<LatLng> to) async {
  String p(LatLng x) =>
      '${x.longitude.toStringAsFixed(5)},${x.latitude.toStringAsFixed(5)}';
  return parseRoadTable(
    await getJson(
      Uri.https(
        'routing.openstreetmap.de',
        '/routed-bike/table/v1/driving/${[from, ...to].map(p).join(';')}',
        {'sources': '0', 'annotations': 'distance'},
      ),
      seconds: 25,
    ),
    to.length,
  );
}

/// Xếp gần trước theo đúng số km đang hiện: đường đi, chưa có thì chim bay
List<(Stay, double)> byShownKm(
  List<(Stay, double)> l,
  double? Function(Stay s) road,
) => [...l]..sort((a, b) => (road(a.$1) ?? a.$2).compareTo(road(b.$1) ?? b.$2));

/// Địa điểm dọc đường kèm khoảng cách từ nơi xuất phát, xếp theo thứ tự gặp trên đường.
List<(Poi, double)> alongRoute(
  List<Poi> pois,
  List<LatLng> pts, {
  int max = 10,
}) {
  final cum = <double>[0];
  for (var i = 1; i < pts.length; i++) {
    cum.add(cum.last + straight(pts[i - 1], pts[i]));
  }
  // danh sách đã xếp nổi bật trước -> lấy [max] cái đầu (bỏ khách sạn), rồi xếp theo đường
  final l = pois.where((p) => p.icon != '🏨').take(max).toList()
    ..sort((a, b) => a.idx.compareTo(b.idx));
  return [for (final p in l) (p, cum[p.idx.clamp(0, cum.length - 1)])];
}

// ---------------- Tìm địa danh (hồ, bãi biển, thành phố…) ----------------

/// "Hồ Xuân Hương, Đà Lạt, Lâm Đồng"; "Bãi Sau, Vũng Tàu, Thành phố Hồ Chí Minh"
String spotArea(Map<String, dynamic> p) {
  String s(String k) => (p[k] as String? ?? '').trim();
  final state = s('state');
  // thành phố trực thuộc trung ương không có "state": khu vực nằm ở "district"
  final l = state.isEmpty
      ? [s('district'), s('city')]
      : [s('city').isNotEmpty ? s('city') : s('county'), state];
  return l.where((x) => x.isNotEmpty).toSet().join(', ');
}

List<FcPlace> parseSpots(Map<String, dynamic>? j) {
  final main = <FcPlace>[], streets = <FcPlace>[];
  for (final f in (j?['features'] as List?) ?? const []) {
    final p = ((f as Map)['properties'] as Map).cast<String, dynamic>();
    final c = (f['geometry'] as Map)['coordinates'] as List;
    final name = (p['name'] as String? ?? '').trim();
    if (name.isEmpty || p['countrycode'] != 'VN') continue;
    final area = spotArea(p);
    final x = FcPlace(
      area.isEmpty ? name : '$name, $area',
      (c[1] as num).toDouble(),
      (c[0] as num).toDouble(),
    );
    if ([...main, ...streets].any((e) => e.name == x.name)) continue;
    (p['osm_key'] == 'highway' ? streets : main).add(x); // tên đường xếp sau
  }
  return [...main, ...streets];
}

/// Tìm địa danh ở Việt Nam. null = mất mạng.
Future<List<FcPlace>?> searchSpots(String q) async {
  q = q.trim();
  if (q.length < 2) return const [];
  final j = await getJson(
    Uri.https('photon.komoot.io', '/api', {
      'q': q,
      'limit': '10',
      'bbox': '102,8,110,23.5',
    }),
  );
  final l = parseSpots(j).take(8).toList();
  return l.isNotEmpty ? l : searchPlaces(q); // dự phòng: tra tên thành phố
}

/// Tên thành phố / khu vực của chỗ ở, để link đặt phòng tìm đúng ("Đà Lạt")
Future<String?> townOf(LatLng c) async {
  final j = await getJson(
    Uri.https('photon.komoot.io', '/reverse', {
      'lat': '${c.latitude}',
      'lon': '${c.longitude}',
    }),
  );
  final f = (j?['features'] as List?) ?? const [];
  if (f.isEmpty) return null;
  if (c.latitude < 9 && c.longitude > 106) return 'Côn Đảo';
  final a = townName(
    ((f.first as Map)['properties'] as Map).cast<String, dynamic>(),
  );
  return a.isEmpty ? null : a;
}

/// Thành phố, thị xã cũ đã nhập vào thành phố lớn: trang đặt phòng vẫn gọi tên cũ
const _oldTowns = {
  'Vũng Tàu', 'Bà Rịa', 'Thủ Dầu Một', 'Dĩ An', 'Hội An', //
  'Tam Kỳ', 'Sóc Trăng', 'Vị Thanh', 'Hải Dương', 'Chí Linh',
};

/// Tên thành phố mà trang đặt phòng hiểu: "Cần Thơ" chứ không phải quận "Ninh Kiều"
String townName(Map<String, dynamic> p) {
  String s(String k) => (p[k] as String? ?? '').trim();
  if (_oldTowns.contains(s('district'))) return s('district');
  if (s('city').isNotEmpty) return s('city').replaceFirst('Thành phố ', '');
  final ward = s('county')
      .split(' - ')
      .last
      .replaceFirst(RegExp('^(Phường|Xã|Thị trấn|Đặc khu) '), '');
  if (ward.isNotEmpty) return ward;
  return s('state').replaceFirst('Thành phố ', '');
}

// ---------------- Link đặt phòng ----------------

enum BookSite { agoda, google, booking, traveloka }

/// Tên để tìm: "Khách sạn Sammy Đà Lạt" (tên quá trơ thì thêm chữ Khách sạn)
String bookQuery(Stay s, String town) {
  final name = s.name.replaceFirst(
    RegExp(r'^ks[. ]+', caseSensitive: false),
    'Khách sạn ',
  );
  final n = unaccent(name).toLowerCase();
  final clear = RegExp(
    'hotel|khach san|hostel|homestay|villa|resort|nha nghi|motel|house|apartment|can ho|inn',
  ).hasMatch(n);
  return [
    if (!clear) s.isHotel ? 'Khách sạn' : 'Nhà nghỉ',
    name,
    if (town.isNotEmpty && !n.contains(unaccent(town).toLowerCase())) town,
  ].join(' ');
}

/// Booking.com báo 0 chỗ khi tên có chữ "Khách sạn", "Nhà nghỉ": gửi không dấu kiểu
/// "International Hotel Can Tho"; nhà nghỉ thì chỉ gửi tên và thành phố.
String bookingQuery(Stay s, String town) {
  final all = unaccent(s.name);
  final kind = RegExp(r'\bkhach san\b|^ks\b\.?', caseSensitive: false);
  final bare = all
      .replaceAll(kind, ' ')
      .replaceAll(
        RegExp(
          r'\b(nha nghi|nha tro|nha hang|nha khach)\b',
          caseSensitive: false,
        ),
        ' ',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceFirst(RegExp(r'^[-–,. ]+'), '')
      .trim();
  final n = bare.toLowerCase();
  final hotel =
      (s.isHotel || kind.hasMatch(all)) &&
      !RegExp('hotel|hostel|homestay|villa|resort|motel|house|apartment|inn\\b')
          .hasMatch(n);
  final t = unaccent(town);
  return [
    if (bare.isNotEmpty) bare,
    if (hotel) 'Hotel',
    if (t.isNotEmpty && !n.contains(t.toLowerCase())) t,
  ].join(' ');
}

String isoDay(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Trang tìm kiếm DuckDuckGo tắt quảng cáo (k1=-1), vùng Việt Nam, chữ tiếng Việt
Uri _noAds(String q) => Uri.https('duckduckgo.com', '/', {
  'q': q,
  'k1': '-1',
  'kl': 'vn-vi',
  'kad': 'vi_VN',
});

/// Đã thử 12/2026: Booking.com nhận tên + ngày + số người; Google nhận tên (chọn ngày ở trang đó);
/// Agoda, Traveloka không nhận tên khách sạn từ ngoài -> tìm trang của khách sạn qua DuckDuckGo.
/// Đừng dùng Google cho hai trang này: trên điện thoại luôn có quảng cáo khách sạn khác ở đầu (kể cả udm=14).
/// Đừng gửi toạ độ sang Booking: chỗ hết phòng bị ẩn, chỗ bên cạnh đứng đầu, dễ đặt nhầm.
Uri bookLink(BookSite site, Stay s, String town, Trip t) {
  final q = bookQuery(s, town);
  return switch (site) {
    BookSite.booking => Uri.https('www.booking.com', '/searchresults.vi.html', {
      'ss': bookingQuery(s, town),
      'checkin': isoDay(t.from),
      'checkout': isoDay(t.to),
      'group_adults': '${t.guests}',
      'no_rooms': '${(t.guests / 2).ceil()}',
      'group_children': '0',
    }),
    BookSite.google => Uri.https('www.google.com', '/travel/search', {
      'q': q,
      'hl': 'vi',
    }),
    BookSite.agoda => _noAds('$q site:agoda.com'),
    BookSite.traveloka => _noAds('$q site:traveloka.com'),
  };
}

// ---------------- Lựa chọn của người dùng (lưu trong máy) ----------------

/// Phòng người dùng báo là đã đặt (app không tự biết việc đặt và trả tiền)
class Booked {
  final Stay stay;
  final DateTime from;
  final int nights, guests;
  const Booked(this.stay, this.from, this.nights, this.guests);
  DateTime get to => DateTime(from.year, from.month, from.day + nights);

  Map<String, dynamic> toJson() => {
    's': stay.toJson(),
    'f': isoDay(from),
    'n': nights,
    'g': guests,
  };
  factory Booked.fromJson(Map<String, dynamic> j) => Booked(
    Stay.fromJson((j['s'] as Map).cast<String, dynamic>()),
    DateTime.parse(j['f'] as String),
    j['n'] as int,
    j['g'] as int,
  );
}

class Trip {
  FcPlace? place; // nơi muốn đạp xe
  int radius; // mét
  StayFilter filter;
  DateTime from;
  int nights, guests;
  List<Stay> saved;
  List<Booked> booked; // gần ngày nhất trước
  Trip({
    this.place,
    this.radius = 3000,
    this.filter = StayFilter.all,
    required this.from,
    this.nights = 1,
    this.guests = 2,
    this.saved = const [],
    this.booked = const [],
  });

  DateTime get to => DateTime(from.year, from.month, from.day + nights);

  static DateTime tomorrow(DateTime now) =>
      DateTime(now.year, now.month, now.day + 1);

  /// Bản đang dùng (màn Tìm chỗ ở và phần đồng bộ sửa chung một bản)
  static Trip? live;
  static bool broken = false; // đọc dữ liệu trên máy bị lỗi
  static final changes = ValueNotifier(0);

  static Future<Trip> load([DateTime? now]) async =>
      live = await _read(now ?? DateTime.now());

  static Future<Trip> _read(DateTime now) async {
    final p = await SharedPreferences.getInstance();
    try {
      final j = jsonDecode(p.getString('trip') ?? '{}') as Map<String, dynamic>;
      var from = DateTime.tryParse(j['from'] as String? ?? '');
      // ngày cũ đã qua -> ngày mai
      if (from == null ||
          from.isBefore(DateTime(now.year, now.month, now.day))) {
        from = tomorrow(now);
      }
      return Trip(
        place: j['place'] == null
            ? null
            : FcPlace.fromJson((j['place'] as Map).cast<String, dynamic>()),
        radius: j['radius'] as int? ?? 3000,
        filter: StayFilter.values[(j['filter'] as int? ?? 0).clamp(0, 2)],
        from: from,
        nights: j['nights'] as int? ?? 1,
        guests: j['guests'] as int? ?? 2,
        saved: [
          for (final x in (j['saved'] as List?) ?? const [])
            Stay.fromJson((x as Map).cast<String, dynamic>()),
        ],
        booked:
            [
                  for (final x in (j['booked'] as List?) ?? const [])
                    Booked.fromJson((x as Map).cast<String, dynamic>()),
                  // qua ngày trả phòng thì tự bỏ
                ]
                .where(
                  (b) =>
                      !b.to.isBefore(DateTime(now.year, now.month, now.day)),
                )
                .toList(),
      );
    } catch (_) {
      broken = true;
      return Trip(from: tomorrow(now));
    }
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      'trip',
      jsonEncode({
        if (place != null) 'place': place!.toJson(),
        'radius': radius,
        'filter': filter.index,
        'from': isoDay(from),
        'nights': nights,
        'guests': guests,
        'saved': [for (final s in saved) s.toJson()],
        'booked': [for (final b in booked) b.toJson()],
      }),
    );
    changes.value++;
  }

  Booked? bookedAt(Stay s) => booked.where((b) => b.stay.same(s)).firstOrNull;

  /// Đánh dấu đã đặt với ngày và số người đang chọn
  void book(Stay s) => booked = [
    ...booked.where((b) => !b.stay.same(s)),
    Booked(s, from, nights, guests),
  ]..sort((a, b) => a.from.compareTo(b.from));
  void unbook(Stay s) => booked = booked.where((b) => !b.stay.same(s)).toList();

  bool isSaved(Stay s) => saved.any(s.same);
  void toggle(Stay s) => saved = isSaved(s)
      ? saved.where((x) => !x.same(s)).toList()
      : [s, ...saved].take(30).toList();
}
