import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/heart.dart';
import 'package:hanh_trinh/models.dart';
import 'package:hanh_trinh/screens/heart_home_screen.dart';
import 'package:hanh_trinh/screens/heart_screen.dart';
import 'package:hanh_trinh/screens/route_map_screen.dart';
import 'package:hanh_trinh/settings.dart';
import 'package:hanh_trinh/sharing.dart';
import 'package:hanh_trinh/tracker.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Chuyến thật dựng từ chuyến mẫu; [heart] = false: chuyến không đeo dây
Ride ride(String id, DateTime start, {bool heart = true}) {
  final j = Sharing.demoRide(lat: 12.68, lng: 108.04).toJson();
  if (!heart) j.remove('hr');
  return Ride.fromJson({...j, 'id': id, 'start': start.millisecondsSinceEpoch});
}

void main() {
  final demo = Sharing.demoRide();
  final a = ride('a', DateTime(2026, 12, 30, 5)), b = ride('b', DateTime(2026, 12, 28, 5));

  test('chọn chuyến: bỏ chuyến không đeo dây, chuyến mẫu chỉ hiện khi chưa có chuyến thật', () {
    final plain = ride('c', DateTime(2026, 12, 31), heart: false);
    expect(heartRides([demo, plain, a, b]), [a, b]);
    expect(heartRides([demo, plain, Sharing.demoRide()]).length, 1);
    expect(isDemo(heartRides([demo, plain]).single), isTrue);
    expect(heartRides([plain]), isEmpty);
  });

  group('trang Nhịp tim', () {
    late List<String> calls;
    setUp(() async {
      SharedPreferences.setMockInitialValues({'hrAddr': 'AA', 'hrName': 'XOSS_X2', 'birthYear': 1970, 'hrLimit': 130});
      await AppSettings.i.load();
      calls = [];
      final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(const MethodChannel('xedap/heart/events'), (c) async => null);
      m.setMockMethodCallHandler(const MethodChannel('xedap/heart'), (c) async {
        calls.add(c.method);
        return null;
      });
      m.setMockMethodCallHandler(const MethodChannel('xedap/guard'), (c) async {
        calls.add(c.method);
        return c.method == 'askPermissions' ? true : null;
      });
    });

    Future<void> open(WidgetTester t, List<Ride> l) async {
      t.view.physicalSize = const Size(320 * 3, 693 * 3);
      t.view.devicePixelRatio = 3;
      t.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: HeartHomeScreen(load: () async => l)));
      await t.pump(const Duration(milliseconds: 100));
    }

    testWidgets('chưa đi: chuyến gần nhất, ‹ › đổi chuyến, chạm bản đồ thì phóng to', (t) async {
      await open(t, [a, b]);
      expect(find.text('Chuyến gần nhất · 30/12'), findsOneWidget);
      expect(find.text('${a.heart!.avg}'), findsOneWidget);
      expect(find.text('Vừa sức'), findsOneWidget);
      await t.tap(find.byTooltip('Chuyến mới hơn')); // đang ở mới nhất: không đổi
      await t.pump();
      expect(find.text('Chuyến gần nhất · 30/12'), findsOneWidget);
      await t.tap(find.byTooltip('Chuyến cũ hơn'));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text('Chuyến ngày 28/12/2026'), findsOneWidget);
      await t.tap(find.byTooltip('Chuyến mới hơn'));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text('Chuyến gần nhất · 30/12'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('openHeartMap')));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(RouteMapScreen), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('kéo được trang khi ngón tay đặt trên bản đồ, có bảng và biểu đồ', (t) async {
      await open(t, [a]);
      expect(find.byTooltip('Chuyến cũ hơn'), findsNothing, reason: 'một chuyến thì khỏi có mũi tên');
      await t.drag(find.byKey(const ValueKey('openHeartMap')), const Offset(0, -300));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Nhịp tim từng đoạn').hitTestable(), findsOneWidget);
      await t.scrollUntilVisible(find.text('Biểu đồ nhịp tim'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.byType(RouteMapScreen), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('chưa có chuyến nào; Bluetooth tắt thì có nút bật; ⚙ mở cài đặt dây', (t) async {
      await open(t, []);
      expect(find.textContaining('Chưa có chuyến nào đeo dây'), findsOneWidget);
      Heart.i.onEvent({'st': 'btoff'});
      await t.pump();
      await t.tap(find.text('Bật Bluetooth'));
      expect(calls, contains('enableBt'));
      Heart.i.onEvent({'st': 'on'});
      await t.pump();
      expect(find.text('Bật Bluetooth'), findsNothing);
      await t.tap(find.byIcon(Icons.settings));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(HeartScreen), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('đang đi: bản đồ chuyến đang ghi dài dần theo nhịp tim', (t) async {
      final tr = Tracker.i;
      addTearDown(() {
        tr.state = TrackState.idle;
        tr.points.clear();
        tr.hr = HrTrack();
      });
      tr.state = TrackState.running;
      tr.startTime = DateTime.now();
      tr.hr = HrTrack();
      tr.current = a.points.first.latLng;
      await open(t, [a]);
      expect(find.text('Đang đi'), findsOneWidget);
      expect(find.textContaining('Chưa có nhịp tim nào trong chuyến này'), findsOneWidget);
      expect(find.text('Chuyến gần nhất · 30/12'), findsNothing);

      Future<void> go(int from, int to) async {
        for (var i = from; i < to; i++) {
          tr.points.add(a.points[i]);
        }
        tr.current = tr.points.last.latLng;
        for (final p in a.heart!.points.where((p) => p.t >= from * 5 && p.t < to * 5)) {
          tr.hr.feed(DateTime.now(), p.t, 118, limit: 0, meters: p.m.toDouble());
        }
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        tr.notifyListeners();
        await t.pump();
        await t.pump(const Duration(milliseconds: 100));
      }

      await go(0, 60);
      expect(find.text('118'), findsWidgets);
      expect(find.text('Vừa sức'), findsWidgets);
      await go(60, 240); // ra khỏi khung: bản đồ tự thu lại, không lỗi
      expect(find.textContaining('Chưa có nhịp tim nào'), findsNothing);
      expect(t.takeException(), isNull);
    });
  });
}
