@Tags(['network'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/forecast.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('tải dự báo thật Buôn Ma Thuột', () async {
    SharedPreferences.setMockInitialValues({});
    final f = (await loadForecast(12.68, 108.04, useCache: false))!;
    print('${f.days.length} ngày');
    for (final d in f.days.take(16)) {
      final w = bestWindow(d, const RidePref(270, 420));
      print('${dayShort(d.date)} ${d.tMin.round()}–${d.tMax.round()}° mưa ${d.popMax}% '
          '${w == null ? '-' : '${hm(w.from)}–${hm(w.to)} ${levelText(levelOf(w.score))} ${w.score.toStringAsFixed(1)} | ${windowLine1(w)} | ${windowLine2(w, d)}'}'
          '${w == null || w.score < 5 ? ' (${dayProblem(d)})' : ''}');
    }
    print(planMessage(f, f.days[3], const RidePref(270, 420)));
    expect(f.days.length, greaterThanOrEqualTo(14));
  });
}
