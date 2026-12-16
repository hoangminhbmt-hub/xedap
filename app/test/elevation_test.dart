import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/elevation.dart';

void main() {
  test('đường bằng có nhiễu GPS ±8 m: leo dốc gần 0', () {
    final rnd = Random(1);
    final alts = [for (var i = 0; i < 900; i++) 500 + (rnd.nextDouble() - 0.5) * 16];
    expect(elevationGain(alts), lessThan(25));
  });

  test('lên dốc thật 60 m vẫn được tính', () {
    final rnd = Random(2);
    final alts = [
      for (var i = 0; i < 600; i++) 400 + (i < 300 ? i * 0.2 : 60) + (rnd.nextDouble() - 0.5) * 6
    ];
    final g = elevationGain(alts);
    expect(g, greaterThan(45));
    expect(g, lessThan(80));
  });

  test('bỏ điểm độ cao 0', () {
    expect(elevationGain([0, 0, 0, 0]), 0);
  });
}
