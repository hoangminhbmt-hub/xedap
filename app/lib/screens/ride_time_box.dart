import 'package:flutter/material.dart';

import '../forecast.dart';
import '../forecast_reminder.dart';
import '../settings.dart';
import '../widgets.dart';

/// Ô đặt giờ đạp xe và giờ nhắc (màn Dự báo và Cài đặt dùng chung).
///   ⏰ Tôi đạp:  [4:30] → [7:00]
///   🔔 Nhắc lúc: [20:00]   (công tắc)
class RideTimeBox extends StatelessWidget {
  /// [compact]: một dòng gọn (màn Dự báo):  Đạp [4:30]→[7:00]  Nhắc [20:00]
  final bool compact;
  const RideTimeBox({super.key, this.compact = false});

  static Future<int?> _pick(BuildContext context, int min, String help) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: min ~/ 60, minute: min % 60),
      helpText: help,
      cancelText: 'Huỷ',
      confirmText: 'Chọn',
      hourLabelText: 'Giờ',
      minuteLabelText: 'Phút',
      initialEntryMode: TimePickerEntryMode.dial,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    return t == null ? null : t.hour * 60 + t.minute;
  }

  static void _say(BuildContext context, String s) =>
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(s, style: const TextStyle(fontSize: 16))),
        );

  Future<void> _from(BuildContext context) async {
    final s = AppSettings.i;
    final m = await _pick(context, s.rideFrom, 'Giờ bắt đầu đạp');
    if (m == null) return;
    s.update((x) {
      final len = x.rideTo - x.rideFrom;
      x.rideFrom = m;
      // giờ kết thúc phải sau giờ bắt đầu: giữ nguyên độ dài cũ nếu cần
      if (x.rideTo <= m)
        x.rideTo = (m + (len > 0 ? len : 120)).clamp(m + 30, 23 * 60 + 59);
    });
    await scheduleEveningReminder();
  }

  Future<void> _to(BuildContext context) async {
    final s = AppSettings.i;
    final m = await _pick(context, s.rideTo, 'Giờ đạp xong');
    if (m == null) return;
    if (m <= s.rideFrom) {
      if (context.mounted)
        _say(context, 'Giờ đạp xong phải sau ${fmtMin(s.rideFrom)}.');
      return;
    }
    s.update((x) => x.rideTo = m);
    await scheduleEveningReminder();
  }

  Future<void> _at(BuildContext context) async {
    final s = AppSettings.i;
    final m = await _pick(context, s.fcAt, 'Giờ nhắc dự báo');
    if (m == null) return;
    s.update((x) {
      x.fcAt = m;
      x.fcNotify = true;
    });
    await askNotificationPermission();
    await scheduleEveningReminder();
    if (context.mounted) {
      _say(
        context,
        m < s.rideFrom
            ? 'Lúc ${fmtMin(m)} sẽ báo thời tiết giờ đạp của HÔM ĐÓ.'
            : 'Lúc ${fmtMin(m)} sẽ báo thời tiết giờ đạp của NGÀY MAI.',
      );
    }
  }

  Future<void> _toggle(bool v) async {
    AppSettings.i.update((x) => x.fcNotify = v);
    if (v) await askNotificationPermission();
    await scheduleEveningReminder();
  }

  Widget _time(String t, VoidCallback onTap, {bool dim = false}) => SizedBox(
    height: 46,
    child: OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        side: BorderSide(color: dim ? Colors.white24 : kAccent, width: 1.5),
        foregroundColor: dim ? Colors.white54 : kAccent,
      ),
      child: Text(
        t,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppSettings.i,
    builder: (context, _) {
      final s = AppSettings.i;
      const label = TextStyle(fontSize: 16, color: Colors.white70);
      final k = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
      const arrow = Padding(
        padding: EdgeInsets.symmetric(horizontal: 6),
        child: Icon(Icons.arrow_forward, size: 20),
      );
      Widget line(List<Widget> c) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(mainAxisSize: MainAxisSize.min, children: c),
      );
      Widget lab(String t) => SizedBox(
        width: 104 * k,
        child: Text(t, style: label, softWrap: false),
      );
      if (compact) {
        return line([
          const Text('Đạp ', style: label),
          _time(fmtMin(s.rideFrom), () => _from(context)),
          arrow,
          _time(fmtMin(s.rideTo), () => _to(context)),
          const SizedBox(width: 14),
          const Text('Nhắc ', style: label),
          // tắt nhắc thì ghi "Tắt" (bật / tắt trong Cài đặt hoặc chọn lại giờ nhắc)
          _time(
            s.fcNotify ? fmtMin(s.fcAt) : 'Tắt',
            () => _at(context),
            dim: !s.fcNotify,
          ),
        ]);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          line([
            lab('⏰ Tôi đạp'),
            _time(fmtMin(s.rideFrom), () => _from(context)),
            arrow,
            _time(fmtMin(s.rideTo), () => _to(context)),
          ]),
          const SizedBox(height: 6),
          line([
            lab('🔔 Nhắc lúc'),
            _time(fmtMin(s.fcAt), () => _at(context), dim: !s.fcNotify),
            const SizedBox(width: 10),
            Switch(value: s.fcNotify, onChanged: _toggle),
            Text(s.fcNotify ? 'Bật' : 'Tắt', style: label),
          ]),
        ],
      );
    },
  );
}
