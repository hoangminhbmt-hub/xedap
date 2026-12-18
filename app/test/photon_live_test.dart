@Tags(['network'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/places.dart';

void main() {
  test('Photon trả tên đường ở Buôn Ma Thuột (cần mạng)', () async {
    HttpOverrides.global = null;
    final sw = Stopwatch()..start();
    final p = await Geo.photon(12.6667, 108.0378);
    // ignore: avoid_print
    print('${sw.elapsedMilliseconds} ms: ${p?.street} | ${p?.ward} | ${p?.province}');
    expect(p, isNotNull);
    expect(p!.street, isNotEmpty);
  });
}
