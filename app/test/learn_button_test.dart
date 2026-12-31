import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/models.dart';
import 'package:hanh_trinh/screens/ride_screen.dart';
import 'package:hanh_trinh/settings.dart';
import 'package:hanh_trinh/tracker.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Nút "Học đường trước" trên màn Chạy: chỉ khi chọn xe đạp và chưa đi, thay chỗ hàng số toàn 0
void main() {
  testWidgets('nút hiện lúc chưa đạp, nhường lại hàng số khi đang đạp', (t) async {
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final c in ['xedap/guard', 'xedap/heart', 'xedap/heart/events', 'xedap/guard/events']) {
      m.setMockMethodCallHandler(MethodChannel(c), (_) async => null);
    }
    SharedPreferences.setMockInitialValues({'mode': VehicleMode.bike.index});
    await AppSettings.i.load();
    t.view.physicalSize = const Size(320 * 3, 600 * 3);
    t.view.devicePixelRatio = 3;
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(() => Tracker.i.state = TrackState.idle);
    final button = find.text('Học đường trước (đạp thử)');

    await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: const RideScreen()));
    await t.pump(const Duration(milliseconds: 200));
    expect(button.hitTestable(), findsOneWidget);
    expect(find.text('Thời gian'), findsNothing);

    Tracker.i.state = TrackState.running;
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    Tracker.i.notifyListeners();
    await t.pump(const Duration(milliseconds: 200));
    expect(button, findsNothing);
    expect(find.text('Thời gian'), findsOneWidget);

    Tracker.i.state = TrackState.idle;
    AppSettings.i.update((s) => s.mode = VehicleMode.moto);
    await t.pump(const Duration(milliseconds: 200));
    expect(button, findsNothing);
    expect(find.text('Thời gian'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });
}
