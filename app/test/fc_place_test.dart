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
      {
        'name': 'Nhà Trắng',
        'admin1': 'Đặc khu Columbia',
        'country_code': 'US',
        'feature_code': 'PRK',
        'latitude': 38.9,
        'longitude': -77.0,
      },
      {
        'name': 'Sân bay Nha Trang',
        'admin1': 'Khanh Hoa',
        'country_code': 'VN',
        'feature_code': 'AIRP',
        'latitude': 12.23,
        'longitude': 109.19,
      },
      {
        'name': 'Ðà Lạt',
        'admin1': 'Lam Dong',
        'country_code': 'VN',
        'feature_code': 'PPLA',
        'latitude': 11.94646,
        'longitude': 108.44193,
      },
      {
        'name': 'Đà Lạt',
        'admin1': 'Lam Dong',
        'country_code': 'VN',
        'feature_code': 'PPLA',
        'latitude': 11.9465,
        'longitude': 108.4419,
      },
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

  test('gõ kèm tỉnh: bỏ dần chữ ở cuối để tìm lại', () {
    expect(searchTries('Bù Đăng Bình Phước'), [
      ('Bù Đăng Bình Phước', ''),
      ('Bù Đăng Bình', 'Phước'),
      ('Bù Đăng', 'Bình Phước'),
    ]);
    expect(searchTries('Bù Đăng, Bình Phước').first, ('Bù Đăng', 'Bình Phước'));
    expect(searchTries('  Đà   Lạt '), [('Đà Lạt', '')]);
    expect(searchTries('Pleiku'), [('Pleiku', '')]);
  });

  test('tỉnh gõ kèm khớp thì xếp lên đầu', () {
    final r = parseGeocode([
      {
        'name': 'Hội An',
        'admin1': 'Đà Nẵng',
        'country_code': 'VN',
        'feature_code': 'PPL',
        'latitude': 15.88,
        'longitude': 108.33,
      },
      {
        'name': 'Hội An',
        'admin1': 'Quang Ngai',
        'country_code': 'VN',
        'feature_code': 'PPL',
        'latitude': 15.1,
        'longitude': 108.8,
      },
    ], hint: 'Quảng Ngãi');
    expect(r.first.name, 'Hội An, Quang Ngai');
  });
}
