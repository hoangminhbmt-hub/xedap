import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/nav.dart';
import 'package:latlong2/latlong.dart';

/// Đường thử: đi bắc 1 km, rẽ phải, đi đông 500 m, rẽ trái, đi bắc 300 m
NavRoute _l() {
  const o = LatLng(12, 108);
  const d = Distance();
  final a = d.offset(o, 1000, 0), b = d.offset(a, 500, 90), c = d.offset(b, 300, 0);
  return parseNav({
    'features': [
      {
        'properties': {'total-time': '180', 'filtered ascend': '0', 'voicehints': [[1, 5, 0, 500.0, 90], [2, 2, 0, 300.0, -90]]},
        'geometry': {'coordinates': [for (final p in [o, a, b, c]) [p.longitude, p.latitude, 400]]},
      },
    ],
  }, Vehicle.bike)!;
}

/// Điểm cách đầu đường [m] mét, lệch sang bên [side] mét
LatLng _at(NavRoute r, double m, [double side = 0]) {
  var i = 0;
  while (i < r.points.length - 2 && r.cum[i + 1] < m) {
    i++;
  }
  const d = Distance();
  final b = d.bearing(r.points[i], r.points[i + 1]);
  final p = d.offset(r.points[i], m - r.cum[i], b);
  return side == 0 ? p : d.offset(p, side, b + 90);
}

void main() {
  final t0 = DateTime(2026, 12, 22, 8);

  List<String> drive(NavGuide g, double speed, {double side = 0}) {
    final said = <String>[];
    var k = 0;
    for (var m = 0.0; m <= g.route.meters && !g.arrived; m += speed) {
      final s = g.update(Fix(_at(g.route, m, side), t0.add(Duration(seconds: k++)), speed: speed));
      if (s != null) said.add(s);
      expect(g.off, false, reason: 'ở mét $m');
    }
    return said;
  }

  test('xe đạp: đọc đúng thứ tự, mỗi câu một lần, báo đã đến', () {
    final g = NavGuide(Vehicle.bike, _l());
    expect(drive(g, 4), [
      'Đi thẳng 1 ki lô mét',
      'Còn 100 mét, rẽ phải',
      'Rẽ phải',
      'Đi thẳng 500 mét',
      'Còn 100 mét, rẽ trái',
      'Rẽ trái',
      'Đi tiếp 300 mét là đến nơi',
      'Đã đến nơi',
    ]);
    expect(g.arrived, true);
  });

  test('ô tô chạy nhanh: nhắc sớm hơn', () {
    final s = drive(NavGuide(Vehicle.car, _l()), 14);
    expect(s[1], 'Còn 400 mét, rẽ phải');
  });

  test('đi bộ: nhắc gần, giới hạn 15 km', () {
    final s = drive(NavGuide(Vehicle.walk, _l()), 1.3);
    expect(s[1], 'Còn 60 mét, rẽ phải');
    expect(s.last, 'Đã đến nơi');
    expect([tooFar(Vehicle.walk, 16000), tooFar(Vehicle.bike, 16000), tooFar(Vehicle.car, 200000)], [true, false, false]);
    expect('${googleNav(Vehicle.walk, const LatLng(11.9, 108.4))}', endsWith('mode=w'));
  });

  test('GPS lệch 15 m vẫn bám đường', () {
    expect(drive(NavGuide(Vehicle.bike, _l()), 4, side: 15).last, 'Đã đến nơi');
  });

  test('đi lệch đường quá 4 giây mới báo; không nhắc rẽ sai chỗ', () {
    final g = NavGuide(Vehicle.bike, _l());
    g.update(Fix(_at(g.route, 500), t0));
    for (var i = 1; i <= 3; i++) {
      expect(g.update(Fix(_at(g.route, 900, 120), t0.add(Duration(seconds: i)))), null);
      expect(g.off, false);
    }
    g.update(Fix(_at(g.route, 900, 120), t0.add(const Duration(seconds: 6))));
    expect(g.off, true);
    g.replace(_l());
    expect(g.off, false);
  });

  test('đi ngược lại thì báo lệch; GPS sai số lớn thì chưa kết luận', () {
    final g = NavGuide(Vehicle.bike, _l());
    g.update(Fix(_at(g.route, 600), t0));
    for (var i = 1; i < 10; i++) {
      g.update(Fix(_at(g.route, 600 - i * 30), t0.add(Duration(seconds: i * 2))));
    }
    expect(g.off, true);
    final h = NavGuide(Vehicle.bike, _l());
    for (var i = 0; i < 10; i++) {
      h.update(Fix(_at(h.route, 500, 300), t0.add(Duration(seconds: i * 2)), acc: 150));
    }
    expect(h.off, false);
  });

  test('đường ô tô thật ở Đà Lạt: có vòng xoay, đi hết đường', () {
    final r = parseNav(jsonDecode(File('test/data/nav_car.json').readAsStringSync()) as Map<String, dynamic>, Vehicle.car)!;
    expect(r.meters, closeTo(2365, 25));
    expect(r.turns.first.text, 'Vòng xoay, ra lối thứ 2');
    final s = drive(NavGuide(Vehicle.car, r), 10);
    expect(s.last, 'Đã đến nơi');
    expect(s.where((x) => x.contains('òng xoay')).length, greaterThan(3));
  });

  test('xe máy: đếm đoạn cấm, tự ước tính thời gian', () {
    final r = parseNav({
      'features': [
        {
          'properties': {
            'total-time': '9999',
            'messages': [['h'], [0, 0, 0, '300', 0, 0, 0, 0, 0, 'highway=trunk motorcycle=no oneway=yes'], [0, 0, 0, '700', 0, 0, 0, 0, 0, 'highway=trunk']],
          },
          'geometry': {'coordinates': [[108, 12], [108, 12.1]]},
        },
      ],
    }, Vehicle.moto)!;
    expect(r.banned, 300);
    expect(r.seconds, closeTo(1425, 15));
    expect(parseNav(null, Vehicle.car), null);
  });

  test('chữ và link', () {
    expect([durText(20), durText(16080), durText(7200)], ['1 phút', '4 giờ 28 phút', '2 giờ']);
    expect([distText(123), distText(1440), distText(181172)], ['120 m', '1,4 km', '181 km']);
    expect([distSay(43), distSay(290), distSay(1000), distSay(12300)], ['40 mét', '300 mét', '1 ki lô mét', '12 ki lô mét']);
    const p = LatLng(11.9, 108.4);
    expect('${googleNav(Vehicle.moto, p)}', 'google.navigation:q=11.9,108.4&mode=l');
    expect(googleWeb(Vehicle.car, p).queryParameters['travelmode'], 'driving');
  });
}
