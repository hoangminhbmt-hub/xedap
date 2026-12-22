import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/app_lock.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final l = AppLock.i;
  final t0 = DateTime(2026, 12, 21, 8);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await l.load();
    await l.setPin('2468');
  });

  test('mã lưu dạng băm, đúng thì mở, sai thì không', () async {
    final p = await SharedPreferences.getInstance();
    expect(p.getString('lockPin'), isNot(contains('2468')));
    l.locked = true;
    expect(await l.tryPin('1111', t0), isFalse);
    expect(l.locked, isTrue);
    expect(await l.tryPin('2468', t0), isTrue);
    expect(l.locked, isFalse);
  });

  test('sai 5 lần: chờ 30 giây mới gõ tiếp', () async {
    l.locked = true;
    for (var k = 0; k < 5; k++) {
      expect(await l.tryPin('0000', t0), isFalse);
    }
    expect(l.waitLeft(t0), 30);
    // đang chờ: gõ đúng cũng chưa mở
    expect(
      await l.tryPin('2468', t0.add(const Duration(seconds: 10))),
      isFalse,
    );
    expect(l.waitLeft(t0.add(const Duration(seconds: 31))), 0);
    expect(await l.tryPin('2468', t0.add(const Duration(seconds: 31))), isTrue);
  });

  test('rời app là khoá ngay', () {
    l.locked = false;
    l.left();
    expect(l.locked, isTrue);
  });

  test('màn báo thức hiện trên màn khoá', () async {
    l.locked = true;
    expect(l.showing, isTrue);
    late bool during;
    await l.over(() async => during = l.showing);
    expect(during, isFalse);
    expect(l.showing, isTrue);
  });

  test('mở lại app: đang bật khoá thì khoá; tắt khoá thì không', () async {
    await l.load();
    expect(l.enabled && l.locked, isTrue);
    await l.set(enabled: false);
    await l.load();
    expect(l.locked, isFalse);
    expect(l.showing, isFalse);
  });

  test('trang đặt phòng: đi dưới 15 phút khỏi khoá, lâu hơn thì khoá', () {
    DateTime at(int sec) => t0.add(Duration(seconds: sec));
    l.locked = false;
    l.trustNext(t0);
    l.left(at(1));
    l.left(at(1)); // hidden rồi paused
    expect(l.locked, isFalse);
    l.back(at(600));
    expect(l.locked, isFalse);
    // lần rời sau: khoá ngay như thường
    l.left(at(605));
    expect(l.locked, isTrue);

    l.locked = false;
    l.trustNext(t0);
    l.left(at(1));
    l.back(at(16 * 60));
    expect(l.locked, isTrue);
  });

  test('bấm đặt phòng mà không mở được, hoặc để lâu mới rời: vẫn khoá ngay', () {
    l.locked = false;
    l.trustNext(t0);
    l.cancelTrust();
    l.left(t0.add(const Duration(seconds: 1)));
    expect(l.locked, isTrue);
    l.locked = false;
    l.trustNext(t0);
    l.left(t0.add(const Duration(seconds: 30)));
    expect(l.locked, isTrue);
  });
}
