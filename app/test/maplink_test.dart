import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/maplink.dart';
import 'package:hanh_trinh/models.dart';
import 'package:hanh_trinh/places.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('mã hoá polyline đúng chuẩn Google', () {
    // Ví dụ trong tài liệu Google
    expect(encodePolyline(const [LatLng(38.5, -120.2), LatLng(40.7, -120.95), LatLng(43.252, -126.453)]),
        '_p~iF~ps|U_ulLnnqC_mqNvxq`@');
  });

  test('link chuyến 2 giờ (7200 điểm) vẫn gọn, giải nén ra đúng dữ liệu', () {
    final t0 = DateTime(2026, 12, 18, 6);
    final pts = [
      for (var i = 0; i < 7200; i++)
        TrackPoint(12.66 + i * 0.00003 + sin(i / 90) * 0.002, 108.03 + i * 0.00002 + cos(i / 70) * 0.002,
            500, 5, t0.add(Duration(seconds: i)))
    ];
    final ride = Ride(
      id: 'x', mode: VehicleMode.bike, start: t0, distanceM: 42150, maxKmh: 38.2, elevGain: 120,
      kcal: 900, movingSec: 7000, elapsedSec: 7200, points: pts,
      places: [PlaceMark('Tân Lập', 'Đắk Lắk', 0, pts[0].lat, pts[0].lng, t0, 'Phan Bội Châu')],
    );
    final labels = [
      for (var i = 0; i < 80; i++)
        MapLabel(LatLng(pts[i * 90].lat, pts[i * 90].lng), '☕ Quán cà phê số $i', LabelKind.poi, prio: 1 + i % 4),
    ];
    final url = mapLink(ride, labels);
    expect(url, startsWith('$kMapViewer#'));
    expect(url.length, lessThan(9000));
    final b64 = url.split('#')[1];
    final data = jsonDecode(utf8.decode(zlib.decode(base64Url.decode(base64Url.normalize(b64)))));
    expect(data['d'], 42150);
    expect((data['l'] as List).length, 80);
    expect((data['l'] as List)[3][4], '☕ Quán cà phê số 3');
    if (Platform.environment['PRINT_LINK'] != null) print(url);
  });
}
