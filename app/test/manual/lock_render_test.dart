@Tags(['network'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/app_lock.dart';
import 'package:hanh_trinh/screens/lock_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File('C:/dev/flutter/bin/cache/artifacts/material_fonts/$f').readAsBytesSync())));
  }
  await l.load();
}

/// Dựng màn khoá ra PNG. W, H, SCALE, OUT, SCREEN=lock|wrong|wait|setup|settings
void main() {
  testWidgets('màn khoá (thủ công)', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.runAsync(() async {
      await _font('Roboto', ['roboto-regular.ttf', 'roboto-bold.ttf', 'roboto-black.ttf']);
      await _font('MaterialIcons', ['materialicons-regular.otf']);
      await AppLock.i.load();
      await AppLock.i.setPin('2468');
    });
    AppLock.fakeBio = true;
    final w = double.parse(Platform.environment['W'] ?? '320');
    final h = double.parse(Platform.environment['H'] ?? '640');
    t.view.physicalSize = Size(w * 3, h * 3);
    t.view.devicePixelRatio = 3;
    t.platformDispatcher.textScaleFactorTestValue = double.parse(Platform.environment['SCALE'] ?? '1');
    final screen = Platform.environment['SCREEN'] ?? 'lock';
    Widget home = const LockScreen();
    if (screen == 'setup') home = const PinSetupScreen();
    if (screen == 'settings') {
      home = Scaffold(
          appBar: AppBar(title: const Text('Cài đặt')),
          body: ListView(children: const [
            Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text('Khoá ứng dụng', style: TextStyle(color: Color(0xFFFFD400), fontWeight: FontWeight.w800))),
            LockSettings(),
          ]));
    }
    await t.pumpWidget(RepaintBoundary(
        key: const ValueKey('s'),
        child: MaterialApp(
            theme: ThemeData.dark().copyWith(textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Roboto')),
            home: home)));
    await t.pump(const Duration(milliseconds: 300));
    Future<void> type(String p) async {
      for (final c in p.split('')) {
        await t.tap(find.text(c).last);
        await t.pump();
      }
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 400)));
      await t.pump(const Duration(milliseconds: 200));
    }
    if (screen == 'wrong') await type('1357');
    if (screen == 'wait') {
      for (var k = 0; k < 5; k++) {
        await type('1357');
      }
    }
    if (screen == 'setup' && Platform.environment['STEP'] == '2') await type('2468');
    if (screen == 'part') {
      await t.tap(find.text('2'));
      await t.tap(find.text('4'));
    }
    await t.pump(const Duration(milliseconds: 300));
    await t.runAsync(() async {
      final img = await t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('s'))).toImage(pixelRatio: 1.2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File(Platform.environment['OUT'] ?? 'lock.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
    await t.pump(const Duration(seconds: 2));
    AppLock.fakeBio = null;
  });
}
