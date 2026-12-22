@Tags(['network'])
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/main.dart';
import 'package:hanh_trinh/screens/settings_screen.dart';
import 'package:hanh_trinh/screens/summary_screen.dart';
import 'package:hanh_trinh/settings.dart';
import 'package:hanh_trinh/sharing.dart';
import 'package:hanh_trinh/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PAGE=1: cả trang Cài đặt trong một ảnh dài.
/// Ảnh chỉ đường tới "Tạo chuyến mẫu", khoanh đỏ chỗ cần bấm. OUT = tiền tố tên file
void main() {
  testWidgets('ảnh hướng dẫn (thủ công)', (t) async {
    final page = Platform.environment['PAGE'] == '1';
    SharedPreferences.setMockInitialValues({'birthYear': 1966, 'hrLimit': 130});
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
    t.view.physicalSize = Size(double.parse(Platform.environment['W'] ?? '320') * 3, (page ? 4200 : 693) * 3);
    t.view.devicePixelRatio = 3;
    t.view.padding = const FakeViewPadding(top: 43 * 3, bottom: 14 * 3);
    t.platformDispatcher.textScaleFactorTestValue = double.parse(Platform.environment['SCALE'] ?? '1.3');
    final mark = ValueNotifier<Rect?>(null);
    final body = ValueNotifier<Widget>(const Home());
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
        builder: (c, w) => ValueListenableBuilder(
          valueListenable: mark,
          builder: (c, r, _) => Stack(children: [
            w!,
            if (r != null)
              Positioned.fromRect(
                rect: r,
                child: IgnorePointer(
                    child: Container(
                        decoration: BoxDecoration(
                            border: Border.all(color: const Color(0xFFFF2020), width: 5),
                            borderRadius: BorderRadius.circular(14)))),
              ),
          ]),
        ),
        home: ValueListenableBuilder(valueListenable: body, builder: (c, w, _) => w),
      ),
    ));
    await t.pump(const Duration(milliseconds: 500));
    Future<void> shot(int n, Finder? f, {double grow = 4}) async {
      mark.value = f == null ? null : t.getRect(f).inflate(grow);
      await t.pump(const Duration(milliseconds: 500));
      await t.runAsync(() async {
        final img =
            await t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('s'))).toImage(pixelRatio: 1.5);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('${Platform.environment['OUT'] ?? 'guide'}$n.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
      mark.value = null;
    }

    final tab = find.widgetWithText(NavigationDestination, 'Cài đặt');
    await shot(1, tab, grow: -2);
    await t.tap(tab);
    await t.pump(const Duration(milliseconds: 600));
    if (page) return shot(9, null);
    final item = find.widgetWithText(ListTile, 'Tạo chuyến mẫu');
    // danh sách của tab Cài đặt (tab khác vẫn còn dựng ngầm)
    final list = find.descendant(of: find.byType(SettingsScreen), matching: find.byType(ListView));
    await t.drag(list, const Offset(0, -1000), warnIfMissed: false);
    await t.pump(const Duration(milliseconds: 300));
    await shot(4, null);
    final off = find.text('Nhắc tắt app cho đỡ tốn pin');
    for (var i = 0; i < 30 && (off.evaluate().isEmpty || t.getTopLeft(off).dy > 110); i++) {
      await t.drag(list, const Offset(0, -60), warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 100));
    }
    await shot(5, null);
    for (var i = 0; i < 12; i++) {
      await t.drag(list, const Offset(0, -900), warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.pump(const Duration(milliseconds: 600));
    await shot(2, item, grow: 0);
    body.value = SummaryScreen(Sharing.demoRide());
    await t.pump(const Duration(milliseconds: 500));
    final stage = find.text('Nhịp tim từng đoạn');
    for (var i = 0; i < 25 && stage.evaluate().isEmpty; i++) {
      await t.drag(find.byType(ListView).first, const Offset(0, -150), warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.drag(find.byType(ListView).first, const Offset(0, -250), warnIfMissed: false);
    await t.pump(const Duration(milliseconds: 500));
    await shot(3, null);
  }, semanticsEnabled: false);
}
