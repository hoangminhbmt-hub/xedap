import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/models.dart';
import 'package:hanh_trinh/screens/share_screen.dart';
import 'package:hanh_trinh/sharing.dart';

/// Lỗi 1.8.7: bấm vào khung lời nhắn, bàn phím hiện ra là các hàng nút phía trên bị gỡ,
/// khung lời nhắn bị dựng lại, mất con trỏ và bàn phím đóng ngay.
void main() {
  testWidgets('bàn phím mở: khung lời nhắn vẫn giữ con trỏ, gõ và chèn biểu tượng được', (t) async {
    final tmp = Directory.systemTemp.createTempSync('kb').path;
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final ch in ['plugins.flutter.io/path_provider', 'xedap/guard', 'dev.fluttercommunity.plus/share']) {
      m.setMockMethodCallHandler(MethodChannel(ch), (c) async => c.method.contains('Directory') ? tmp : null);
    }
    final t0 = DateTime(2026, 12, 18, 6);
    final pts = [
      for (var i = 0; i < 50; i++) TrackPoint(12.66 + i * 0.0003, 108.03 + i * 0.0002, 500, 4, t0.add(Duration(seconds: i * 10)))
    ];
    final ride = Ride(
      id: 'kb', mode: VehicleMode.bike, start: t0, distanceM: 2500, maxKmh: 25, elevGain: 5,
      kcal: 60, movingSec: 500, elapsedSec: 500, points: pts, streetsTried: true, pois: const [],
      places: [PlaceMark('Tân Lập', 'Đắk Lắk', 0, pts[0].lat, pts[0].lng, t0, 'Phan Bội Châu')],
    );
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: ShareScreen(ride, target: socialApps.firstWhere((a) => a.name == 'Zalo'))));
    await t.pump(const Duration(milliseconds: 300));

    final field = find.byType(TextField);
    expect(field, findsOneWidget);
    await t.tap(field);
    await t.pump();
    bool focused() => t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus;
    expect(focused(), isTrue);

    // Bàn phím hiện lên (chiếm ~40% màn hình)
    t.view.viewInsets = const FakeViewPadding(bottom: 950);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(focused(), isTrue, reason: 'bàn phím mở thì khung lời nhắn phải giữ con trỏ');
    expect(find.text('Vuông'), findsNothing, reason: 'hàng tuỳ chọn tạm ẩn khi gõ');

    await t.enterText(field, 'Sáng nay vui quá ');
    await t.tap(find.text('💪'));
    await t.pump();
    expect(focused(), isTrue);
    expect(t.widget<TextField>(field).controller!.text, 'Sáng nay vui quá 💪');
    expect(t.takeException(), isNull);

    // Đóng bàn phím: hàng tuỳ chọn hiện lại, chữ còn nguyên
    t.view.viewInsets = FakeViewPadding.zero;
    await t.pump();
    expect(find.text('Vuông'), findsOneWidget);
    expect(t.widget<TextField>(field).controller!.text, 'Sáng nay vui quá 💪');
  });
}
