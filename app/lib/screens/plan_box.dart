import 'package:flutter/material.dart';

import '../forecast.dart';
import '../forecast_reminder.dart';
import '../reminders.dart';
import '../settings.dart';
import '../widgets.dart';
import 'forecast_screen.dart' show levelColor;

/// Lịch đạp (màn Dự báo và Cài đặt dùng chung):
///   🚲 Đạp:  CN 21/12 · 4:30 → 7:00     [Đổi]
///   Nhắc tới: 🔔 Hôm nay 20:00  (3 lời nhắc)
class PlanBox extends StatelessWidget {
  final Forecast? fc;
  const PlanBox({super.key, this.fc});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppSettings.i,
    builder: (context, _) {
      final s = AppSettings.i;
      final pd = parseDay(s.planDate);
      final pref = RidePref(s.rideFrom, s.rideTo);
      // dự báo cho buổi hẹn (nếu có)
      String? lv;
      Color? lvColor;
      if (pd != null && fc != null) {
        final d = fc!.days.where((x) => dayKey(x.date) == s.planDate);
        final w = d.isEmpty ? null : prefWindow(d.first, pref);
        if (w != null) {
          final l = levelOf(w.score);
          lv = levelText(l);
          lvColor = levelColor(l);
        }
      }
      const big = TextStyle(fontSize: 16, fontWeight: FontWeight.w700);
      const dim = TextStyle(fontSize: 16, color: Colors.white70);
      Widget fit(Widget w) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: w,
      );
      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => showPlanSheet(context, fc),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
          decoration: BoxDecoration(
            border: Border.all(color: Colors.white24),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    fit(
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: RidePref.sport == Sport.walk
                                  ? '🚶 Đi:  '
                                  : '🚲 Đạp:  ',
                              style: dim,
                            ),
                            TextSpan(
                              text:
                                  '${pd == null ? 'Hằng ngày' : dayShort(pd)} · '
                                  '${fmtMin(s.rideFrom)} → ${fmtMin(s.rideTo)}',
                              style: big.copyWith(color: kAccent),
                            ),
                            if (lv != null)
                              TextSpan(
                                text: '  ● $lv',
                                style: big.copyWith(color: lvColor),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    fit(
                      Text.rich(
                        TextSpan(
                          children: [
                            const TextSpan(text: 'Nhắc tới: ', style: dim),
                            TextSpan(
                              text: remindText(s.reminders, DateTime.now()),
                              style: big.copyWith(
                                color: s.reminders.isEmpty
                                    ? Colors.white54
                                    : kAccent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              IconButton.filledTonal(
                tooltip: 'Đổi lịch ${RidePref.sport.verb}',
                style: IconButton.styleFrom(minimumSize: const Size(52, 52)),
                onPressed: () => showPlanSheet(context, fc),
                icon: const Icon(Icons.edit_calendar, size: 26),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Lời nhắc sắp tới gần nhất: "⏰ Ngày mai 4:00 (3 lời nhắc)", "Tắt"
String remindText(List<Reminder> l, DateTime now) {
  if (l.isEmpty) return 'Tắt';
  Reminder? best;
  DateTime? bt;
  for (final r in l) {
    final t = r.nextTime(now);
    if (t != null && (bt == null || t.isBefore(bt))) {
      best = r;
      bt = t;
    }
  }
  if (best == null || bt == null) return 'Tắt';
  final today = DateTime(now.year, now.month, now.day);
  final diff = DateTime(bt.year, bt.month, bt.day).difference(today).inDays;
  final day = diff == 0
      ? 'Hôm nay'
      : diff == 1
      ? 'Ngày mai'
      : dayShort(bt);
  return '${best.alarm ? '⏰' : '🔔'} $day ${fmtMin(best.at)}'
      '${l.length > 1 ? '  (${l.length} lời nhắc)' : ''}';
}

Future<void> showPlanSheet(BuildContext context, Forecast? fc) async {
  AppSettings.i.refreshPlan();
  fc ??= await cachedForecast();
  if (!context.mounted) return;
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: kBg,
    builder: (_) => _PlanSheet(fc),
  );
}

class _PlanSheet extends StatefulWidget {
  final Forecast? fc;
  const _PlanSheet(this.fc);
  @override
  State<_PlanSheet> createState() => _PlanSheetState();
}

class _PlanSheetState extends State<_PlanSheet> {
  final s = AppSettings.i;
  late String? planDate = s.planDate;
  late int from = s.rideFrom, to = s.rideTo;
  late List<Reminder> rems = [...s.reminders];
  String? _err, _log, _testMsg;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    lastReminderLog().then((v) {
      if (mounted) setState(() => _log = v);
    });
  }

  DateTime get _today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  RideSchedule get _ride => RideSchedule.of(planDate, from, to, DateTime.now());

  /// Còn kịp đạp ngày [d] (chưa quá giờ đạp xong)
  bool _open(DateTime d) =>
      DateTime.now().isBefore(d.add(Duration(minutes: to)));

  /// Các ngày trong dự báo (tới 16 ngày); không có dự báo thì 16 ngày tới
  List<DateTime> get _allDays {
    final fc = widget.fc;
    final ds = fc == null
        ? <DateTime>[]
        : [
            for (final d in fc.days)
              if (!d.date.isBefore(_today)) d.date,
          ];
    return ds.isNotEmpty
        ? ds
        : [for (var i = 0; i < 16; i++) _today.add(Duration(days: i))];
  }

  Level? _level(DateTime d) {
    final fc = widget.fc;
    if (fc == null) return null;
    final x = fc.days.where((e) => dayKey(e.date) == dayKey(d));
    final w = x.isEmpty ? null : prefWindow(x.first, RidePref(from, to));
    return w == null ? null : levelOf(w.score);
  }

  String _dayName(DateTime d) {
    final diff = d.difference(_today).inDays;
    return diff == 0
        ? 'Hôm nay'
        : diff == 1
        ? 'Ngày mai'
        : dayShort(d);
  }

  Future<int?> _time(int m, String help) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
      helpText: help,
      cancelText: 'Huỷ',
      confirmText: 'Chọn',
      hourLabelText: 'Giờ',
      minuteLabelText: 'Phút',
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    return t == null ? null : t.hour * 60 + t.minute;
  }

  /// Chọn ngày cho lời nhắc: Mỗi ngày / một ngày trong 16 ngày tới
  Future<void> _pickRemindDay(int i) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: kBg,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Nhắc vào ngày nào?',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _chip(
                      'Mỗi ngày',
                      rems[i].date == null,
                      () => Navigator.pop(ctx, ''),
                    ),
                    for (final d in _allDays)
                      _chip(
                        _dayName(d),
                        rems[i].date == dayKey(d),
                        () => Navigator.pop(ctx, dayKey(d)),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (picked == null) return;
    setState(() {
      _err = null;
      rems[i] = picked.isEmpty
          ? rems[i].copyWith(clearDate: true)
          : rems[i].copyWith(date: picked);
    });
  }

  /// Thử nhắc ngay cho buổi đạp tới
  Future<void> _test() async {
    setState(() {
      _testing = true;
      _testMsg = null;
    });
    final rideDay =
        _ride.rideAfter(DateTime.now()) ?? _today.add(const Duration(days: 1));
    final r = await testReminder(rideDay, RidePref(from, to));
    final log = await lastReminderLog();
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testMsg = r.startsWith('đã báo')
          ? 'Đã gửi thông báo thử. Không nghe chuông / giọng đọc thì xem: '
                'Cài đặt điện thoại › Ứng dụng › Hành Trình › Thông báo (bật), '
                'và tắt chế độ im lặng.'
          : 'Chưa báo được: $r.';
      _log = log;
    });
  }

  /// Lỗi khi lưu (null = hợp lệ)
  String? _check() {
    if (to <= from)
      return 'Giờ ${RidePref.sport.verb} xong phải sau giờ bắt đầu ${fmtMin(from)}.';
    final pd = parseDay(planDate);
    final now = DateTime.now();
    if (pd != null && now.isAfter(pd.add(Duration(minutes: to)))) {
      return 'Giờ ${RidePref.sport.verb} hôm nay đã qua – chọn ngày khác.';
    }
    for (final r in rems) {
      if (r.nextTime(now) == null) {
        return 'Lời nhắc ${reminderDay(r, now)} ${fmtMin(r.at)} đã qua giờ – đổi ngày hoặc giờ.';
      }
    }
    return null;
  }

  Future<void> _save() async {
    final e = _check();
    if (e != null) {
      setState(() => _err = e);
      return;
    }
    s.update((x) {
      x.planDate = planDate;
      x.rideFrom = from;
      x.rideTo = to;
      x.reminders = [...rems];
      x.fcNotify = rems.isNotEmpty;
    });
    if (mounted) Navigator.pop(context);
    if (rems.isNotEmpty) {
      await askNotificationPermission(alarm: rems.any((r) => r.alarm));
    }
    await scheduleEveningReminder();
  }

  Widget _chip(
    String text,
    bool on,
    VoidCallback onTap, {
    Color? dot,
    bool faded = false,
  }) => Opacity(
    opacity: faded ? 0.55 : 1,
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 56),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: on ? kAccent : kPanel,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: on ? kAccent : Colors.white24, width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dot != null) ...[
              Icon(Icons.circle, size: 12, color: dot),
              const SizedBox(width: 6),
            ],
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: on ? Colors.black : Colors.white,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _timeBtn(String t, VoidCallback? onTap) => SizedBox(
    height: 50,
    child: OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        side: BorderSide(
          color: onTap == null ? Colors.white24 : kAccent,
          width: 1.5,
        ),
        foregroundColor: kAccent,
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
      child: Text(
        t,
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
      ),
    ),
  );

  Widget _step(String n, String title) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 8),
    child: Text(
      '$n. $title',
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
    ),
  );

