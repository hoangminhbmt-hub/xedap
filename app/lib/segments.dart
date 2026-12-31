import 'dart:math';

import 'package:latlong2/latlong.dart';

import 'format.dart';
import 'models.dart';
import 'places.dart';

/// Một đoạn đường: quãng đi trên cùng một con đường, từ chỗ rẽ vào tới chỗ rẽ ra.
class Segment {
  final String name;
  final double startM, endM;
  final LatLng mid; // giữa khúc thẳng dài nhất của đoạn – chỗ đặt chấm / nhãn
  const Segment(this.name, this.startM, this.endM, this.mid);
  double get meters => endM - startM;
}

/// Quãng đường cộng dồn tới từng điểm (mét)
List<double> cumulative(List<LatLng> pts) {
  const dist = Distance();
  final c = List<double>.filled(pts.length, 0);
  for (var i = 1; i < pts.length; i++) {
    c[i] = c[i - 1] + dist(pts[i - 1], pts[i]);
  }
  return c;
}

int _indexAt(List<double> cum, double m) {
  var lo = 0, hi = cum.length - 1;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (cum[mid] < m) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo;
}

/// Độ đổi hướng (0..180) tại điểm i: so hướng ~[span] m trước với ~[span] m sau
double _turnAt(List<LatLng> pts, List<double> cum, int i, {double span = 40}) {
  const dist = Distance();
  final a = _indexAt(cum, max(0, cum[i] - span)),
      b = _indexAt(cum, cum[i] + span);
  if (a >= i || b <= i) return 0;
  var d =
      (dist.bearing(pts[a], pts[i]) - dist.bearing(pts[i], pts[b])).abs() % 360;
  return d > 180 ? 360 - d : d;
}

/// Chỗ đặt chấm km: giữa khúc thẳng dài nhất trong đoạn [s, e] (cắt ở chỗ rẽ ≥ 35°).
/// Đoạn ngoằn ngoèo (khúc dài nhất < 1/3 đoạn) thì lấy điểm nửa quãng đường.
LatLng straightMid(List<LatLng> pts, List<double> cum, double s, double e) {
  final i0 = _indexAt(cum, s), i1 = _indexAt(cum, e);
  var runStart = cum[i0], bestA = s, bestB = s;
  var inTurn = false;
  for (var i = i0; i <= i1; i++) {
    final turn = i > i0 && i < i1 && _turnAt(pts, cum, i) >= 35;
    if (turn && !inTurn) {
      if (cum[i] - runStart > bestB - bestA)
        (bestA, bestB) = (runStart, cum[i]);
    }
    if (!turn && inTurn) runStart = cum[i];
    inTurn = turn;
  }
  final end = min(cum[i1], e);
  if (!inTurn && end - runStart > bestB - bestA)
    (bestA, bestB) = (runStart, end);
  final at = bestB - bestA >= (e - s) / 3 ? (bestA + bestB) / 2 : (s + e) / 2;
  return pointAt(pts, cum, at);
}

/// Điểm trên lộ trình tại quãng [m] mét (nội suy giữa hai điểm GPS – điểm thưa vẫn đúng chỗ)
LatLng pointAt(List<LatLng> pts, List<double> cum, double m) {
  final j = _indexAt(cum, m);
  if (j == 0) return pts.first;
  final span = cum[j] - cum[j - 1];
  if (span <= 0) return pts[j];
  final t = ((m - cum[j - 1]) / span).clamp(0.0, 1.0);
  final a = pts[j - 1], b = pts[j];
  return LatLng(
    a.latitude + (b.latitude - a.latitude) * t,
    a.longitude + (b.longitude - a.longitude) * t,
  );
}

/// Chia lộ trình thành các đoạn theo tên đường đã tra ([marks]: mốc nơi đổi đường/phường).
/// Mốc lẻ (tra nhầm sang đường cắt ngang, đoạn < 300 m kẹp giữa hai đoạn cùng tên) được gộp lại.
/// Ranh giới đoạn đặt ở chỗ rẽ gắt nhất trong khoảng 600 m trước mốc (nếu có), nếu không thì tại mốc.
/// Đi bộ ([walk]): các ngưỡng nhỏ lại (mốc lẻ < 60 m, tìm chỗ rẽ trong 100 m) và đoạn
/// ngắn hơn [walkMinM] được gộp vào đoạn bên cạnh (GPS sai lệch 5–15 m).
const walkMinM = 50.0;

