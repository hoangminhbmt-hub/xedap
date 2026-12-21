import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/error_log.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('nhật ký giữ 30 dòng gần nhất', () async {
    SharedPreferences.setMockInitialValues({});
    for (var k = 0; k < 35; k++) {
      await ErrorLog.add('lần $k', StateError('x'));
    }
    final l = await ErrorLog.all();
    expect(l.length, 30);
    expect(l.last, contains('lần 34: Bad state: x'));
    await ErrorLog.clear();
    expect(await ErrorLog.all(), isEmpty);
  });
}
