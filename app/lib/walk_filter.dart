import 'dart:math';

import 'package:latlong2/latlong.dart';

/// Kết quả một lần nhận vị trí khi đi bộ
class WalkStep {
  final double add; // mét cộng vào quãng đường (0 = không cộng)
  final double? kmh; // tốc độ tính từ quãng vừa đi; null = không đổi
  final bool keep; // ghi điểm này vào lộ trình
  const WalkStep(this.add, this.kmh, this.keep);
}

/// Lọc GPS khi đi bộ: đứng yên thì vị trí GPS nhảy vài mét quanh chỗ đứng.
/// - Vị trí dùng để tính = trung bình 5 lần đo gần nhất (rung ngẫu nhiên triệt bớt);
/// - chỉ cộng quãng đường khi vị trí đó đã cách điểm ghi trước (mốc) ≥ 10 m
///   (hoặc ≥ sai số GPS, tối đa 15 m);
/// - nhảy xa bất thường (> 15 km/h) thì lấy làm mốc mới mà không cộng; sai số > 25 m thì bỏ.
class WalkFilter {
  static const _n = 5;
  final _buf = <LatLng>[];
  LatLng? _at;
  DateTime? _t;
  static const _dist = Distance();

  void reset() {
    _buf.clear();
    _at = null;
    _t = null;
  }

  WalkStep feed(double lat, double lng, double accuracy, DateTime time) {
    if (accuracy > 25) return const WalkStep(0, null, false);
    _buf.add(LatLng(lat, lng));
    if (_buf.length > _n) _buf.removeAt(0);
    final p = LatLng(
      _buf.map((e) => e.latitude).reduce((a, b) => a + b) / _buf.length,
      _buf.map((e) => e.longitude).reduce((a, b) => a + b) / _buf.length,
    );
    final a = _at, at = _t;
    if (a == null || at == null) {
      _at = p;
      _t = time;
      return const WalkStep(0, null, true);
    }
    final d = _dist(a, p);
    final dt = time.difference(at).inMilliseconds / 1000;
    final need = max(10.0, min(accuracy, 15.0));
    if (d < need) {
      // còn quanh chỗ cũ: quá 10 giây không nhích ra là đang đứng
      return WalkStep(0, dt > 10 ? 0 : null, false);
    }
    final v = dt > 0 ? d / dt * 3.6 : 0.0;
    _at = p;
    _t = time;
    if (v > 15) {
      _buf
        ..clear()
        ..add(LatLng(lat, lng));
      _at = _buf.first;
      return const WalkStep(0, null, false);
    }
    return WalkStep(d, v, true);
  }
}
