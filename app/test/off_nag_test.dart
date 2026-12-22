import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/off_nag.dart';
import 'package:hanh_trinh/settings.dart';
import 'package:hanh_trinh/tracker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final t0 = DateTime(2026, 12, 23, 6);
  DateTime at(int min) => t0.add(Duration(minutes: min));
  List<int> run(OffNag n, int from, int to, DateTime since, {int min = 30}) => [
    for (var i = from; i < to; i++)
      if (n.feed(at(i), since, min)) i,
  ];

  test('đứng yên: nhắc 30, 60, 90 phút rồi thôi; tắt thì không nhắc', () {
    expect(run(OffNag(), 0, 300, t0), [30, 60, 90]);
    expect(run(OffNag(), 0, 300, t0, min: 0), isEmpty);
  });

  test('Để chạy tiếp: thôi nhắc, đi tiếp rồi dừng lần nữa thì nhắc lại', () {
    final n = OffNag();
    expect(run(n, 0, 35, t0), [30]);
    n.keepOn();
    expect(run(n, 35, 100, t0), isEmpty);
    expect(run(n, 100, 140, at(100)), [130]);
  });

  test('đi tiếp thì hết trạng thái đã nhắc (để gỡ thông báo)', () {
    final n = OffNag()..feed(at(30), t0, 30);
    n.feed(at(30), t0, 30);
    expect(run(OffNag(), 30, 31, t0), [30]);
    n.feed(at(31), at(31), 30);
    expect(n.shown, isFalse);
  });

  test('ban đêm 21 giờ đến 4 giờ', () {
    expect([20, 21, 0, 3, 4, 12].map((h) => OffNag.night(DateTime(2026, 1, 1, h))), [false, true, true, true, false, false]);
  });

  testWidgets('bộ ghi chuyến: tạm dừng quên 30 phút thì hiện thông báo, đi tiếp thì gỡ', (t) async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.i.load();
    final calls = <MethodCall>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('xedap/guard'), (c) async {
      calls.add(c);
      return null;
    });
    final tr = Tracker.i..state = TrackState.running;
    tr.pause();
    final now = DateTime.now();
    tr.offTickForTest(now.add(const Duration(minutes: 29)));
    expect(calls, isEmpty);
    tr.offTickForTest(now.add(const Duration(minutes: 31)));
    expect(calls.single.method, 'offNotice');
    expect((calls.single.arguments as Map)['text'], contains('tạm dừng 3'));
    expect((calls.single.arguments as Map)['off'], 'Lưu và tắt hẳn');
    tr.resume();
    tr.offTickForTest(DateTime.now());
    expect(calls.last.method, 'offCancel');
    tr.state = TrackState.idle;
  });

  group('đứng yên hay đang đi', () {
    const lat = 12.668, lng = 108.038, m = 1 / 111000;

    test('GPS nhảy quanh chỗ ngồi: vẫn là đứng yên', () {
      final s = StillWatch(t0);
      for (var i = 0; i < 40; i++) {
        s.feed(at(i), lat + (i % 5) * 10 * m, lng - (i % 3) * 12 * m, i * 2.0);
      }
      expect(s.since, t0);
    });

    test('đạp xe hoặc đi bộ chậm: đang đi', () {
      final s = StillWatch(t0);
      for (var i = 0; i <= 40; i++) {
        s.feed(at(i), lat + i * 50 * m, lng, i * 50.0);
      }
      expect(at(40).difference(s.since).inMinutes, lessThan(3));
    });

    test('đi vòng quanh sân nhỏ bán kính 30 m: đang đi', () {
      final s = StillWatch(t0);
      for (var i = 0; i <= 40; i++) {
        s.feed(at(i), lat + (i.isEven ? 30 : 0) * m, lng, i * 60.0);
      }
      expect(at(40).difference(s.since).inMinutes, lessThan(4));
    });
  });
}
