import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('ô bản đồ treo bị cắt sau thời hạn (để lấy máy chủ dự phòng)', () async {
    final stuck = MockClient((_) => Completer<http.Response>().future); // không bao giờ trả
    final c = TimeoutClient(stuck, limit: const Duration(milliseconds: 200));
    final sw = Stopwatch()..start();
    await expectLater(c.get(Uri.parse('https://x/1.png')), throwsA(isA<TimeoutException>()));
    expect(sw.elapsedMilliseconds, lessThan(1500));
  });

  test('ô tải bình thường vẫn trả đủ dữ liệu', () async {
    final ok = MockClient((_) async => http.Response.bytes([1, 2, 3], 200));
    final r = await TimeoutClient(ok).get(Uri.parse('https://x/1.png'));
    expect(r.bodyBytes, [1, 2, 3]);
  });

  test('ô còn thiếu: biết có nằm trên cung đường không', () {
    final p = TrackedTileProvider()..route = [const LatLng(12.68, 108.04)];
    // ô mức 15 chứa điểm (12.68, 108.04): x = 26218, y = 15220
    expect(p.missingOffRoute, isTrue); // chưa thiếu ô nào
    p.getImageWithCancelLoadingSupport(const TileCoordinates(26218, 15220, 15),
        TileLayer(urlTemplate: 'https://x/{z}/{x}/{y}.png'), Completer<void>().future);
    expect(p.requested, 1); // flutter_map 8 gọi đúng hàm này: phải đếm được
    expect(p.missingOffRoute, isFalse);
  });
}
