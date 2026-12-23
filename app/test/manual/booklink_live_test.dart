@Tags(['network'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/stay.dart';

/// In đường dẫn đặt phòng của vài chỗ ở thật, để mở thử bằng tay (thủ công).
void main() {
  test('đường dẫn', () async {
    final t = Trip(from: DateTime.now().add(const Duration(days: 20)), nights: 1, guests: 2);
    for (final s in const [
      Stay('Khách Sạn International', 'hotel', 10.0337, 105.7883),
      Stay('Viva', 'hotel', 10.0343358, 105.7886881),
      Stay('Sammy', 'hotel', 11.93564, 108.43282),
      Stay('Khách sạn Tân Phước 2', 'hotel', 10.0329243, 105.7876242),
    ]) {
      final town = await townOf(s.pos) ?? '';
      for (final b in BookSite.values) {
        // ignore: avoid_print
        print('${s.name} [$town] ${b.name}: ${bookLink(b, s, town, t)}');
      }
    }
  });
}
