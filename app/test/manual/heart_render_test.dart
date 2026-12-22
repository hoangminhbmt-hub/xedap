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
import 'package:hanh_trinh/places.dart';
import 'package:hanh_trinh/models.dart';
import 'package:hanh_trinh/screens/heart_screen.dart';
import 'package:hanh_trinh/screens/ride_screen.dart';
import 'package:hanh_trinh/settings.dart';
import 'package:hanh_trinh/sharing.dart';
import 'package:hanh_trinh/tracker.dart';
import 'package:hanh_trinh/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Dựng các màn nhịp tim ra PNG. OUT, SCREEN=setup|ride|walk|stages|sum, SCALE, BPM (0 = đang tìm), H
void main() {
  testWidgets('dựng màn nhịp tim ra PNG (thủ công)', (t) async {
    final e = Platform.environment;
    final sc = e['SCREEN'] ?? 'ride', bpm = int.parse(e['BPM'] ?? '118');
    SharedPreferences.setMockInitialValues({
      if (sc == 'walk') 'mode': VehicleMode.walk.index,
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
    if (sc == 'ride' || sc == 'walk' || sc == 'stages') {
      final tr = Tracker.i;
      tr.state = TrackState.running;
      tr.startTime = DateTime.now().subtract(const Duration(minutes: 31));
      tr.distance = sc == 'walk' ? 690 : 8420;
      tr.curKmh = 17;
      tr.maxKmh = 27.4;
      tr.kcal = 212;
      tr.movingSecForTest = 1880;
      final d = Sharing.demoRide().heart!.points;
      for (final p in d.where((p) => p.t <= 1880)) {
        tr.hr.feed(DateTime.now(), p.t, p.bpm, limit: 0, meters: p.m.toDouble());
      }
      tr.places.add(PlaceMark('Tân Lợi', 'Đắk Lắk', 0, 12.68, 108.04, DateTime.now(), 'Đường Lê Duẩn'));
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
          'stages' => const HeartStagesScreen(),
          'sum' => Scaffold(
              body: SafeArea(child: SingleChildScrollView(child: Column(children: [
                for (final h in [Sharing.demoRide().heart!]) ...[
                  HeartSummary(h),
                  Padding(padding: const EdgeInsets.all(16), child: HeartStages(h.points, maxHr: h.maxHr)),
                ],
              ])))),
          _ => Scaffold(
              body: const RideScreen(),
              bottomNavigationBar: NavigationBar(destinations: const [
                NavigationDestination(icon: Icon(Icons.directions_bike), label: 'Chạy'),
                NavigationDestination(icon: Icon(Icons.history), label: 'Lịch sử'),
              ]),
            ),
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
    await t.runAsync(() async {
      final img = await t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('s'))).toImage(pixelRatio: 1.2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File(e['OUT'] ?? 'heart.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
