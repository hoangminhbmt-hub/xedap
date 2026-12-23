@Tags(['network'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/fc_place.dart';
import 'package:hanh_trinh/nav.dart';
import 'package:hanh_trinh/screens/nav_screen.dart';
import 'package:hanh_trinh/screens/trip_screen.dart';
import 'package:latlong2/latlong.dart';
import 'package:hanh_trinh/settings.dart';
import 'package:hanh_trinh/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File('C:/dev/flutter/bin/cache/artifacts/material_fonts/$f').readAsBytesSync())));
  }
  await l.load();
}

/// Dựng mục Du lịch ra PNG (dữ liệu thật). W, H, SCALE, OUT, SCREEN=list|list2|map|pick|dates|cal|stay|stay2|nav|pickmap|booked|ask
void main() {
  testWidgets('mục Du lịch (thủ công)', (t) async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({
      'trip': jsonEncode({
        'place': const FcPlace('Hồ Xuân Hương, Đà Lạt, Lâm Đồng', 11.9417, 108.4465).toJson(),
        if (Platform.environment['SCREEN'] == 'booked')
          'booked': [{'s': {'n': 'Ngoc Mai Guesthouse', 't': 'hostel', 'a': 11.9356437, 'o': 108.4328188}, 'f': '2099-12-23', 'n': 1, 'g': 2}],
        'saved': [{'n': 'Sammy', 't': 'hotel', 'a': 11.9356437, 'o': 108.4328188, 'p': '+84633545454'},
          if (Platform.environment['SCREEN'] == 'saved') ...[
            {'n': 'Dalat Palace', 't': 'hotel', 'a': 11.93712, 'o': 108.44168},
            {'n': 'Colline', 't': 'hotel', 'a': 11.94325, 'o': 108.43540},
            {'n': 'Ngọc Lan', 't': 'hotel', 'a': 11.94136, 'o': 108.43693},
            {'n': 'Du Parc', 't': 'hotel', 'a': 11.93763, 'o': 108.43920},
          ],
        ],
      }),
    });
    await t.runAsync(() async {
      await AppSettings.i.load();
      await _font('Roboto', ['roboto-regular.ttf', 'roboto-bold.ttf', 'roboto-black.ttf']);
      await _font('MaterialIcons', ['materialicons-regular.otf']);
    });
    double env(String k, double d) => double.parse(Platform.environment[k] ?? '$d');
    t.view.physicalSize = Size(env('W', 320) * 3, env('H', 690) * 3);
    t.view.devicePixelRatio = 3;
    // thanh trạng thái / thanh cử chỉ như máy thật
    t.view.padding = const FakeViewPadding(top: 43 * 3, bottom: 14 * 3);
    t.view.viewPadding = t.view.padding;
    t.platformDispatcher.textScaleFactorTestValue = env('SCALE', 1.5);
    Future<void> wait(bool Function() ok, {int max = 60}) async {
      for (var k = 0; k < max && !ok(); k++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 400)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }
    Future<void> settle() async {
      for (var k = 0; k < 8; k++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }
    final base = ThemeData(
        brightness: Brightness.dark,
        fontFamily: 'Roboto',
        scaffoldBackgroundColor: kBg,
        colorScheme: const ColorScheme.dark(primary: kAccent, onPrimary: Colors.black, secondary: kStart, surface: kPanel),
        appBarTheme: const AppBarTheme(backgroundColor: kBg, centerTitle: false));
    await t.pumpWidget(RepaintBoundary(
        key: const ValueKey('s'),
        child: MaterialApp(debugShowCheckedModeBanner: false, theme: base, home: const TripScreen(here: FcPlace('Buôn Ma Thuột, Đắk Lắk', 12.68, 108.04)))));
    final sc = Platform.environment['SCREEN'] ?? 'list';
    const hotel = LatLng(11.9356437, 108.4328188);
    if (sc == 'nav') {
      final r = (await t.runAsync(() => fetchNav(Vehicle.car, const LatLng(11.9417, 108.4465), hotel)))!;
      Navigator.push(t.element(find.byType(TripScreen)), MaterialPageRoute<void>(builder: (_) => NavScreen('Sammy', hotel, Vehicle.car, r,
          say: (_) {}, fixes: Stream.fromIterable([Fix(r.points[15], DateTime.now(), speed: 8)]))));
      await settle();
      await wait(() => false, max: 6);
    } else {
      await wait(() => find.textContaining('Đã lưu (').evaluate().isNotEmpty);
      if (sc != 'saved' && sc != 'pickmap') await wait(() => find.textContaining('gần nhất trước').evaluate().isNotEmpty);
      if (sc == 'list') await wait(() => find.text('chim bay').evaluate().isEmpty, max: 60);
    }
    if (sc == 'saved') {
      await t.tap(find.textContaining('Đã lưu ('));
      await settle();
      await wait(() => find.text('chim bay').evaluate().isEmpty, max: 40);
      await t.drag(find.byType(ListView).last, const Offset(0, -330));
      await settle();
    }
    if (sc == 'map') {
      await t.tap(find.text('Bản đồ'));
      await wait(() => false, max: 12);
    }
    if (sc == 'list2') {
      await t.drag(find.byType(ListView).last, const Offset(0, -330));
      await wait(() => false, max: 40);
    }
    if (sc == 'pickmap') {
      await t.tap(find.textContaining('Đã lưu (')); // không phụ thuộc máy chủ
      await settle();
      await t.tap(find.text('Bản đồ'));
      await wait(() => false, max: 6);
      await t.tapAt(t.getCenter(find.byIcon(Icons.directions_bike).last) + const Offset(-60, 10));
      for (final m in find.byWidgetPredicate((w) => w is GestureDetector && w.behavior == HitTestBehavior.opaque).evaluate().take(40).map((e) => e.widget).toList()) {
        if (find.text('Booking').evaluate().isNotEmpty) break;
        (m as GestureDetector).onTap?.call();
        await settle();
      }
      await wait(() => false, max: 8);
    }
    if (sc == 'pick') {
      await t.tap(find.text('Đổi').first);
      await settle();
      await t.enterText(find.byType(TextField), 'Hồ Lắk');
      await t.tap(find.text('Tìm'));
      await wait(() => find.text('Chọn').evaluate().isNotEmpty);
    }
    if (sc == 'dates' || sc == 'cal') {
      await t.tap(find.text('Đổi').at(1));
      await settle();
      if (sc == 'cal') {
        await t.tap(find.textContaining('Đến:'));
        await settle();
      }
    }
    if (sc.startsWith('stay') || sc == 'ask') {
      await t.tap(find.textContaining('Đã lưu ('));
      await settle();
      await t.ensureVisible(find.text('Sammy'));
      await t.tap(find.text('Sammy'));
      await settle();
      await wait(() => find.textContaining('phút đạp xe').evaluate().isNotEmpty);
      await wait(() => false, max: 10);
      if (sc == 'ask') {
        BookBar.fakeOpen = (_) async => true;
        await t.tap(find.text('Booking'));
        await wait(() => false, max: 12);
        for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
          t.binding.handleAppLifecycleStateChanged(s);
        }
        await settle();
      }
      if (sc == 'stay2') {
        await t.drag(find.byType(ListView).last, const Offset(0, -900));
        await settle();
        await wait(() => find.textContaining('Đang tìm').evaluate().isEmpty);
      }
    }
    await settle();
    await t.runAsync(() async {
      final img = await t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('s'))).toImage(pixelRatio: 1.2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File(Platform.environment['OUT'] ?? 'trip.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }, timeout: const Timeout(Duration(minutes: 2)));
}
