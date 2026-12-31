@Tags(['network'])
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/heart.dart';
import 'package:hanh_trinh/main.dart' show Home;
import 'package:hanh_trinh/places.dart';
import 'package:hanh_trinh/models.dart';
import 'package:hanh_trinh/screens/heart_home_screen.dart';
import 'package:hanh_trinh/screens/heart_screen.dart';
import 'package:hanh_trinh/screens/summary_screen.dart';
import 'package:hanh_trinh/settings.dart';
import 'package:hanh_trinh/sharing.dart';
import 'package:hanh_trinh/tracker.dart';
import 'package:hanh_trinh/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Dựng các màn nhịp tim ra PNG. OUT, SCREEN=setup|idle|idlewalk|ride|walk|home|live|none|sum|detail, SCALE, BPM (0 = đang tìm), H
void main() {
  testWidgets('dựng màn nhịp tim ra PNG (thủ công)', (t) async {
    final e = Platform.environment;
    final sc = e['SCREEN'] ?? 'ride', bpm = int.parse(e['BPM'] ?? '118');
    SharedPreferences.setMockInitialValues({
      if (sc == 'walk' || sc == 'idlewalk') 'mode': VehicleMode.walk.index,
      'hrAddr': 'AA',
      'hrName': 'XOSS',
      'birthYear': 1966,
      'hrLimit': 140,
    });
    await AppSettings.i.load();
    await t.runAsync(() async {
      for (final (f, l) in [
        ('Roboto', ['roboto-regular.ttf', 'roboto-bold.ttf', 'roboto-black.ttf']),
        ('MaterialIcons', ['materialicons-regular.otf']),
      ]) {
        final x = FontLoader(f);
        for (final n in l) {
          x.addFont(Future.value(ByteData.sublistView(
              File('C:/dev/flutter/bin/cache/artifacts/material_fonts/$n').readAsBytesSync())));
        }
        await x.load();
      }
    });
    if (sc == 'ride' || sc == 'walk' || sc == 'live') {
      final tr = Tracker.i;
      tr.state = TrackState.running;
      tr.startTime = DateTime.now().subtract(const Duration(minutes: 31));
      tr.distance = sc == 'walk' ? 690 : 8420;
      tr.curKmh = 17;
      tr.maxKmh = 27.4;
      tr.kcal = 212;
      tr.movingSecForTest = 1880;
      final demo = Sharing.demoRide(lat: 12.68, lng: 108.04);
      for (final p in demo.points.where((p) => p.time.difference(demo.start).inSeconds <= 1880)) {
        tr.points.add(p);
      }
      tr.current = tr.points.last.latLng;
      final d = demo.heart!.points;
      for (final p in d.where((p) => p.t <= 1880)) {
        tr.hr.feed(DateTime.now(), p.t, p.bpm, limit: 0, meters: p.m.toDouble());
      }
      tr.places.add(PlaceMark('Tân Lợi', 'Đắk Lắk', 0, 12.68, 108.04, DateTime.now(), 'Đường Lê Duẩn'));
    }
    if (sc != 'setup') {
      Tracker.i.place = const Place('Phùng Chí Kiên', 'Buôn Ma Thuột', 'Đắk Lắk');
    }
    t.view.physicalSize = Size(320 * 3, double.parse(e['H'] ?? '693') * 3);
    t.view.devicePixelRatio = 3;
    // thanh trạng thái, thanh cử chỉ; màn Chạy còn thanh tab dưới 80 dp
    t.view.padding = const FakeViewPadding(top: 43 * 3, bottom: 14 * 3);
    t.platformDispatcher.textScaleFactorTestValue = double.parse(e['SCALE'] ?? '1.3');
    await t.pumpWidget(RepaintBoundary(
      key: const ValueKey('s'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          fontFamily: 'Roboto',
          scaffoldBackgroundColor: kBg,
          colorScheme: const ColorScheme.dark(
              primary: kAccent, onPrimary: Colors.black, secondary: kStart, surface: kPanel, error: kDanger),
        ),
        home: switch (sc) {
          'setup' => const HeartScreen(),
          'home' => HeartHomeScreen(load: () async => [Sharing.demoRide(lat: 12.68, lng: 108.04)]),
          'home2' => HeartHomeScreen(load: () async => [
              for (final (i, km) in [(2, 5400), (6, 12100), (9, 8800)])
                Ride.fromJson({...Sharing.demoRide(lat: 12.68, lng: 108.04).toJson(), 'id': 'r$i', 'dist': km,
                    'start': DateTime(2026, 12, 30 - i, 4, 50).millisecondsSinceEpoch}),
            ]),
          'live' || 'none' => HeartHomeScreen(load: () async => []),
          'sum' => SummaryScreen(Sharing.demoRide(lat: 12.68, lng: 108.04)),
          'detail' => HeartDetailScreen(Sharing.demoRide().heart!),
          _ => const Home(),
        },
      ),
    ));
    await t.pump(const Duration(milliseconds: 100));
    Heart.i.onEvent({'st': bpm > 0 ? 'on' : 'search'});
    if (bpm > 0) {
      Heart.i.onEvent({'bat': 90});
      Heart.i.onEvent({'hr': Uint8List.fromList([0, bpm])});
    }
    Tracker.i.crashIsTest = false;
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    Tracker.i.notifyListeners();
    await t.pump(const Duration(milliseconds: 300));
    if (sc == 'home2') {
      await t.tap(find.byTooltip('Chuyến cũ hơn'));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300)); // khung sau: bản đồ thu vừa, nút đổi màu
    }
    if (e['TAP'] == '1') {
      // từ màn Chạy: chạm dòng nhịp tim
      await t.tap(find.byType(HeartBar));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
    }
    if (e['TAB'] != null) {
      await t.tap(find.text(e['TAB']!)); // sang tab khác, vd Lịch sử
      await t.pump(const Duration(milliseconds: 600));
    }
    final down = double.parse(e['DOWN'] ?? '0'); // kéo trang xuống
    if (down > 0) {
      await t.drag(find.byType(ListView).first, Offset(0, -down));
      await t.pump(const Duration(milliseconds: 300));
    }
    await t.runAsync(() async {
      final img = await t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('s'))).toImage(pixelRatio: 1.2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File(e['OUT'] ?? 'heart.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