  /// Một lời nhắc: [Ngày ▾] [Giờ]  🗑 / [🔔 Nhắc] [⏰ Báo thức] / → báo buổi đạp ...
  Widget _remRow(int i) {
    final r = rems[i];
    final now = DateTime.now();
    final t = r.nextTime(now);
    final ride = t == null ? null : _ride.rideAfter(t);
    final info = t == null
        ? 'Giờ này đã qua – đổi ngày hoặc giờ'
        : ride == null
        ? 'Không có buổi ${RidePref.sport.verb} nào sau giờ này'
        : '→ báo buổi ${RidePref.sport.verb} ${dayShort(ride)}, ${fmtMin(from)}–${fmtMin(to)}';
    final bad = t == null || ride == null;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
      decoration: BoxDecoration(
        color: kPanel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: r.alarm ? kAccent : Colors.white24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: 50,
                        child: OutlinedButton.icon(
                          onPressed: () => _pickRemindDay(i),
                          iconAlignment: IconAlignment.end,
                          icon: const Icon(Icons.arrow_drop_down),
                          label: Text(
                            reminderDay(r, now),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _timeBtn(fmtMin(r.at), () async {
                        final m = await _time(
                          r.at,
                          r.alarm ? 'Giờ báo thức' : 'Giờ nhắc',
                        );
                        if (m != null) {
                          setState(() {
                            _err = null;
                            rems[i] = rems[i].copyWith(at: m);
                          });
                        }
                      }),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Xoá lời nhắc',
                iconSize: 28,
                onPressed: () => setState(() {
                  _err = null;
                  rems.removeAt(i);
                }),
                icon: const Icon(Icons.delete_outline, color: Colors.white70),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _chip('🔔 Nhắc', !r.alarm, () {
                setState(() => rems[i] = rems[i].copyWith(alarm: false));
              }),
              _chip('⏰ Báo thức', r.alarm, () {
                setState(() => rems[i] = rems[i].copyWith(alarm: true));
              }),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            info,
            style: TextStyle(
              fontSize: 15,
              color: bad ? kDanger : Colors.white70,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final days = [
      for (final d in _allDays)
        if (_open(d)) d,
    ];
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.92,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Lên lịch ${RidePref.sport.verb}',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
              ),
              Expanded(
                child: ListView(
                  children: [
                    _step('1', 'Ngày ${RidePref.sport.verb}'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _chip('Hằng ngày', planDate == null, () {
                          setState(() {
                            _err = null;
                            planDate = null;
                          });
                        }),
                        for (var i = 0; i < days.length; i++)
                          _chip(
                            _dayName(days[i]),
                            planDate == dayKey(days[i]),
                            () => setState(() {
                              _err = null;
                              planDate = dayKey(days[i]);
                            }),
                            dot: switch (_level(days[i])) {
                              null => null,
                              final l => levelColor(l),
                            },
                            faded: i >= 7,
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Chấm màu: xanh tốt · vàng được · đỏ nên tránh. Ngày mờ (sau 7 ngày) '
                      'chỉ là xu hướng.',
                      style: TextStyle(fontSize: 13, color: Colors.white60),
                    ),
                    _step('2', 'Giờ ${RidePref.sport.verb}'),
                    Row(
                      children: [
                        _timeBtn(fmtMin(from), () async {
                          final m = await _time(
                            from,
                            'Giờ bắt đầu ${RidePref.sport.verb}',
                          );
                          if (m == null) return;
                          setState(() {
                            _err = null;
                            final len = to - from;
                            from = m;
                            if (to <= m) {
                              to = (m + (len > 0 ? len : 120)).clamp(
                                m + 30,
                                1439,
                              );
                            }
                          });
                        }),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 10),
                          child: Icon(Icons.arrow_forward),
                        ),
                        _timeBtn(fmtMin(to), () async {
                          final m = await _time(
                            to,
                            'Giờ ${RidePref.sport.verb} xong',
                          );
                          if (m != null) {
                            setState(() {
                              _err = null;
                              to = m;
                            });
                          }
                        }),
                      ],
                    ),
                    _step('3', 'Nhắc / báo thức'),
                    Text(
                      'Mỗi lời nhắc báo thời tiết cho buổi ${RidePref.sport.verb} gần nhất sau giờ đó. '
                      '⏰ Báo thức: đúng giờ, chuông kêu đến khi bấm Tắt.',
                      style: TextStyle(fontSize: 14, color: Colors.white70),
                    ),
                    const SizedBox(height: 8),
                    for (var i = 0; i < rems.length; i++) _remRow(i),
                    if (rems.length < 8)
                      SizedBox(
                        height: 50,
                        child: OutlinedButton.icon(
                          onPressed: () => setState(() {
                            _err = null;
                            rems.add(const Reminder(at: 1200));
                          }),
                          icon: const Icon(Icons.add),
                          label: const Text(
                            'Thêm lời nhắc',
                            style: TextStyle(fontSize: 18),
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 52,
                      child: FilledButton.tonalIcon(
                        onPressed: _testing ? null : _test,
                        icon: _testing
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.notifications_active),
                        label: const Text(
                          'Thử nhắc ngay',
                          style: TextStyle(fontSize: 18),
                        ),
                      ),
                    ),
                    if (_testMsg != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          _testMsg!,
                          style: const TextStyle(fontSize: 15),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Text(
                      'Lần nhắc gần nhất: ${_log ?? 'chưa có'}',
                      style: const TextStyle(
                        fontSize: 14,
                        color: Colors.white60,
                      ),
                    ),
                  ],
                ),
              ),
              if (_err != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    _err!,
                    style: const TextStyle(
                      fontSize: 16,
                      color: kDanger,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 54,
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text(
                          'Huỷ',
                          style: TextStyle(fontSize: 18),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 54,
                      child: FilledButton(
                        onPressed: _save,
                        child: const Text(
                          'Lưu',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
