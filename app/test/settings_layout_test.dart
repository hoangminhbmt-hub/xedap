import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/models.dart';
import 'package:hanh_trinh/screens/settings_screen.dart';
import 'package:hanh_trinh/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Trang Cài đặt trên màn hình hẹp (320 dp), chữ to: không tràn, tiêu đề không bị bóp thành cột dọc
void main() {
  for (final scale in [1.0, 1.3, 1.5, 2.0]) {
    for (final mode in VehicleMode.values) {
      testWidgets('Cài đặt chữ ${(scale * 100).round()}%, ${mode.label}', (t) async {
        SharedPreferences.setMockInitialValues({'mode': mode.index});
        await AppSettings.i.load();
        t.view.physicalSize = const Size(320, 14000);
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearAllTestValues);
        await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: const SettingsScreen()));
        await t.pump(const Duration(milliseconds: 300));
        expect(t.takeException(), isNull);
        expect(find.text('Tạo chuyến mẫu'), findsOneWidget);
        for (final e in find.byType(ListTile).evaluate()) {
          final title = (e.widget as ListTile).title;
          if (title is! Text) continue;
          final w = t.getSize(find.byWidget(title)).width;
          expect(w, greaterThan(100), reason: 'tiêu đề bị bóp: ${title.data}');
        }
      });
    }
  }
}
