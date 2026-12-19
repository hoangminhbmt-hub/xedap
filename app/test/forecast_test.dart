import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/forecast.dart';
import 'package:hanh_trinh/forecast_reminder.dart';

HourFc h(
  int hour, {
  double temp = 22,
  double? feels,
  double rain = 0,
  int pop = 0,
  double wind = 8,
  double uv = 0,
  int? aqi,
  bool light = true,
  int code = 1,
}) => HourFc(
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
  light: light,
);

DayFc day(List<HourFc> hs) => DayFc(
  date: DateTime(2026, 12, 20),
  sunrise: DateTime(2026, 12, 20, 5, 52),
  sunset: DateTime(2026, 12, 20, 17, 30),
  tMin: 18,
  tMax: 29,
  rainSum: 0,
  popMax: 0,
  code: 1,
  hours: hs,
);

void main() {
  test('chấm điểm: sáng mát, khô là rất tốt; mưa, nóng, dông bị trừ', () {
    expect(levelOf(h(6).score), Level.great);
    expect(levelOf(h(6, rain: 1.5, pop: 80).score), Level.bad);
    expect(levelOf(h(13, temp: 31, feels: 36, uv: 9).score), Level.bad);
    expect(levelOf(h(6, code: 95, pop: 60).score), Level.bad);
    expect(levelOf(h(6, pop: 55).score), Level.good);
    RidePref.current = const RidePref(960, 1110); // giờ đạp buổi chiều
    expect(h(5, light: false).score, lessThan(h(6).score));
    RidePref.current = const RidePref(
      270,
      420,
    ); // đạp 4:30–7:00: tối lúc 5h không bị trừ
    expect(h(5, light: false).score, h(6).score);
    expect(mainProblem(h(6, rain: 1.5, pop: 80)), 'mưa');
    expect(mainProblem(h(13, feels: 36)), 'nắng nóng');
  });

  test('chọn khung giờ: ưu tiên giờ đạp quen khi trời đều tốt', () {
    final d = day([
      for (var i = 0; i < 24; i++) h(i, light: i >= 6 && i <= 17),
    ]);
    RidePref.current = const RidePref(270, 420);
    final w = bestWindow(d, const RidePref(270, 420))!;
    expect(hm(w.from), '4:30'); // đúng giờ đạp quen, dù trời còn tối
    expect(hm(w.to), '7:00');
    expect(windowLine2(w, d), contains('bật đèn'));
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

  test('giờ đạp quen bị mưa thì tìm giờ khác', () {
    RidePref.current = const RidePref(270, 420);
    final d = day([
      for (var i = 0; i < 24; i++)
        i < 8 ? h(i, rain: 2, pop: 90, light: i >= 6) : h(i, light: i <= 17),
    ]);
    final w = bestWindow(d, const RidePref(270, 420))!;
    expect(w.from.hour, greaterThanOrEqualTo(8));
    final (t, b) = planMessage(
      Forecast(DateTime(2026), 0, 0, [d]),
      d,
      const RidePref(270, 420),
    );
    expect(t, 'Dự báo buổi đạp CN 20/12, 4:30–7:00');
    expect(b, contains('giờ đó mưa'));
    expect(b, contains('Trong ngày nên đạp 8:00'));
  });

  test('mưa cả ngày: nhắc nghỉ', () {
    final d = day([for (var i = 0; i < 24; i++) h(i, rain: 3, pop: 95)]);
    final (_, b) = planMessage(
      Forecast(DateTime(2026), 0, 0, [d]),
      d,
      const RidePref(270, 420),
    );
    expect(b, contains('Nên nghỉ'));
  });

  group('lịch nhắc', () {
    RemindPlan plan({
      bool prevDay = true,
      int at = 1200,
      DateTime? pd,
      DateTime? rd,
    }) => RemindPlan(
      on: true,
      prevDay: prevDay,
      at: at,
      rideFrom: 270,
      rideTo: 420,
      planDate: pd,
      remindDate: rd,
    );
    final now = DateTime(2026, 12, 19, 14, 0); // T7 14:00

    test('hằng ngày, tối hôm trước: 20:00 hôm nay báo cho ngày mai', () {
      final (t, d) = plan().next(now)!;
      expect(t, DateTime(2026, 12, 19, 20));
      expect(d, DateTime(2026, 12, 20));
      expect(
        plan().dueNow(DateTime(2026, 12, 19, 20, 3)),
        DateTime(2026, 12, 20),
      );
      expect(plan().dueNow(DateTime(2026, 12, 19, 15)), isNull);
    });

    test('hằng ngày, sáng cùng ngày: 3:45 mai báo cho mai', () {
      final (t, d) = plan(prevDay: false, at: 225).next(now)!;
      expect(t, DateTime(2026, 12, 20, 3, 45));
      expect(d, DateTime(2026, 12, 20));
    });

    test('hẹn đạp T3, nhắc CN 20:00', () {
      final p = plan(pd: DateTime(2026, 12, 22), rd: DateTime(2026, 12, 20));
      final (t, d) = p.next(now)!;
      expect(t, DateTime(2026, 12, 20, 20));
      expect(d, DateTime(2026, 12, 22));
      expect(p.dueNow(DateTime(2026, 12, 20, 20, 1)), DateTime(2026, 12, 22));
      expect(
        p.dueNow(DateTime(2026, 12, 21, 20, 1)),
        isNull,
      ); // ngày khác: không nhắc
      expect(p.next(DateTime(2026, 12, 20, 21)), isNull); // đã nhắc xong
    });
  });

  test('câu đọc tiếng Việt', () {
    expect(
      toSpeech('Dự báo buổi đạp T6 25/12, 4:30–7:00. Rất tốt: 21–23° · gió ĐB 10 km/h · mưa 5%.'),
      'Dự báo buổi đạp thứ Sáu ngày 25 tháng 12, 4 giờ 30 đến 7 giờ. '
      'Rất tốt: 21 đến 23 độ, gió Đông Bắc 10 ki lô mét giờ, mưa 5 phần trăm.',
    );
  });
}
