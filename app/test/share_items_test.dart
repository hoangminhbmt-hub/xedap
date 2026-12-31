import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/screens/share_screen.dart';
import 'package:hanh_trinh/settings.dart';
import 'package:hanh_trinh/share_items.dart';
import 'package:hanh_trinh/sharing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('ô tích: bỏ tích là mất trên ảnh, tích lại là hiện, nhớ cho lần sau', (t) async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.i.load();
    final tmp = Directory.systemTemp.createTempSync('si').path;
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final ch in ['plugins.flutter.io/path_provider', 'xedap/guard']) {
      m.setMockMethodCallHandler(MethodChannel(ch), (c) async => c.method.contains('Directory') ? tmp : null);
    }
    final ride = Sharing.demoRide();
    // không dùng pumpAndSettle: vòng xoay "đang tra địa danh" quay mãi
    Future<void> settle() async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
    }

    t.view.physicalSize = const Size(321 * 3, 693 * 3);
    t.view.devicePixelRatio = 3;
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: ShareScreen(ride)));
    await t.pump(const Duration(milliseconds: 300));
    // nền tối: khỏi tải bản đồ
    await t.tap(find.text('Tối'));
    await t.pump(const Duration(milliseconds: 300));
    final line = find.textContaining('cao nhất', findRichText: true);
    expect(line, findsOneWidget);
    expect(find.text('Vừa sức'), findsOneWidget);
    expect(find.text('Leo dốc'), findsOneWidget);

    await t.tap(find.text('Chọn mục hiện trên ảnh'));
    await settle();
    expect(find.text('Số bước'), findsNothing, reason: 'xe đạp không có số bước');
    expect(find.text('Thời tiết'), findsNothing, reason: 'chuyến không có thời tiết');
    await t.tap(find.text('Nhịp tim'));
    await t.tap(find.text('Leo dốc').last);
    await settle();
    expect(line, findsNothing);
    expect(find.text('Vừa sức'), findsOneWidget, reason: 'màu là mục riêng');
    await t.tap(find.text('Màu nhịp tim'));
    await settle();
    expect(find.text('Vừa sức'), findsNothing);
    await t.tap(find.text('Xong'));
    await settle();
    expect(find.text('Leo dốc'), findsNothing);
    expect(t.takeException(), isNull);

    // mở app lần sau vẫn nhớ
    AppSettings.i.shareHide = [];
    await AppSettings.i.load();
    expect(ShareItem.heart.on, isFalse);
    expect(ShareItem.kcal.on, isTrue);
    ShareItem.heart.set(true);
    await t.pump();
    expect(line, findsOneWidget);
    AppSettings.i.update((s) => s.shareHide = []);
  });
}
