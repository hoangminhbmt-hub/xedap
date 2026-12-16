import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/places.dart';
import 'package:hanh_trinh/widgets.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('nhãn gần nhau không đè lên nhau', () {
    // Giống ảnh thực tế: "Trần Phú" ngay cạnh nhãn xuất phát
    final labels = [
      const MapLabel(LatLng(0, 0), 'Buôn Ma Thuột', LabelKind.loop),
      const MapLabel(LatLng(0, 3), 'Trần Phú', LabelKind.mid),
      const MapLabel(LatLng(0, 6), 'Lê Đại Cang', LabelKind.mid),
      const MapLabel(LatLng(0, 200), 'Hoàng Việt', LabelKind.mid),
    ];
    final placed = placeLabels(
        labels, (ll) => Offset(20 + ll.longitude, 150 - ll.latitude), const Rect.fromLTWH(0, 0, 324, 300));
    expect(placed.first.label.kind, LabelKind.loop);
    for (var i = 0; i < placed.length; i++) {
      for (var k = i + 1; k < placed.length; k++) {
        expect(placed[i].box.overlaps(placed[k].box), isFalse);
      }
    }
    expect(placed.map((p) => p.label.text), contains('Hoàng Việt'));
  });
}
