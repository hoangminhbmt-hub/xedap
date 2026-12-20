import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:math' show sqrt;

import 'package:latlong2/latlong.dart' show LatLng;

import 'models.dart';
import 'places.dart';

/// Trang xem bản đồ (GitHub Pages của dự án). Toàn bộ dữ liệu chuyến đi nằm ngay trong link
/// (sau dấu #, nén lại) – không lưu lên máy chủ nào, link không bao giờ hết hạn.
const kMapViewer = 'https://hoangminhbmt-hub.github.io/xedap/r.html';

/// Link mở bản đồ tương tác của chuyến đi: người nhận phóng to, kéo như Google Maps.
String mapLink(Ride r, List<MapLabel> labels) {
  final pts = simplify(r.latLngs, maxPoints: 600);
  final data = {
    'v': 1,
    'm': switch (r.mode) {
      VehicleMode.bike => 'b',
      VehicleMode.moto => 'm',
      VehicleMode.walk => 'w',
    },
    't': r.start.millisecondsSinceEpoch ~/ 1000,
    'd': r.distanceM.round(),
    's': r.movingSec,
    'x': (r.maxKmh * 10).round(),
    'k': r.kcal.round(),
    'e': r.elevGain.round(),
    'r': routeText(r.places, max: 5),
    'p': encodePolyline(pts),
    'l': [
      for (final l in labels.take(120))
        [
          (l.pos.latitude * 1e5).round(),
          (l.pos.longitude * 1e5).round(),
          l.prio,
          l.kind.index,
          l.text,
        ],
    ],
  };
  final packed = zlib.encode(utf8.encode(jsonEncode(data)));
  return '$kMapViewer#${base64Url.encode(packed).replaceAll('=', '')}';
}

/// Mã hoá đường đi kiểu Google (polyline, 5 chữ số thập phân) – rất gọn.
String encodePolyline(List<LatLng> pts) {
  final b = StringBuffer();
  var lastLat = 0, lastLng = 0;
  void put(int v) {
    var x = v < 0 ? ~(v << 1) : v << 1;
    while (x >= 0x20) {
      b.writeCharCode((0x20 | (x & 0x1f)) + 63);
      x >>= 5;
    }
    b.writeCharCode(x + 63);
  }

  for (final p in pts) {
    final lat = (p.latitude * 1e5).round(), lng = (p.longitude * 1e5).round();
    put(lat - lastLat);
    put(lng - lastLng);
    lastLat = lat;
    lastLng = lng;
  }
  return b.toString();
}

/// Bớt điểm (Douglas–Peucker) mà giữ dáng đường: tăng dần sai số tới khi còn ≤ [maxPoints].
List<LatLng> simplify(List<LatLng> pts, {int maxPoints = 600}) {
  if (pts.length <= maxPoints) return pts;
  for (var eps = 0.00003; ; eps *= 1.6) {
    final keep = List<bool>.filled(pts.length, false);
    keep[0] = keep[pts.length - 1] = true;
    final stack = <(int, int)>[(0, pts.length - 1)];
    while (stack.isNotEmpty) {
      final (a, z) = stack.removeLast();
      var best = -1.0, at = -1;
      for (var i = a + 1; i < z; i++) {
        final d = _segDist(pts[i], pts[a], pts[z]);
        if (d > best) {
          best = d;
          at = i;
        }
      }
      if (at > 0 && best > eps) {
        keep[at] = true;
        stack
          ..add((a, at))
          ..add((at, z));
      }
    }
    final out = [
      for (var i = 0; i < pts.length; i++)
        if (keep[i]) pts[i],
    ];
    if (out.length <= maxPoints) return out;
  }
}

double _segDist(LatLng p, LatLng a, LatLng b) {
  final dx = b.longitude - a.longitude, dy = b.latitude - a.latitude;
  final len = dx * dx + dy * dy;
  var t = len == 0
      ? 0.0
      : ((p.longitude - a.longitude) * dx + (p.latitude - a.latitude) * dy) /
            len;
  t = t.clamp(0.0, 1.0);
  final ex = a.longitude + t * dx - p.longitude,
      ey = a.latitude + t * dy - p.latitude;
  return sqrt(ex * ex + ey * ey);
}
