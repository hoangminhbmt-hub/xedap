@Tags(['network'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/stay.dart';
import 'package:latlong2/latlong.dart';

/// Hỏi thật số km đường đi của cả danh sách trong một lần (thủ công).
void main() {
  test('số km đường đi', () async {
    const c = LatLng(11.9417, 108.4465);
    final l = nearest((await fetchStays(c))!, c, radius: 5000);
    final w = Stopwatch()..start();
    final r = await fetchRoadTable(c, [for (final x in l.take(roadBatch)) x.$1.pos]);
    // ignore: avoid_print
    print('${l.length} chỗ, ${w.elapsedMilliseconds} ms, thiếu ${r?.where((x) => x == null).length}');
    expect(r, isNotNull);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
