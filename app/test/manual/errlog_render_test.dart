@Tags(['network'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/error_log.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Dựng bảng Nhật ký lỗi ra PNG. SCALE, OUT
void main() {
  testWidgets('nhật ký lỗi (thủ công)', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.runAsync(() async {
      final l = FontLoader('Roboto');
      for (final f in ['roboto-regular.ttf', 'roboto-bold.ttf']) {
        l.addFont(Future.value(ByteData.sublistView(File('C:/dev/flutter/bin/cache/artifacts/material_fonts/$f').readAsBytesSync())));
      }
      await l.load();
      await ErrorLog.add('bấm Tắt hẳn');
      await ErrorLog.add('bảng Tắt hẳn lỗi', StateError('ví dụ lỗi'));
    });
    t.view.physicalSize = const Size(320 * 3, 640 * 3);
    t.view.devicePixelRatio = 3;
    t.platformDispatcher.textScaleFactorTestValue = double.parse(Platform.environment['SCALE'] ?? '1');
    await t.pumpWidget(RepaintBoundary(
        key: const ValueKey('s'),
        child: MaterialApp(
            theme: ThemeData.dark().copyWith(textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Roboto')),
            home: Builder(builder: (c) => Scaffold(body: Center(child: TextButton(onPressed: () => ErrorLog.show(c), child: const Text('mo'))))))));
    await t.tap(find.text('mo'));
    for (var k = 0; k < 5; k++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.runAsync(() async {
      final img = await t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('s'))).toImage(pixelRatio: 1.2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File(Platform.environment['OUT'] ?? 'err.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
