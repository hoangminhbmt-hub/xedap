import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/forecast.dart';

HourFc h(int hour,
        {double temp = 22, double? feels, double rain = 0, int pop = 0, double wind = 8, double uv = 0,
        int? aqi, bool light = true, int code = 1}) =>
    HourFc(
        t: DateTime(2026, 12, 20, hour),
        temp: temp,
        feels: feels ?? temp,
        rain: rain,
        wind: wind,
        gust: wind * 1.6,
        uv: uv,
        pop: pop,
        code: code,
        windDir: 90,
        aqi: aqi,
        light: light);

DayFc day(List<HourFc> hs) => DayFc(
    date: DateTime(2026, 12, 20),
    sunrise: DateTime(2026, 12, 20, 5, 52),
    sunset: DateTime(2026, 12, 20, 17, 30),
    tMin: 18,
    tMax: 29,
    rainSum: 0,
    popMax: 0,
    code: 1,
    hours: hs);

void main() {
  test('chấm điểm: sáng mát, khô là rất tốt; mưa, nóng, dông bị trừ', () {
    expect(levelOf(h(6).score), Level.great);
    expect(levelOf(h(6, rain: 1.5, pop: 80).score), Level.bad);
    expect(levelOf(h(13, temp: 31, feels: 36, uv: 9).score), Level.bad);
    expect(levelOf(h(6, code: 95, pop: 60).score), Level.bad);
    expect(levelOf(h(6, pop: 55).score), Level.good);
    expect(h(5, light: false).score, lessThan(h(6).score));
    expect(mainProblem(h(6, rain: 1.5, pop: 80)), 'mưa');
    expect(mainProblem(h(13, feels: 36)), 'nắng nóng');
  });

  test('chọn khung giờ: ưu tiên giờ đạp quen khi trời đều tốt', () {
    final d = day([for (var i = 0; i < 24; i++) h(i, light: i >= 6 && i <= 17)]);
    final w = bestWindow(d, const RidePref(270, 420))!;
    expect(w.from.hour, inInclusiveRange(5, 6)); // sáng sớm, không phải trưa
  });

  test('sáng mưa thì dời sang chiều', () {
    final d = day([
      for (var i = 0; i < 24; i++)
        i < 12 ? h(i, rain: 2, pop: 90) : h(i, temp: 24, light: i <= 17),
    ]);
    final w = bestWindow(d, const RidePref(270, 420))!;
    expect(w.from.hour, greaterThanOrEqualTo(12));
    expect(levelOf(w.score), isNot(Level.bad));
  });

  test('mưa cả ngày: nhắc nghỉ', () {
    final d = day([for (var i = 0; i < 24; i++) h(i, rain: 3, pop: 95)]);
    expect(reminderText(d, const RidePref(270, 420)), contains('mưa nhiều'));
  });
}
