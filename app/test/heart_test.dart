import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/heart.dart';
import 'package:hanh_trinh/models.dart';
import 'package:hanh_trinh/screens/heart_screen.dart';
import 'package:hanh_trinh/settings.dart';
import 'package:hanh_trinh/sharing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('giải mã gói nhịp tim chuẩn', () {
    expect(parseHr([0x00, 72]), 72);
    expect(parseHr([0x16, 118, 0x10, 0x02]), 118); // kèm RR và báo chạm da
    expect(parseHr([0x01, 145, 0]), 145); // dạng 2 byte
    expect(parseHr([0x01, 0x2C, 0x01]), null); // 300: vô lý
    expect(parseHr([0x00, 0]), null); // chưa chạm da
    expect(parseHr([0x01, 90]), null); // gói cụt
    expect(parseHr([]), null);
  });

  test('mức gắng sức theo năm sinh', () {
    final m = maxHrOf(1960, DateTime(2026)); // 66 tuổi
    expect(m, 162);
    expect(HrZone.of(100, m), HrZone.easy);
    expect(HrZone.of(104, m), HrZone.medium);
    expect(HrZone.of(125, m), HrZone.hard);
    expect(suggestLimit(m), 125);
  });

  group('trong chuyến đi', () {
    final t0 = DateTime(2026, 12, 23, 5);
    List<(int, String)> run(int from, int to, HrTrack h, int? Function(int) bpm, {int limit = 130}) => [
      for (var s = from; s < to; s++)
        if (h.feed(t0.add(Duration(seconds: s)), s, bpm(s), limit: limit) case final String x) (s, x),
    ];

    test('vượt mức đủ 10 giây mới báo, 2 phút nhắc lại', () {
      final h = HrTrack();
      final say = run(0, 300, h, (s) => s < 60 ? 110 : 140);
      expect(say.map((e) => e.$1), [70, 190]);
      expect(say.first.$2, contains('Nhịp tim 140, vượt mức 130'));
      expect(h.peak, 140);
    });

    test('nhảy vọt vài giây, bằng đúng mức, chưa đặt mức: không báo', () {
      expect(run(0, 200, HrTrack(), (s) => s % 20 < 5 ? 170 : 110), isEmpty);
      expect(run(0, 200, HrTrack(), (s) => 130), isEmpty);
      expect(run(0, 200, HrTrack(), (s) => 180, limit: 0), isEmpty);
    });

    test('mất tín hiệu: báo một lần sau 60 giây; chưa từng có nhịp thì im', () {
      expect(run(0, 500, HrTrack(), (s) => null), isEmpty);
      final h = HrTrack();
      final say = run(0, 400, h, (s) => s < 100 ? 100 : null);
      expect(say, [(160, 'Mất tín hiệu dây đeo tim.')]);
      // có lại rồi mất lần nữa thì báo lại
      expect(run(400, 600, h, (s) => s < 420 ? 100 : null).length, 1);
    });

    test('lấy mẫu 5 giây, không lấy khi đang dừng', () {
      final h = HrTrack();
      for (var s = 0; s < 60; s++) {
        h.feed(t0.add(Duration(seconds: s)), s < 20 ? s : 20, 100, limit: 0);
      }
      expect(h.samples.map((e) => e.$1), [0, 5, 10, 15, 20]);
    });
  });

  test('lưu và đọc lại chuyến có nhịp tim; chuyến cũ vẫn đọc được', () {
    final r = Sharing.demoRide();
    final b = Ride.fromJson(jsonDecode(jsonEncode(r.toJson())) as Map<String, dynamic>);
    expect(b.heart!.samples, r.heart!.samples);
    expect(b.heart!.peak, r.heart!.peak);
    expect(b.heart!.limit, 130);
    expect(b.copyWith(places: const []).heart, isNotNull);
    final z = b.heart!.zones.values.fold(0, (a, e) => a + e);
    expect((z - r.movingSec).abs(), lessThan(10));
    final old = r.toJson()..remove('hr');
    expect(Ride.fromJson(jsonDecode(jsonEncode(old)) as Map<String, dynamic>).heart, isNull);
  });

  test('khoảng mất tín hiệu không tính vào phút từng mức', () {
    const l = HrLog([(0, 100), (5, 100), (600, 100)], maxHr: 162);
    expect(l.zones[HrZone.easy], 15);
  });

  testWidgets('tìm dây, nối, thấy nhịp; im 6 giây thì mất số; bỏ dây', (t) async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.i.load();
    final m = t.binding.defaultBinaryMessenger;
    final calls = <String>[];
    m.setMockMethodCallHandler(const MethodChannel('xedap/guard'), (c) async => c.method == 'askPermissions' ? true : null);
    m.setMockMethodCallHandler(const MethodChannel('xedap/heart/events'), (c) async => null);
    m.setMockMethodCallHandler(const MethodChannel('xedap/heart'), (c) async {
      calls.add(c.method);
      return c.method == 'scan'
          ? [{'addr': 'AA:BB', 'name': 'XOSS_HRM', 'rssi': -50}]
          : null;
    });
    t.view.physicalSize = const Size(400 * 3, 1400 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: HeartScreen()));
    expect(find.text('Chưa có dây đeo'), findsOneWidget);
    await t.tap(find.text('Tìm dây đeo'));
    await t.pumpAndSettle();
    expect(calls, containsAllInOrder(['scan', 'connect']));
    expect(find.text('XOSS_HRM'), findsOneWidget);

    Heart.i.onEvent({'st': 'on'});
    Heart.i.onEvent({'bat': 90});
    Heart.i.onEvent({'hr': Uint8List.fromList([0, 72])});
    await t.pump();
    expect(find.text('72'), findsOneWidget);
    expect(find.text('Pin 90%'), findsOneWidget);
    await t.pump(const Duration(seconds: 7));
    expect(find.text('72'), findsNothing);
    expect(find.text('Đã nối, chưa bắt được nhịp'), findsOneWidget);

    // năm sinh -> gợi ý mức; tự chỉnh thì đổi năm sinh không ghi đè
    Future<void> birth(String y) async {
      await t.tap(find.text('Năm sinh'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), y);
      await t.tap(find.text('Lưu'));
      await t.pumpAndSettle();
    }

    await birth('19');
    expect(find.text('Nhập đủ 4 số, ví dụ 1960'), findsOneWidget);
    await t.enterText(find.byType(TextField), '1960');
    await t.tap(find.text('Lưu'));
    await t.pumpAndSettle();
    final lim = suggestLimit(maxHrOf(1960));
    expect(AppSettings.i.hrLimit, lim);
    await t.tap(find.byIcon(Icons.add));
    await t.pump();
    expect(find.text('${lim + 5} nhịp'), findsOneWidget);
    await birth('1980');
    expect(AppSettings.i.hrLimit, lim + 5);

    await t.tap(find.text('Bỏ dây đeo này'));
    await t.pumpAndSettle();
    expect(calls.last, 'disconnect');
    expect(Heart.i.paired, isFalse);
  });

  testWidgets('dòng nhịp tim: mức, vượt mức, mất tín hiệu', (t) async {
    Future<void> show(int? b) => t.pumpWidget(MaterialApp(
        home: Scaffold(body: HeartBar(bpm: b, status: 'Đang tìm dây đeo…', limit: 140, maxHr: 162))));
    await show(115);
    expect(find.text('Vừa sức'), findsOneWidget);
    await show(141);
    expect(find.text('Vượt mức'), findsOneWidget);
    await show(null);
    expect(find.text('Đang tìm dây đeo…'), findsOneWidget);
  });
}
