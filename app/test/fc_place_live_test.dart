@Tags(['network'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/fc_place.dart';

/// Tìm thật qua mạng (chạy tay: flutter test test/fc_place_live_test.dart --run-skipped)
void main() {
  for (final (q, want) in [
    ('Đà Lạt', 'Đà Lạt'),
    ('Buôn Ma Thuột', 'Buôn Ma Thuột'),
    ('Hội An', 'Hội An'),
    ('Vũng Tàu', 'Vũng Tàu'),
    ('nha trang', 'Nha Trang'),
    ('Bù Đăng Bình Phước', 'Đức Phong'),
    ('Hội An Quảng Nam', 'Hội An'),
  ]) {
    test('tìm "$q"', () async {
      final r = await searchPlaces(q);
      // ignore: avoid_print
      print('$q -> ${r?.map((p) => p.name).join(' | ')}');
      expect(r, isNotNull);
      expect(r!.first.name, startsWith(want));
    });
  }
}
