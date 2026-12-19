import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/reminders.dart';

void main() {
  final now = DateTime(2026, 12, 19, 14, 0); // T7 14:00
  const daily = RideSchedule(null, 270, 420); // đạp 4:30–7:00 hằng ngày

  test('nhắc mỗi ngày 20:00 -> báo buổi đạp sáng mai', () {
    const r = Reminder(at: 1200);
    final t = r.nextTime(now)!;
    expect(t, DateTime(2026, 12, 19, 20));
    expect(daily.rideAfter(t), DateTime(2026, 12, 20));
  });

  test('báo thức mỗi ngày 4:00 -> báo buổi đạp 4:30 cùng sáng', () {
    const r = Reminder(at: 240, alarm: true);
    final t = r.nextTime(now)!;
    expect(t, DateTime(2026, 12, 20, 4));
    expect(daily.rideAfter(t), DateTime(2026, 12, 20));
  });

  test('đi xa: đạp T7 27/12, nhắc T4 24/12 9:00 -> báo buổi 27/12', () {
    final trip = RideSchedule(DateTime(2026, 12, 27), 330, 480);
    const r = Reminder(date: '2026-12-24', at: 540);
    final t = r.nextTime(now)!;
    expect(t, DateTime(2026, 12, 24, 9));
    expect(trip.rideAfter(t), DateTime(2026, 12, 27));
    // sau buổi hẹn thì không còn buổi nào của lịch hẹn
    expect(trip.rideAfter(DateTime(2026, 12, 27, 6)), isNull);
    // buổi hẹn qua rồi -> về hằng ngày
    expect(RideSchedule.of('2026-12-18', 270, 420, now).planDate, isNull);
  });

  test('tới hạn: sớm 10 phút .. trễ 3 giờ, qua nửa đêm vẫn nhận', () {
    const r = Reminder(at: 23 * 60 + 50);
    expect(
      r.dueAround(DateTime(2026, 12, 20, 0, 30)),
      DateTime(2026, 12, 19, 23, 50),
    );
    expect(
      r.dueAround(DateTime(2026, 12, 19, 23, 41)),
      DateTime(2026, 12, 19, 23, 50),
    );
    expect(r.dueAround(DateTime(2026, 12, 19, 23, 30)), isNull);
    const d = Reminder(date: '2026-12-19', at: 600);
    expect(d.nextTime(now), isNull); // 10:00 hôm nay đã qua
    expect(d.expired(now), isTrue);
  });

  test('lưu / đọc', () {
    final l = [
      const Reminder(at: 1200),
      const Reminder(date: '2026-12-27', at: 315, alarm: true),
    ];
    final back = Reminder.decode(Reminder.encode(l));
    expect(back[1].date, '2026-12-27');
    expect(back[1].alarm, isTrue);
    expect(reminderDay(back[0], now), 'Mỗi ngày');
    expect(
      reminderDay(const Reminder(date: '2026-12-20', at: 0), now),
      'Ngày mai',
    );
  });

  test('đặt nhắc 16:30 lúc 16:25 -> chạy 16:30 hôm nay (lỗi 1.10.7: bị dời sang mai)', () {
    final at1625 = DateTime(2026, 12, 19, 16, 25);
    expect(
      nextRunTime([const Reminder(at: 990)], at1625),
      DateTime(2026, 12, 19, 16, 30),
    );
    // chỉ còn 1 phút vẫn hẹn
    expect(
      nextRunTime([const Reminder(at: 986)], at1625),
      DateTime(2026, 12, 19, 16, 26),
    );
    // chạy xong lúc 16:30 -> lần sau là 16:30 mai, không lặp
    expect(
      nextRunTime([const Reminder(at: 990)], DateTime(2026, 12, 19, 16, 30, 5)),
      DateTime(2026, 12, 20, 16, 30),
    );
    // báo thức 4:00: chạy nền 3:00 để làm mới dự báo; chọn lần sớm nhất
    expect(
      nextRunTime([
        const Reminder(at: 1200),
        const Reminder(at: 240, alarm: true),
      ], at1625),
      DateTime(2026, 12, 19, 20),
    );
    expect(
      nextRunTime([
        const Reminder(at: 240, alarm: true),
      ], DateTime(2026, 12, 20, 3, 30)),
      DateTime(2026, 12, 21, 3),
    );
    expect(nextRunTime([], at1625), isNull);
  });
}
