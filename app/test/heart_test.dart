import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/heart.dart';
import 'package:hanh_trinh/heart_map.dart';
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
      expect(h.points.map((e) => e.t), [0, 5, 10, 15, 20]);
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
    final l = HrLog([
      for (final t in [0, 5, 600]) (t: t, m: 0, bpm: 100, hi: 100),
    ], maxHr: 162);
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

  testWidgets('chưa ghi chuyến: tự nối, 1 phút không thấy thì thôi, rời app thì ngắt', (t) async {
    SharedPreferences.setMockInitialValues({'hrAddr': 'AA', 'hrName': 'XOSS_X2'});
    await AppSettings.i.load();
    final m = t.binding.defaultBinaryMessenger;
    final calls = <String>[];
    m.setMockMethodCallHandler(const MethodChannel('xedap/heart/events'), (c) async => null);
    m.setMockMethodCallHandler(const MethodChannel('xedap/heart'), (c) async {
      calls.add(c.method);
      return null;
    });
    final h = Heart.i;
    h.front(true);
    await t.pump();
    expect(calls, ['connect']);

    // tìm mãi không thấy: ngừng, chạm thì tìm lại
    h.onEvent({'st': 'search'});
    await t.pump(const Duration(seconds: 40));
    h.onEvent({'st': 'search'}); // Android báo lại: không được tính giờ lại từ đầu
    await t.pump(const Duration(seconds: 21));
    expect(h.quit, isTrue);
    expect(calls.last, 'disconnect');
    h.retry();
    await t.pump();
    expect(h.quit, isFalse);
    expect(calls.last, 'connect');

    // nối được thì không bị ngắt
    h.onEvent({'st': 'search'});
    h.onEvent({'st': 'on'});
    await t.pump(const Duration(minutes: 3));
    expect(h.quit, isFalse);
    expect(calls.last, 'connect');

    // Bluetooth tắt thì chờ bật, không bỏ cuộc
    h.onEvent({'st': 'btoff'});
    await t.pump(const Duration(minutes: 3));
    expect(h.quit, isFalse);

    // đang ghi chuyến: tìm bao lâu cũng không bỏ, rời app vẫn giữ dây
    h.ride(true);
    h.onEvent({'st': 'search'});
    await t.pump(const Duration(minutes: 5));
    expect(h.quit, isFalse);
    h.front(false);
    await t.pump();
    expect(calls.last, 'connect');

    // hết chuyến, app không hiện: ngắt
    h.ride(false);
    await t.pump();
    expect(calls.last, 'disconnect');
    await h.forget();
  });

  group('tô màu bản đồ', () {
    HrLog log(int Function(int i) bpm, {int maxHr = 160, int n = 361}) => HrLog([
      for (var i = 0; i < n; i++) (t: i * 5, m: i * 20, bpm: bpm(i), hi: bpm(i)),
    ], peak: 150, maxHr: maxHr);

    void whole(List<HeartSpan> l, double total) {
      expect(l.first.from, 0);
      expect(l.last.to, closeTo(total, 0.01));
      for (var i = 1; i < l.length; i++) {
        expect(l[i].from, l[i - 1].to);
        expect(l[i].zone, isNot(l[i - 1].zone));
      }
    }

    test('ba mức nối liền nhau, phủ hết đường dù độ dài vẽ hơi lệch', () {
      final l = heartSpans(log((i) => i < 120 ? 90 : i < 240 ? 112 : 140), 7300);
      expect(l.map((s) => s.zone), HrZone.values);
      whole(l, 7300);
    });
    test('nhịp nhấp nhô quanh ranh giới không làm đường vằn vện', () {
      final l = heartSpans(log((i) => i.isEven ? 100 : 105), 7200);
      expect(l.length, 1);
    });
    test('mất tín hiệu lâu thì xám, chớp nhoáng thì bỏ qua', () {
      final l = heartSpans(log((i) => i >= 100 && i < 160 || i == 300 ? 0 : 112), 7200);
      expect(l.map((s) => s.zone), [HrZone.medium, null, HrZone.medium]);
      whole(l, 7200);
    });
    test('không có năm sinh / chuyến cũ không có quãng đường: không tô', () {
      expect(heartSpans(log((_) => 112, maxHr: 0), 7200), isEmpty);
      final old = HrLog([for (var i = 0; i < 9; i++) (t: i * 5, m: -1, bpm: 99, hi: 99)], peak: 99, maxHr: 160);
      expect(heartSpans(old, 7200), isEmpty);
      expect(heartPeakAt(old, 7200), isNull);
    });
    test('chỗ cao nhất nằm đúng quãng đường', () {
      expect(heartPeakAt(log((i) => i == 180 ? 150 : 110), 7200), closeTo(3600, 0.01));
    });
  });

  group('từng đoạn', () {
    /// Đi [sec] giây, 5 m mỗi giây (18 km/h)
    List<HrPoint> pts(int sec, int Function(int) bpm) => [
      for (var t = 0; t <= sec; t += 5) (t: t, m: t * 5, bpm: bpm(t), hi: bpm(t) == 0 ? 0 : bpm(t) + 3),
    ];

    test('theo phút: tốc độ, trung bình, cao nhất, đoạn cuối lẻ', () {
      final l = hrStages(pts(1500, (t) => t < 600 ? 100 : t < 1200 ? 134 : 110));
      expect(l.map((s) => (s.from, s.to)), [(0, 10), (10, 20), (20, 25)]);
      expect(l.map((s) => s.avg), [100, 134, 110]);
      expect(l.map((s) => s.peak), [103, 137, 113]);
      for (final s in l) {
        expect(s.kmh, closeTo(18, 0.01));
      }
      expect(hardest(l)!.from, 10);
    });

    test('theo km', () {
      final l = hrStages(pts(1500, (t) => 100), meters: 5000);
      expect(l.map((s) => (s.from, s.to)), [(0, 5), (5, 7.5)]);
    });

    test('vừa sang đoạn mới dưới 30 giây thì gộp, không ra đoạn 0 phút', () {
      expect(hrStages(pts(600, (t) => 100)).length, 1);
      expect(hrStages(pts(620, (t) => 100)).length, 1);
      expect(hrStages(pts(630, (t) => 100)).length, 2);
      expect(hrStages([]), isEmpty);
      expect(hrStages(pts(0, (t) => 100)).single.kmh, isNull);
    });

    test('đoạn mất tín hiệu: để trống nhịp, vẫn có tốc độ', () {
      final l = hrStages(pts(1800, (t) => t >= 600 && t < 1200 ? 0 : 100));
      expect(l.map((s) => s.avg), [100, null, 100]);
      expect(l[1].peak, isNull);
      expect(l[1].kmh, closeTo(18, 0.01));
    });

    test('nhịp cao nhất giữa hai lần ghi không bị bỏ sót', () {
      final h = HrTrack();
      for (var s = 0; s <= 60; s++) {
        h.feed(DateTime(2026).add(Duration(seconds: s)), s, s == 33 ? 150 : 100, limit: 0, meters: s * 5.0);
      }
      expect(hrStages(h.points).single.peak, 150);
      expect(h.peak, 150);
    });

    test('chuyến ghi bằng 1.17.0 (không có quãng đường) vẫn đọc được', () {
      final l = HrLog.fromJson({'s': [for (var t = 0; t <= 900; t += 5) ...[t, 110]], 'p': 112});
      expect(l.avg, 110);
      expect(hrStages(l.points).map((s) => s.kmh), [null, null]);
      expect(hrStages(l.points, meters: 5000), isEmpty);
    });

    testWidgets('bảng: đổi phút / km, đang đi thì đoạn mới trên cùng', (t) async {
      SharedPreferences.setMockInitialValues({});
      await AppSettings.i.load();
      final p = pts(1500, (t) => t < 600 ? 100 : 134);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: HeartStages(p, maxHr: 162)))));
      expect(find.text('0–10'), findsOneWidget);
      expect(find.textContaining('Nặng nhất: phút 10–20'), findsOneWidget);
      await t.tap(find.text('5 km'));
      await t.pump();
      expect(find.text('5–7,5'), findsOneWidget);
      AppSettings.i.update((x) => x.hrByKm = false);
      await t.pumpWidget(MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: HeartStages(p, maxHr: 162, live: true, walk: true)))));
      expect(find.text('500 m'), findsOneWidget);
      expect(t.getTopLeft(find.text('20–nay')).dy, lessThan(t.getTopLeft(find.text('0–5')).dy));
    });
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
