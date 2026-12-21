@Tags(['network'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/app_lock.dart';
import 'package:hanh_trinh/error_log.dart';
import 'package:hanh_trinh/main.dart';
import 'package:hanh_trinh/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('bấm Tắt hẳn sau khi mở khoá', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.runAsync(() async {
      await AppSettings.i.load();
      await AppLock.i.load();
      await AppLock.i.setPin('2468');
      AppLock.i.locked = Platform.environment['LOCK'] == '1';
      final l = FontLoader('Roboto');
      for (final f in ['roboto-regular.ttf', 'roboto-bold.ttf']) {
        l.addFont(Future.value(ByteData.sublistView(File('C:/dev/flutter/bin/cache/artifacts/material_fonts/$f').readAsBytesSync())));
      }
      await l.load();
    });
    t.view.physicalSize = const Size(412 * 3, 900 * 3);
    t.view.devicePixelRatio = 3;
    await t.pumpWidget(Theme(data: ThemeData(fontFamily: 'Roboto'), child: const HanhTrinhApp()));
    for (var k = 0; k < 5; k++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    if (AppLock.i.locked) {
      for (final c in '2468'.split('')) {
        await t.tap(find.text(c).last);
        await t.pump();
      }
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 500)));
      for (var k = 0; k < 5; k++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    }
    debugPrint('khoa: ${AppLock.i.showing}');
    await t.tap(find.text('Tắt hẳn').first);
    for (var k = 0; k < 5; k++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    debugPrint('bang: ${find.text('Tắt hẳn ứng dụng?').evaluate().length}');
    await t.runAsync(() async => debugPrint('LOG ${(await ErrorLog.all()).join('\n')}'));
    final ex = t.takeException();
    debugPrint('loi: $ex');
    await t.pump(const Duration(seconds: 20));
  });
}
