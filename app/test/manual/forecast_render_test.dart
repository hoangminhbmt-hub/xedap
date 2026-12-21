@Tags(['network'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/forecast.dart';
import 'package:hanh_trinh/reminders.dart';
import 'package:hanh_trinh/settings.dart';
import 'package:hanh_trinh/screens/forecast_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File('C:/dev/flutter/bin/cache/artifacts/material_fonts/$f').readAsBytesSync())));
  }
  await l.load();
}

/// Dựng màn Dự báo đạp xe (dữ liệu thật Buôn Ma Thuột) ra PNG. OUT, SCALE, SHEET=day|long
void main() {
  testWidgets('dựng màn dự báo ra PNG (thủ công)', (t) async {
    HttpOverrides.global = null;
    // PLACE=dalat: đang xem Đà Lạt (đi du lịch); SPORT=walk: chấm cho đi bộ
    final dalat = Platform.environment['PLACE'] == 'dalat';
    SharedPreferences.setMockInitialValues({
      if (dalat) 'fcPlace': '{"n":"Đà Lạt, Lam Dong","a":11.94646,"o":108.44193}',
      if (dalat) 'fcPlaces': '[{"n":"Đà Lạt, Lam Dong","a":11.94646,"o":108.44193},'
          '{"n":"Nha Trang, Khanh Hoa","a":12.24507,"o":109.19432}]',
      if (Platform.environment['SPORT'] == 'walk') 'fcSport': 1,
    });
    await AppSettings.i.load();
    await t.runAsync(() async {
      await _font('Roboto', ['roboto-regular.ttf', 'roboto-bold.ttf', 'roboto-black.ttf']);
      await _font('MaterialIcons', ['materialicons-regular.otf']);
      await loadForecast(dalat ? 11.94646 : 12.68, dalat ? 108.44193 : 108.04, useCache: false);
    });
    final w = double.parse(Platform.environment['W'] ?? '360');
    t.view.physicalSize = Size(w * 3, 2400);
    t.view.devicePixelRatio = 3;
    t.platformDispatcher.textScaleFactorTestValue = double.parse(Platform.environment['SCALE'] ?? '1');
    await t.pumpWidget(RepaintBoundary(
        key: const ValueKey('screen'),
        child: MaterialApp(
            theme: ThemeData.dark().copyWith(textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Roboto')),
            home: const ForecastScreen())));
    for (var k = 0; k < 6; k++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await t.pump(const Duration(milliseconds: 100));
    }
    AppSettings.i.update((x) => x.reminders = [
      const Reminder(at: 1200),
      const Reminder(at: 240, alarm: true),
      Reminder(date: dayKey(DateTime.now().add(const Duration(days: 8))), at: 315, alarm: true),
    ]);
    await t.pump();
    final sheet = Platform.environment['SHEET'];
    if (sheet == 'place' || sheet == 'placekb') {
      await t.tap(find.text('Đổi'));
      for (var k = 0; k < 6; k++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.enterText(find.byType(TextField), Platform.environment['QUERY'] ?? 'Hội An');
      if (sheet == 'placekb') {
        // bàn phím đang mở (cao ~ 300 dp)
        t.view.viewInsets = const FakeViewPadding(bottom: 900);
      } else {
        await t.tap(find.text('Tìm'));
        for (var k = 0; k < 40; k++) {
          await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
          await t.pump(const Duration(milliseconds: 100));
        }
      }
      for (var k = 0; k < 4; k++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }
    if (sheet == 'day') await t.tap(find.text('T2 21/12'));
    if (sheet == 'long') await t.tap(find.text('16 ngày'));
    if (sheet == 'plan' || sheet == 'plan2' || sheet == 'plan3') {
      await t.tap(find.byIcon(Icons.edit_calendar));
      for (var k = 0; k < 6; k++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }
    if (sheet == 'plan3') {
      // lịch hằng ngày: cuộn xuống cuối bảng
      await t.drag(find.text('1. Ngày đạp'), const Offset(0, -2000));
      for (var k = 0; k < 4; k++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }
    if (sheet == 'plan2') {
      // chọn ngày thứ 3 trong danh sách rồi cuộn xuống bước 2–3
      await t.tap(find.textContaining('/12').at(2));
      await t.pump();
      await t.drag(find.text('1. Ngày đạp'), const Offset(0, -900));
      if (Platform.environment['SAVE'] != null) await t.tap(find.text('Lưu'));
      for (var k = 0; k < 6; k++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }
    for (var k = 0; k < 10; k++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.runAsync(() async {
      final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('screen')));
      final img = await b.toImage(pixelRatio: 1.2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File(Platform.environment['OUT'] ?? 'fc.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }, timeout: const Timeout(Duration(minutes: 2)));
}
