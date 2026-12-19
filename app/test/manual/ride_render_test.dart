@Tags(['network'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/screens/ride_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File('C:/dev/flutter/bin/cache/artifacts/material_fonts/$f').readAsBytesSync())));
  }
  await l.load();
}

/// Dựng màn Chạy ra PNG. OUT, SCALE, W (bề ngang dp, mặc định 360)
void main() {
  testWidgets('dựng màn Chạy ra PNG (thủ công)', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.runAsync(() async {
      await _font('Roboto', ['roboto-regular.ttf', 'roboto-bold.ttf', 'roboto-black.ttf']);
      await _font('MaterialIcons', ['materialicons-regular.otf']);
    });
    final w = double.parse(Platform.environment['W'] ?? '360');
    t.view.physicalSize = Size(w * 3, 760 * 3);
    t.view.devicePixelRatio = 3;
    t.platformDispatcher.textScaleFactorTestValue = double.parse(Platform.environment['SCALE'] ?? '1');
    await t.pumpWidget(RepaintBoundary(
        key: const ValueKey('screen'),
        child: MaterialApp(
            theme: ThemeData.dark().copyWith(textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Roboto')),
            home: const RideScreen())));
    await t.pump(const Duration(milliseconds: 300));
    await t.runAsync(() async {
      final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('screen')));
      final img = await b.toImage(pixelRatio: 1.2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File(Platform.environment['OUT'] ?? 'ride.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }, timeout: const Timeout(Duration(minutes: 2)));
}
