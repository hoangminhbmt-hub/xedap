import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/places.dart';
import 'package:hanh_trinh/widgets.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('đoạn thẳng cắt hình chữ nhật', () {
    const r = Rect.fromLTWH(10, 10, 20, 10);
    expect(segmentHitsRect(const Offset(0, 15), const Offset(40, 15), r), isTrue); // xuyên qua
    expect(segmentHitsRect(const Offset(0, 0), const Offset(40, 0), r), isFalse); // phía trên
    expect(segmentHitsRect(const Offset(15, 12), const Offset(16, 13), r), isTrue); // nằm trong
    expect(segmentHitsRect(const Offset(0, 40), const Offset(40, 30), r), isFalse);
  });

  test('nhãn không đè lên đường đi', () {
    // Đường ngang y = 100; nhãn tại điểm trên đường
    final route = [for (var x = 0.0; x <= 300; x += 10) Offset(x, 100)];
    Offset proj(LatLng p) => Offset(p.longitude, p.latitude);
    final placed = placeLabels([const MapLabel(LatLng(100, 150), 'Chợ Tân Thành', LabelKind.poi)], proj,
        const Rect.fromLTWH(0, 0, 300, 200),
        size: LabelSize.tiny, route: route);
    expect(placed, hasLength(1));
    for (var i = 1; i < route.length; i++) {
      expect(segmentHitsRect(route[i - 1], route[i], placed.single.box), isFalse);
    }
  });

  test('lộ trình không lặp tên khi đi dọc ranh giới phường', () {
    final t = DateTime(2026);
    PlaceMark m(String w, double km) => PlaceMark(w, 'Đắk Lắk', km, 0, 0, t);
    final flip = [m('Phường Buôn Ma Thuột', 0), m('Phường Tân An', 1), m('Phường Buôn Ma Thuột', 2), m('Phường Tân An', 3)];
    expect(routeText(flip, max: 8), 'Buôn Ma Thuột → Tân An');
    final loop = [m('Phường Tân Lập', 0), m('Phường Tân An', 3), m('Phường Tân Lập', 6)];
    expect(routeText(loop, max: 8), 'Tân Lập → Tân An → Tân Lập');
  });
}
