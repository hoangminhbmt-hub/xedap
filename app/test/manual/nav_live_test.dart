@Tags(['network'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/nav.dart';
import 'package:latlong2/latlong.dart';

/// Tính đường thật Buôn Ma Thuột -> Đà Lạt, lần lượt từng xe (thủ công).
void main() {
  test('đường xa', () async {
    for (final v in [Vehicle.car, Vehicle.moto]) {
      final w = Stopwatch()..start();
      final r = await fetchNav(v, const LatLng(12.68, 108.04), const LatLng(11.9356, 108.4328));
      // ignore: avoid_print
      print('${v.label}: ${r == null ? 'HỎNG' : '${distText(r.meters)}, ${durText(r.seconds)}, cấm ${distText(r.banned)}, ${r.turns.length} chỗ rẽ'} sau ${w.elapsedMilliseconds} ms');
      expect(r, isNotNull);
    }
    for (final v in [Vehicle.bike, Vehicle.walk]) {
      final r = await fetchNav(v, const LatLng(11.9417, 108.4465), const LatLng(11.9356, 108.4328));
      // ignore: avoid_print
      print('${v.label} gần: ${r == null ? 'HỎNG' : '${distText(r.meters)}, ${durText(r.seconds)}, ${r.turns.length} chỗ rẽ'}');
      expect(r, isNotNull);
    }
  }, timeout: const Timeout(Duration(minutes: 1)));
}
