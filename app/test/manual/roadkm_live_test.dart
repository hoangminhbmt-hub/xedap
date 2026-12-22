@Tags(['network'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/stay.dart';
import 'package:latlong2/latlong.dart';

/// Hỏi số km đường đi lần lượt cho 10 chỗ ở thật, hỏng thì chờ 2 giây hỏi lại như trong app (thủ công).
void main() {
  test('số km đường đi', () async {
    const c = LatLng(11.9417, 108.4465);
    final l = nearest((await fetchStays(c))!, c, radius: 3000).take(10).toList();
    for (final (s, air) in l) {
      final w = Stopwatch()..start();
      BikeRoute? r;
      var n = 0;
      while (r == null && n < 4) {
        if (n++ > 0) await Future<void>.delayed(const Duration(seconds: 2));
        r = await fetchRoute(c, s.pos);
      }
      // ignore: avoid_print
      print('${s.name}: chim bay ${kmText(air)}, đường đi ${r == null ? 'HỎNG' : kmText(r.meters)}, $n lần, ${w.elapsedMilliseconds} ms');
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