List<Segment> routeSegments(
  List<LatLng> pts,
  List<PlaceMark> marks, {
  bool walk = false,
}) {
  final blipM = walk ? 60.0 : 300.0, lookM = walk ? 100.0 : 600.0;
  if (pts.length < 2) return const [];
  final cum = cumulative(pts);
  final total = cum.last;
  // (tên, km bắt đầu) – bỏ mốc không có tên đường (coi như còn trên đường cũ)
  var raw = <(String, double)>[];
  for (final m in marks) {
    final s = shortStreet(m.street);
    if (s.isEmpty) continue;
    if (raw.isNotEmpty && raw.last.$1 == s) continue;
    raw.add((s, raw.isEmpty ? 0 : min(m.km * 1000, total)));
  }
  if (raw.isEmpty) return const [];
  // Gộp mốc lẻ: A – B(ngắn) – A  =>  A
  var changed = true;
  while (changed && raw.length >= 3) {
    changed = false;
    for (var i = 1; i < raw.length - 1; i++) {
      final len = raw[i + 1].$2 - raw[i].$2;
      if (len < blipM && raw[i - 1].$1 == raw[i + 1].$1) {
        raw = [...raw.sublist(0, i), ...raw.sublist(i + 2)];
        changed = true;
        break;
      }
    }
  }
  // Ranh giới: chỗ rẽ gắt nhất ngay trước mốc
  final bounds = <double>[0];
  for (var k = 1; k < raw.length; k++) {
    final at = raw[k].$2;
    final from = _indexAt(cum, max(bounds.last + 1, at - lookM)),
        to = _indexAt(cum, at);
    var best = -1.0, bestI = to;
    for (var i = from; i <= to; i++) {
      final t = _turnAt(pts, cum, i);
      if (t > best) {
        best = t;
        bestI = i;
      }
    }
    bounds.add(best >= 35 ? cum[bestI] : at);
  }
  bounds.add(total);
  if (walk) {
    // gộp đoạn quá ngắn vào đoạn trước (đoạn đầu thì vào đoạn sau); hai đoạn liền cùng tên thì nối
    var k = 0;
    while (raw.length > 1 && k < raw.length) {
      final len = bounds[k + 1] - bounds[k];
      if (len < walkMinM) {
        raw.removeAt(k);
        bounds.removeAt(k == 0 ? 1 : k);
        k = 0;
        continue;
      }
      if (k > 0 && raw[k].$1 == raw[k - 1].$1) {
        raw.removeAt(k);
        bounds.removeAt(k);
        k = 0;
        continue;
      }
      k++;
    }
  }
  return [
    for (var k = 0; k < raw.length; k++)
      if (bounds[k + 1] > bounds[k])
        Segment(
          raw[k].$1,
          bounds[k],
          bounds[k + 1],
          straightMid(pts, cum, bounds[k], bounds[k + 1]),
        ),
  ];
}

/// Đoạn đủ dài để ghi lên ảnh: từ 1 km (chuyến dài thì từ 4% chuyến: 50 km → 2 km,
/// 100 km → 4 km); tối đa 8 đoạn dài nhất, theo thứ tự đi.
/// Đi bộ: từ 50 m (đường dài thì từ 4% quãng đường).
List<Segment> longSegments(
  List<Segment> segs, {
  int maxCount = 8,
  bool walk = false,
}) {
  if (segs.isEmpty) return const [];
  final total = segs.last.endM - segs.first.startM;
  final minM = max(walk ? walkMinM : 1000.0, total * 0.04);
  final ok = segs.where((s) => s.meters >= minM).toList()
    ..sort((a, b) => b.meters.compareTo(a.meters));
  final keep = ok.take(maxCount).toSet();
  return [
    for (final s in segs)
      if (keep.contains(s)) s,
  ];
}

String segmentText(Segment s, {bool walk = false}) => walk
    ? '${s.name} · ${fmtMeters(s.meters)} m'
    : '${s.name} · ${fmtNum(s.meters / 1000)} km';

/// Các điểm của lộ trình nằm trong đoạn [s] (để tô đậm đoạn trên bản đồ)
List<LatLng> segmentPoints(List<LatLng> pts, List<double> cum, Segment s) => [
  pointAt(pts, cum, s.startM),
  for (var i = 0; i < pts.length; i++)
    if (cum[i] > s.startM && cum[i] < s.endM) pts[i],
  pointAt(pts, cum, s.endM),
];

/// Thời gian đi hết đoạn [s] (giây), theo giờ ghi ở các điểm GPS
int segmentSeconds(List<TrackPoint> tp, List<double> cum, Segment s) {
  if (tp.length < 2) return 0;
  final a = tp[_indexAt(cum, s.startM)].time,
      b = tp[_indexAt(cum, s.endM)].time;
  return b.difference(a).inSeconds.abs();
}

/// Đang đi trên đường nào và đã đi bao nhiêu mét trên đường đó (theo mốc tên đường mới nhất)
(String, double)? liveSegment(List<PlaceMark> marks, double distanceM) {
  String? name;
  double from = 0;
  for (final m in marks) {
    final s = shortStreet(m.street);
    if (s.isEmpty || s == name) continue;
    from = name == null
        ? 0
        : m.km * 1000; // đường đầu tiên tính từ lúc xuất phát
    name = s;
  }
  if (name == null) return null;
  return (name, max(0.0, distanceM - from));
}

/// Nhãn ảnh chia sẻ: tên đường xuất phát, về đích và km các đoạn dài.
List<MapLabel> shareLabels(Ride r) {
  final pts = r.latLngs;
  if (pts.length < 2) return const [];
  final walk = r.mode.isWalk;
  final segs = routeSegments(pts, r.places, walk: walk);
  String firstName() => segs.isNotEmpty
      ? segs.first.name
      : r.places.isNotEmpty
      ? shortPlace(r.places.first.ward)
      : '';
  String lastName() => segs.isNotEmpty
      ? segs.last.name
      : r.places.isNotEmpty
      ? shortPlace(r.places.last.ward)
      : '';
  const dist = Distance();
  final loop = dist(pts.first, pts.last) < 300;
  // Tên đường xuất phát / về đích đặt trước (không bị nhãn km chiếm chỗ), rồi km các đoạn
  // – đoạn dài nhất được đặt chỗ trước
  return [
    if (loop)
      MapLabel(pts.first, firstName(), LabelKind.loop)
    else ...[
      MapLabel(pts.first, firstName(), LabelKind.start),
      MapLabel(pts.last, lastName(), LabelKind.end),
    ],
    // chép ra danh sách mới: chưa có tên đường thì longSegments trả danh sách hằng, không xếp được
    for (final s in [
      ...longSegments(segs, walk: walk),
    ]..sort((a, b) => b.meters.compareTo(a.meters)))
      MapLabel(s.mid, segmentText(s, walk: walk), LabelKind.seg),
  ];
}
