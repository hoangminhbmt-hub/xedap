import 'package:flutter/material.dart';

import '../forecast.dart';
import '../forecast_reminder.dart';
import '../settings.dart';
import '../widgets.dart';
import 'forecast_screen.dart' show levelColor;

/// Lịch đạp (màn Dự báo và Cài đặt dùng chung):
///   🚲 Đạp:  CN 21/12 · 4:30 → 7:00     [Đổi]
///   🔔 Nhắc: T6 19/12 · 20:00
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
                            const TextSpan(text: '🚲 Đạp:  ', style: dim),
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
                            const TextSpan(text: '🔔 Nhắc: ', style: dim),
                            TextSpan(
                              text: remindText(s),
                              style: big.copyWith(
                                color: s.fcNotify ? kAccent : Colors.white54,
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
                tooltip: 'Đổi lịch đạp',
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

/// "Hôm trước · 20:00", "T7 20/12 · 20:00", "Tắt"
String remindText(AppSettings s) {
  if (!s.fcNotify) return 'Tắt';
  final rd = parseDay(s.remindDate);
  final when = s.planDate == null
      ? (s.fcPrevDay ? 'Hôm trước' : 'Cùng ngày')
      : rd == null
      ? '?'
      : dayShort(rd);
  return '$when · ${fmtMin(s.fcAt)}';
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
  late String? planDate = s.planDate, remindDate = s.remindDate;
  late int from = s.rideFrom, to = s.rideTo, at = s.fcAt;
  late bool notify = s.fcNotify, prevDay = s.fcPrevDay;
  String? _err, _log, _testMsg;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    lastReminderLog().then((v) {
      if (mounted) setState(() => _log = v);
    });
  }

  /// Thử nhắc ngay cho buổi đạp theo lựa chọn đang có trên bảng
  Future<void> _test() async {
    setState(() {
      _testing = true;
      _testMsg = null;
    });
    final pd = parseDay(planDate);
    final rideDay =
        pd ?? (prevDay ? _today.add(const Duration(days: 1)) : _today);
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

  DateTime get _today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  /// Các ngày chọn được: theo dự báo (tới 16 ngày), không có dự báo thì 7 ngày
  List<DateTime> get _days {
    final fc = widget.fc;
    if (fc != null) {
      final ds = [
        for (final d in fc.days)
          if (!d.date.isBefore(_today) && _open(d.date)) d.date,
      ];
      if (ds.isNotEmpty) return ds;
    }
    return [
      for (var i = 0; i < 7; i++)
        if (_open(_today.add(Duration(days: i)))) _today.add(Duration(days: i)),
    ];
  }

  /// Còn kịp đạp ngày [d] (chưa quá giờ đạp xong)
  bool _open(DateTime d) =>
      DateTime.now().isBefore(d.add(Duration(minutes: to)));

  Level? _level(DateTime d) {
    final fc = widget.fc;
    if (fc == null) return null;
    final x = fc.days.where((e) => dayKey(e.date) == dayKey(d));
    final w = x.isEmpty ? null : prefWindow(x.first, RidePref(from, to));
    return w == null ? null : levelOf(w.score);
  }

  void _pickDay(String? key) => setState(() {
    _err = null;
    planDate = key;
    if (key == null) {
      remindDate = null;
      // giờ nhắc trước giờ đạp -> nhắc cùng ngày được; không thì nhắc hôm trước
      prevDay = at >= from;
      return;
    }
    final pd = DateTime.parse(key);
    final before = pd.subtract(const Duration(days: 1));
    if (before.isBefore(_today)) {
      // đạp ngay hôm nay/mai không còn hôm trước: nhắc sáng cùng ngày, trước giờ đạp 45 phút
      remindDate = key;
      at = (from - 45).clamp(0, 1439);
    } else {
      remindDate = dayKey(before); // nhắc hôm trước: giờ nào cũng được
    }
  });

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

  /// Lỗi khi lưu (null = hợp lệ)
  String? _check() {
    if (to <= from) return 'Giờ đạp xong phải sau giờ bắt đầu ${fmtMin(from)}.';
    final pd = parseDay(planDate);
    final now = DateTime.now();
    if (pd != null && now.isAfter(pd.add(Duration(minutes: to)))) {
      return 'Giờ đạp hôm nay đã qua – chọn ngày khác.';
    }
    if (!notify) return null;
    if (pd == null) {
      // hôm trước: giờ nào cũng trước giờ đạp; cùng ngày: phải trước giờ đạp
      if (!prevDay && at >= from) {
        return 'Nhắc cùng ngày thì giờ nhắc phải trước giờ đạp ${fmtMin(from)}.';
      }
      return null;
    }
    final rd = parseDay(remindDate);
    if (rd == null) return 'Chọn ngày nhắc.';
    if (rd == pd && at >= from) {
      return 'Nhắc đúng ngày đạp thì giờ nhắc phải trước ${fmtMin(from)}.';
    }
    if (!rd.add(Duration(minutes: at)).isAfter(now)) {
      return 'Giờ nhắc này đã qua – chọn giờ muộn hơn hoặc ngày khác.';
    }
    return null;
  }

  /// Câu giải thích: "Lúc 20:00 T7 20/12 sẽ báo thời tiết buổi đạp CN 21/12, 4:30–7:00."
  String _explain() {
    final ride = '${fmtMin(from)}–${fmtMin(to)}';
    if (!notify) return 'Không nhắc. Mở màn Dự báo để xem khi cần.';
    final pd = parseDay(planDate);
    if (pd == null) {
      return prevDay
          ? 'Lúc ${fmtMin(at)} hôm trước sẽ báo thời tiết buổi đạp $ride (ngày hôm sau).'
          : 'Lúc ${fmtMin(at)} sẽ báo thời tiết buổi đạp $ride cùng ngày.';
    }
    final rd = parseDay(remindDate);
    if (rd == null) return '';
    return 'Lúc ${fmtMin(at)} ngày ${dayShort(rd)} sẽ báo thời tiết buổi đạp '
        '${dayShort(pd)}, $ride. Đạp xong app tự về nhắc hằng ngày.';
  }

  Future<void> _save() async {
    final e = _check();
    if (e != null) {
      setState(() => _err = e);
      return;
    }
    s.update((x) {
      x.planDate = planDate;
      x.remindDate = planDate == null ? null : remindDate;
      x.rideFrom = from;
      x.rideTo = to;
      x.fcAt = at;
      x.fcNotify = notify;
      x.fcPrevDay = prevDay;
    });
    if (mounted) Navigator.pop(context);
    if (notify) await askNotificationPermission();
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
        constraints: const BoxConstraints(minHeight: 48, minWidth: 64),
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
        padding: const EdgeInsets.symmetric(horizontal: 16),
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

  @override
  Widget build(BuildContext context) {
    final days = _days;
    final pd = parseDay(planDate);
    final tomorrow = _today.add(const Duration(days: 1));
    String dayName(DateTime d) => d == _today
        ? 'Hôm nay'
        : d == tomorrow
        ? 'Ngày mai'
        : dayShort(d);
    // ngày nhắc chọn được: hôm nay -> ngày đạp
    final remindDays = pd == null
        ? const <DateTime>[]
        : [
            for (
              var d = _today;
              !d.isAfter(pd);
              d = d.add(const Duration(days: 1))
            )
              d,
          ];
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.92,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Lên lịch đạp',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
              ),
              Expanded(
                child: ListView(
                  children: [
                    _step('1', 'Ngày đạp'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _chip(
                          'Hằng ngày',
                          planDate == null,
                          () => _pickDay(null),
                        ),
                        for (var i = 0; i < days.length; i++)
                          _chip(
                            dayName(days[i]),
                            planDate == dayKey(days[i]),
                            () => _pickDay(dayKey(days[i])),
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
                    _step('2', 'Giờ đạp'),
                    Row(
                      children: [
                        _timeBtn(fmtMin(from), () async {
                          final m = await _time(from, 'Giờ bắt đầu đạp');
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
                          final m = await _time(to, 'Giờ đạp xong');
                          if (m != null) {
                            setState(() {
                              _err = null;
                              to = m;
                            });
                          }
                        }),
                      ],
                    ),
                    _step('3', 'Nhắc'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (pd == null) ...[
                          _chip('Hôm trước', notify && prevDay, () {
                            setState(() {
                              _err = null;
                              notify = true;
                              prevDay = true;
                            });
                          }),
                          _chip('Cùng ngày', notify && !prevDay, () {
                            setState(() {
                              _err = null;
                              notify = true;
                              prevDay = false;
                              if (at >= from) at = (from - 45).clamp(0, 1439);
                            });
                          }),
                        ] else
                          for (final d in remindDays)
                            _chip(
                              d == pd ? '${dayName(d)} (ngày đạp)' : dayName(d),
                              notify && remindDate == dayKey(d),
                              () => setState(() {
                                _err = null;
                                notify = true;
                                remindDate = dayKey(d);
                                // nhắc đúng ngày đạp: phải trước giờ đạp
                                if (d == pd && at >= from) {
                                  at = (from - 45).clamp(0, 1439);
                                }
                              }),
                            ),
                        _chip('Tắt', !notify, () {
                          setState(() {
                            _err = null;
                            notify = false;
                          });
                        }),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Text('Lúc  ', style: TextStyle(fontSize: 17)),
                        _timeBtn(
                          fmtMin(at),
                          notify
                              ? () async {
                                  final m = await _time(at, 'Giờ nhắc');
                                  if (m != null) {
                                    setState(() {
                                      _err = null;
                                      at = m;
                                    });
                                  }
                                }
                              : null,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: kPanel,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _explain(),
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                    const SizedBox(height: 10),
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
