import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/places.dart';
import 'package:latlong2/latlong.dart';

void main() {
  final t = DateTime(2026, 12, 16, 18, 55);
  // Vòng 6 km trong một phường, đi qua 4 đường
  final route = [
    for (var i = 0; i <= 40; i++) LatLng(12.68 + 0.0005 * (i < 20 ? i : 40 - i), 108.04 + 0.0007 * (i < 20 ? i : 40 - i) * (i.isEven ? 1 : 0.98)),
  ];
  PlaceMark m(String street, int i) =>
      PlaceMark('Phường Buôn Ma Thuột', 'Đắk Lắk', i / 10, route[i].latitude, route[i].longitude, t, street);

  test('vòng tròn: gộp nhãn đầu-cuối, nhãn giữa là tên đường', () {
    final marks = [m('Đường Lê Duẩn', 0), m('Đường Nguyễn Tất Thành', 10), m('Phan Bội Châu', 20), m('Quốc lộ 14', 30)];
    final l = mapLabels(marks, route);
    expect(l.first.kind, LabelKind.loop);
    expect(l.first.text, 'Buôn Ma Thuột');
    expect(l.where((x) => x.kind == LabelKind.end), isEmpty);
    expect(l.where((x) => x.kind == LabelKind.mid).map((x) => x.text), containsAll(['Nguyễn Tất Thành', 'Phan Bội Châu']));
    expect(l.length, lessThanOrEqualTo(6));
  });

  test('đường tên ngắn gọn', () {
    expect(shortStreet('Quốc lộ 14'), 'QL14');
    expect(shortStreet('Đường Lê Duẩn'), 'Lê Duẩn');
    expect(shortPlace('Phường 7'), 'Phường 7');
  });

  test('JSON cũ không có tên đường vẫn đọc được', () {
    final p = PlaceMark.fromJson({'w': 'A', 'p': 'B', 'k': 1, 'a': 1, 'o': 2, 't': 0});
    expect(p.street, '');
  });
}

