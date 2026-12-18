@Tags(['network'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/models.dart';
import 'package:hanh_trinh/weather.dart';

/// Lấy thời tiết thật (Open-Meteo) – chạy: flutter test --run-skipped -t network
void main() {
  test('thời tiết thật cho chuyến sáng nay và chuyến 4 tháng trước', () async {
    HttpOverrides.global = null;
    Ride at(DateTime t0) => Ride(
        id: 'w', mode: VehicleMode.bike, start: t0, distanceM: 12650, maxKmh: 34, elevGain: 0,
        kcal: 300, movingSec: 3190, elapsedSec: 3190,
        points: [
          for (var i = 0; i < 20; i++)
            TrackPoint(12.67 + i * 0.001, 108.04, 500, 4, t0.add(Duration(seconds: i * 160)))
        ]);
    final now = DateTime.now();
    for (final t0 in [
      DateTime(now.year, now.month, now.day, 4, 22),
      now.subtract(const Duration(days: 120)),
    ]) {
      final r = at(t0);
      final w = await fetchWeather(r);
      expect(w, isNotNull, reason: 'không lấy được thời tiết cho $t0');
      final l = weatherLines(r.copyWith(weather: w))!;
      // ignore: avoid_print
      print('$t0: ${l.$1}${l.$2} | ${l.$3}');
    }
  }, timeout: const Timeout(Duration(seconds: 60)));
}
