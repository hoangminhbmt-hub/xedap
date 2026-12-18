@Tags(['network'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/poi.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('tìm địa điểm dọc một đoạn đường ở Buôn Ma Thuột (cần mạng)', () async {
    HttpOverrides.global = null; // flutter_test chặn mạng thật
    final route = [for (var i = 0; i <= 30; i++) LatLng(12.6667 + i * 0.0004, 108.0378 + i * 0.0003)];
    final p = await fetchPois(route);
    expect(p, isNotNull);
    // ignore: avoid_print
    for (final x in p!.take(15)) print('${x.prio} ${x.icon} ${x.name}');
    expect(p, isNotEmpty);
  }, timeout: const Timeout(Duration(seconds: 90)));
}
