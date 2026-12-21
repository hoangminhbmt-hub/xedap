import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/fc_place.dart';

void main() {
  test('bỏ dấu tiếng Việt', () {
    expect(unaccent('Đà Lạt'), 'Da Lat');
    expect(unaccent('Buôn Ma Thuột'), 'Buon Ma Thuot');
    expect(unaccent('Hội An, Quảng Nam'), 'Hoi An, Quang Nam');
    expect(unaccent('Vũng Tàu'), 'Vung Tau');
  });

  test('kết quả tìm: Việt Nam và thành phố trước, bỏ trùng, sửa chữ Ð', () {
    final r = parseGeocode([
      {'name': 'Nhà Trắng', 'admin1': 'Đặc khu Columbia', 'country_code': 'US', 'feature_code': 'PRK', 'latitude': 38.9, 'longitude': -77.0},
      {'name': 'Sân bay Nha Trang', 'admin1': 'Khanh Hoa', 'country_code': 'VN', 'feature_code': 'AIRP', 'latitude': 12.23, 'longitude': 109.19},
      {'name': 'Ðà Lạt', 'admin1': 'Lam Dong', 'country_code': 'VN', 'feature_code': 'PPLA', 'latitude': 11.94646, 'longitude': 108.44193},
      {'name': 'Đà Lạt', 'admin1': 'Lam Dong', 'country_code': 'VN', 'feature_code': 'PPLA', 'latitude': 11.9465, 'longitude': 108.4419},
    ]);
    expect(r.map((p) => p.name), [
      'Đà Lạt, Lam Dong',
      'Sân bay Nha Trang, Khanh Hoa',
      'Nhà Trắng, Đặc khu Columbia, US',
    ]);
    expect(r.first.short, 'Đà Lạt');
  });

  test('lưu / đọc lại', () {
    const p = FcPlace('Đà Lạt, Lam Dong', 11.94, 108.44);
    final q = FcPlace.fromJson(p.toJson());
    expect(q.name, p.name);
    expect(q.same(p), isTrue);
  });
}
