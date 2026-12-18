import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/places.dart';

void main() {
  test('Photon: lấy tên đường, khu vực, tỉnh', () {
    final p = Geo.parsePhoton({
      'type': 'street',
      'name': 'Hẻm 151 Đường Lê Hồng Phong',
      'locality': 'Tổ dân phố 1',
      'district': 'Buôn Ma Thuột',
      'city': 'Buôn Ma Thuột',
      'state': 'Đắk Lắk',
    })!;
    expect(p.street, 'Hẻm 151 Đường Lê Hồng Phong');
    expect(p.ward, 'Buôn Ma Thuột');
    expect(p.province, 'Đắk Lắk');
    final h = Geo.parsePhoton({'type': 'house', 'name': 'Nhà 5', 'street': 'Phan Bội Châu', 'state': 'Đắk Lắk'})!;
    expect(h.street, 'Phan Bội Châu');
    expect(Geo.parsePhoton({'type': 'house'}), isNull);
  });

  test('gộp mốc: xếp theo km, bỏ trùng liền kề', () {
    final t = DateTime(2026);
    final a = [PlaceMark('P1', 'T', 0, 0, 0, t, 'Đường A'), PlaceMark('P1', 'T', 3, 0, 0, t, 'Đường C')];
    final b = [PlaceMark('P1', 'T', 1, 0, 0, t, 'Đường A'), PlaceMark('P1', 'T', 2, 0, 0, t, 'Đường B')];
    final m = mergeMarks(a, b);
    expect(m.map((x) => x.street), ['Đường A', 'Đường B', 'Đường C']);
  });
}
