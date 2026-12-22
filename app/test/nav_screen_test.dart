import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/nav.dart';
import 'package:hanh_trinh/screens/nav_screen.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('dẫn đường: chỗ rẽ, tắt tiếng, đi lệch thì tính lại, đến nơi', (t) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(900, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final r = parseNav(
        jsonDecode(File('test/data/nav_car.json').readAsStringSync()) as Map<String, dynamic>, Vehicle.car)!;
    final fixes = StreamController<Fix>();
    final said = <String>[];
    var asked = 0;
    NavRoute? answer;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () => Navigator.push<void>(
            c,
            MaterialPageRoute(
              builder: (_) => NavScreen('Sammy', r.points.last, Vehicle.car, r,
                  fixes: fixes.stream,
                  say: said.add,
                  reroute: (_) async {
                    asked++;
                    return answer;
                  }),
            ),
          ),
          child: const Text('mở'),
        ),
      ),
    ));
    await t.tap(find.text('mở'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Đang bắt GPS…'), findsOneWidget);

    var now = DateTime(2026);
    Future<void> at(LatLng p, int sec) async {
      now = now.add(Duration(seconds: sec));
      fixes.add(Fix(p, now, speed: 8));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
    }

    await at(r.points.first, 1);
    expect(find.text('Vòng xoay, ra lối thứ 2'), findsOneWidget);
    expect(said, isNotEmpty);

    // đi lệch 300 m: mất mạng thì báo, có mạng thì đổi sang đường mới
    final wrong = const Distance().offset(r.points[10], 300, 0);
    await at(wrong, 1);
    await at(wrong, 5);
    expect(asked, 1);
    expect(find.text('Chưa tính lại được'), findsOneWidget);
    await at(wrong, 5);
    expect(asked, 1, reason: 'chờ 15 giây mới hỏi lại');
    answer = r;
    await at(wrong, 15);
    expect(asked, 2);
    expect(find.text('Vòng xoay, ra lối thứ 2'), findsOneWidget);

    await t.tap(find.byIcon(Icons.volume_up));
    await t.pump();
    final n = said.length;
    for (final p in r.points) {
      await at(p, 3);
    }
    expect(said.length, n, reason: 'đã tắt tiếng');
    expect(find.text('Đã đến nơi'), findsOneWidget);
    await t.tap(find.text('Xong'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('mở'), findsOneWidget);
  });
}
