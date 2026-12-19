import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/places.dart';
import 'package:hanh_trinh/widgets.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('chật quá thì nhãn km dùng bản gọn, không đè cung đường', () {
    // khung 400 px (phông thử: mỗi chữ rộng bằng cỡ chữ), đường ngang giữa: tên đầy đủ không vừa, chỉ số km vừa
    const area = Rect.fromLTWH(0, 0, 400, 200);
    final route = [for (var x = 0.0; x <= 400; x += 5) Offset(x, 100)];
    Offset proj(LatLng p) => Offset(p.longitude, p.latitude);
    final placed = placeLabels(
      [MapLabel(const LatLng(100, 200), 'Nguyễn Tất Thành · 2,8 km', LabelKind.seg)],
      proj,
      area,
      size: LabelSize.hd,
      route: route,
    );
    expect(placed.length, 1);
    expect(placed.first.painter.plainText, '2,8 km');
    expect(placed.first.box.top >= 100 || placed.first.box.bottom <= 100, isTrue);
  });
}
