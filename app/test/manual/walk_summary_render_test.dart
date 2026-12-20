@Tags(['network'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/models.dart';
import 'package:hanh_trinh/places.dart';
import 'package:hanh_trinh/screens/summary_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File('C:/dev/flutter/bin/cache/artifacts/material_fonts/$f').readAsBytesSync())));
  }
  await l.load();
}

/// Buổi đi bộ mẫu ~1,8 km quanh Buôn Ma Thuột: 5 đoạn đường
Ride demoWalk() {
  const lat0 = 12.668, lng0 = 108.038, mLat = 1 / 110574.0, mLng = 1 / 108640.0;
  final t0 = DateTime(2026, 12, 21, 4, 35);
  final pts = <TrackPoint>[];
  final marks = <PlaceMark>[];
  var x = 0.0, y = 0.0, d = 0.0;
  for (final (dx, dy, len, name) in [
    (1.0, 0.0, 120.0, 'Đường Nguyễn Tất Thành'),
    (0.0, 1.0, 260.0, 'Hẻm 45 Nguyễn Tất Thành'),
    (-1.0, 0.0, 560.0, 'Đường Lê Duẩn'),
    (0.0, -1.0, 430.0, 'Đường Phan Bội Châu'),
    (1.0, 0.0, 440.0, 'Đường Nguyễn Tất Thành'),
  ]) {
    marks.add(PlaceMark('Phường Tân Lợi', 'Đắk Lắk', d / 1000, lat0 + y * mLat, lng0 + x * mLng,
        t0.add(Duration(seconds: (d / 1.15).round())), name));
    for (var s = 5.0; s <= len; s += 5) {
      pts.add(TrackPoint(lat0 + y * mLat, lng0 + x * mLng, 500, 1.15, t0.add(Duration(seconds: (d / 1.15).round()))));
      x += dx * 5;
      y += dy * 5;
      d += 5;
    }
  }
  pts.add(TrackPoint(lat0 + y * mLat, lng0 + x * mLng, 500, 1.15, t0.add(Duration(seconds: (d / 1.15).round()))));
  final sec = (d / 1.15).round();
  return Ride(
    id: 'w1',
    mode: VehicleMode.walk,
    start: t0,
    distanceM: d,
    maxKmh: 5.2,
    elevGain: 4,
    kcal: 96,
    movingSec: sec,
    elapsedSec: sec + 60,
    points: pts,
    places: marks,
    pois: const [],
    streetsTried: true,
  );
}

/// Dựng màn Tổng kết buổi đi bộ ra PNG. OUT, SCALE, W, SEG (chạm đoạn số mấy, 0 = không)
void main() {
  testWidgets('tổng kết đi bộ (thủ công)', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.runAsync(() async {
      await _font('Roboto', ['roboto-regular.ttf', 'roboto-bold.ttf', 'roboto-black.ttf']);
      await _font('MaterialIcons', ['materialicons-regular.otf']);
    });
    final w = double.parse(Platform.environment['W'] ?? '360');
    t.view.physicalSize = Size(w * 3, 1500 * 3);
    t.view.devicePixelRatio = 3;
    t.platformDispatcher.textScaleFactorTestValue = double.parse(Platform.environment['SCALE'] ?? '1');
    await t.pumpWidget(RepaintBoundary(
        key: const ValueKey('s'),
        child: MaterialApp(
            theme: ThemeData.dark().copyWith(textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Roboto')),
            home: SummaryScreen(demoWalk()))));
    await t.pump(const Duration(milliseconds: 300));
    final seg = int.parse(Platform.environment['SEG'] ?? '0');
    if (seg > 0) {
      await t.tap(find.textContaining('$seg · '));
      await t.pump(const Duration(milliseconds: 300));
    }
    await t.runAsync(() async {
      final img = await t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('s'))).toImage(pixelRatio: 1.2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File(Platform.environment['OUT'] ?? 'walk.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
