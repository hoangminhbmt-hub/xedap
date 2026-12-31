@Tags(['network'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/heart.dart';
import 'package:hanh_trinh/models.dart';
import 'package:hanh_trinh/settings.dart';
import 'package:hanh_trinh/poi.dart';
import 'package:hanh_trinh/screens/share_screen.dart';
import 'package:hanh_trinh/segments.dart';
import 'package:hanh_trinh/sharing.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File('C:/dev/flutter/bin/cache/artifacts/material_fonts/$f').readAsBytesSync())));
  }
  await l.load();
}

void main() {
  testWidgets('dựng ảnh chia sẻ mẫu ra file PNG (thủ công)', (t) async {
    HttpOverrides.global = null;
    final tmp = Directory.systemTemp.createTempSync('ht').path;
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final ch in ['plugins.flutter.io/path_provider', 'xedap/guard', 'dev.fluttercommunity.plus/share']) {
      m.setMockMethodCallHandler(MethodChannel(ch), (c) async => c.method.contains('Directory') ? tmp : null);
    }
    await t.runAsync(() async {
      await _font('Roboto', ['roboto-regular.ttf', 'roboto-bold.ttf', 'roboto-black.ttf']);
      await _font('MaterialIcons', ['materialicons-regular.otf']);
    });
    final t0 = DateTime(2026, 12, 18, 4, 23);
    final pts = [
      for (var i = 0; i <= 120; i++)
        TrackPoint(12.6667 + 0.03 * (i / 120) + 0.012 * ((i % 40) / 40), 108.0378 + 0.045 * (i / 120), 500, 4, t0.add(Duration(seconds: i * 20)))
    ];
    final cum = cumulative([for (final p in pts) p.latLng]);
    double k(int i) => cum[i] / 1000;
    final heart = HrLog([
      for (var i = 0; i <= 530; i++)
        (t: i * 5, m: i * 11390 ~/ 530, bpm: i < 130 ? 95 : i < 330 ? 112 : i < 440 ? 136 : 108, hi: i == 400 ? 141 : 112),
    ], peak: 141, limit: 130, maxHr: 169);
    // HIDE=heart,weather…: các mục bỏ tích; SHEET=1: mở bảng ô tích; W, H: cỡ màn hình
    AppSettings.i.shareHide = (Platform.environment['HIDE'] ?? '').split(',');
    final ride = Ride(
      heart: heart,
      id: 'demo', mode: VehicleMode.bike, start: t0, distanceM: 11390, maxKmh: 34, elevGain: 42,
      kcal: 266, movingSec: 2650, elapsedSec: 2700, points: pts, streetsTried: true,
      weather: const Weather(temp: 22, tempMin: 22, tempMax: 23, feels: 25, rain: 0, wind: 11,
          gust: 22, humidity: 89, code: 3, windDir: 60, uv: 0, aqi: 27),
      places: [
        PlaceMark('Tân Lập', 'Đắk Lắk', 0, pts[0].lat, pts[0].lng, t0, 'Phan Bội Châu'),
        PlaceMark('Tân Lập', 'Đắk Lắk', k(41), pts[41].lat, pts[41].lng, t0, 'Y Jút'),
        PlaceMark('Tân An', 'Đắk Lắk', k(80), pts[80].lat, pts[80].lng, t0, 'Nguyễn Tất Thành'),
        PlaceMark('Buôn Ma Thuột', 'Đắk Lắk', k(118), pts[118].lat, pts[118].lng, t0, 'Lê Duẩn'),
      ],
      pois: [Poi('Công viên Nguyễn Tất Thành', '🌳', 1, pts[40].lat, pts[40].lng, 40), Poi('Chợ Tân Thành', '🛒', 1, pts[90].lat, pts[90].lng, 90),
        Poi('Trường THPT Chu Văn An', '🏫', 2, pts[20].lat, pts[20].lng, 20),
        Poi('Chùa Khải Đoan', '🛕', 2, pts[70].lat, pts[70].lng, 70),
        Poi('Petrolimex số 5', '⛽', 2, pts[110].lat, pts[110].lng, 110),
        Poi('Khách sạn Sài Gòn', '🏨', 3, pts[30].lat, pts[30].lng, 30),
        Poi('Cà phê Trung Nguyên', '☕', 4, pts[50].lat, pts[50].lng, 50),
        Poi('Quán bún bò Huế', '🍜', 4, pts[100].lat, pts[100].lng, 100)],
    );
    t.view.physicalSize = Size(double.parse(Platform.environment['W'] ?? '360') * 3, double.parse(Platform.environment['H'] ?? '800') * 3);
    t.view.devicePixelRatio = 3;
    t.platformDispatcher.textScaleFactorTestValue = double.parse(Platform.environment['SCALE'] ?? '1');
    await t.pumpWidget(MaterialApp(theme: ThemeData.dark().copyWith(textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Roboto')), builder: (_, w) => RepaintBoundary(key: const ValueKey('screen'), child: w), home: ShareScreen(ride, target: socialApps.firstWhere((a) => a.name == 'Zalo'))));
    // STORY=1: khổ dọc; DARK=1: nền tối
    await t.pump();
    if (Platform.environment['STORY'] != null) await t.tap(find.text('Story'));
    if (Platform.environment['DARK'] != null) await t.tap(find.text('Tối'));
    for (var k = 0; k < 12; k++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 700)));
      await t.pump(const Duration(milliseconds: 100));
    }
    if (Platform.environment['SHEET'] != null) {
      await t.tap(find.text('Chọn mục hiện trên ảnh'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
    }
    final rb = t.renderObject<RenderRepaintBoundary>(
        find.descendant(of: find.byType(FittedBox), matching: find.byType(RepaintBoundary)).first);
    await t.runAsync(() async {
      final img = await rb.toImage(pixelRatio: 6);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File(Platform.environment['OUT'] ?? 'share_demo.png').writeAsBytesSync(png!.buffer.asUint8List());
      final sb = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('screen')));
      final si = await sb.toImage(pixelRatio: 1.5);
      final sp = await si.toByteData(format: ui.ImageByteFormat.png);
      File((Platform.environment['OUT'] ?? 'share_demo.png').replaceAll('.png', '_screen.png')).writeAsBytesSync(sp!.buffer.asUint8List());
    });
  }, timeout: const Timeout(Duration(minutes: 2)));
}
