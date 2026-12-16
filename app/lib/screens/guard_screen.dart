import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../format.dart';
import '../guard.dart';
import '../widgets.dart';
import 'alarm_history_screen.dart';
import 'find_bike_screen.dart';

const _ok = Color(0xFF2ECC71);
const _warn = Color(0xFFF39C12);
const _usbWeakMv = 4300;

/// Tab Canh xe: kết nối mạch XeDap trên xe qua Bluetooth, bật/tắt canh, cài đặt.
class GuardScreen extends StatefulWidget {
  const GuardScreen({super.key});
  @override
  State<GuardScreen> createState() => _GuardScreenState();
}

class _GuardScreenState extends State<GuardScreen> {
  final g = Guard.i;

  @override
  void initState() {
    super.initState();
    g.refresh();
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<bool?> _confirm(String title, String msg, String ok) => showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(msg),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Huỷ')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: Text(ok)),
          ],
        ),
      );

  Future<bool> _ensurePerms() async {
    if (await g.askPermissions()) return true;
    if (mounted) {
      _snack('App cần quyền "Thiết bị ở gần" (Bluetooth) để kết nối với xe. '
          'Vào Cài đặt > Ứng dụng > Hành Trình > Quyền để cho phép.');
    }
    return false;
  }

  Future<void> _scan() async {
    if (!await _ensurePerms()) return;
    await g.refresh();
    if (!g.btOn) {
      await g.enableBt();
      return;
    }
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        title: Text('Đang tìm xe…'),
        content: Row(children: [
          CircularProgressIndicator(),
          SizedBox(width: 16),
          Expanded(child: Text('Bật công tắc trên xe và để điện thoại gần xe.')),
        ]),
      ),
    );
    List<Map<String, dynamic>> found = [];
    String? err;
    try {
      found = await g.scan();
    } on PlatformException catch (e) {
      err = e.message;
    }
    if (!mounted) return;
    Navigator.pop(context);
    if (err != null) {
      _snack(err);
      return;
    }
    if (found.isEmpty) {
      showDialog(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Không thấy xe'),
          content: const Text('• Bật công tắc trên xe\n'
              '• Để điện thoại cách xe dưới 5 m\n'
              '• Nếu trang web xedap.html hoặc app XeDap Guard cũ đang kết nối với xe, đóng/gỡ nó đi\n'
              'rồi bấm Chọn xe lại.'),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );
      return;
    }
    final pick = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Chọn xe'),
        children: [
          for (final d in found)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, d),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text('${d['name']}\n${d['addr']} · ${d['rssi']} dBm'),
              ),
            ),
        ],
      ),
    );
    if (pick == null) return;
    await g.pick(pick['addr'], pick['name']);
    _snack('Đã chọn ${pick['name']}. Nếu điện thoại hỏi mã PIN, nhập mã PIN của xe.');
    if (!g.battOk) Future.delayed(const Duration(milliseconds: 800), _bgGuide);
  }

  Future<void> _bgGuide() async {
    final steps = await g.oemSteps();
    await g.refresh();
    if (!mounted) return;
    final msg = '${g.battOk ? '✓ Đã bỏ tối ưu pin.\n\n' : '1) Bấm "Bỏ tối ưu pin" rồi chọn Cho phép.\n\n'}'
        '2) Máy ${g.maker} cần thêm:\n$steps\n\n'
        '${g.fullScreenOk ? '' : '3) Cho phép "Thông báo toàn màn hình" để màn hình báo động bật lên khi máy khoá.\n\n'}'
        'Khi đang canh xe: không vuốt tắt app trong Đa nhiệm. Bấm "Thử còi" để chắc âm lượng đủ to.';
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Chạy nền khi tắt màn hình'),
        content: SingleChildScrollView(child: Text(msg)),
        actions: [
          TextButton(
              onPressed: () {
                Navigator.pop(c);
                g.oemSettings();
              },
              child: const Text('Cài đặt app')),
          if (!g.battOk)
            TextButton(
                onPressed: () {
                  Navigator.pop(c);
                  g.ignoreBattery();
                },
                child: const Text('Bỏ tối ưu pin'))
          else if (!g.fullScreenOk)
            TextButton(
                onPressed: () {
                  Navigator.pop(c);
                  g.fullScreenSetting();
                },
                child: const Text('Thông báo toàn màn hình')),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Đóng')),
        ],
      ),
    );
  }

  Future<void> _toggleRun() async {
    if (g.running) {
      final ok = await _confirm(
          'Dừng chạy nền?',
          'App sẽ ngắt kết nối và KHÔNG canh xe nữa cho đến khi bạn bấm Chạy nền lại.',
          'Dừng');
      if (ok == true) await g.stop();
    } else {
      if (!await _ensurePerms()) return;
      await g.start();
    }
    await Future.delayed(const Duration(milliseconds: 300));
    g.refresh();
  }

  Future<void> _sleep() async {
    final ok = await _confirm(
        'Tắt xe từ xa?',
        'Mạch trên xe sẽ ngủ hẳn để tiết kiệm pin. Muốn dùng lại phải tắt công tắc trên xe rồi bật lại.',
        'Tắt xe');
    if (ok == true) g.sleepBike();
  }

  Future<void> _setGuard(bool on) async {
    final ok = await g.setGuard(on);
    if (!ok && on) _snack('Chưa kết nối với xe – bật công tắc xe và chờ kết nối');
  }

  (String, Color) _state() {
    if (!g.running) {
      return (g.hasBike ? '⏸ Chưa chạy nền – bấm "Chạy nền canh xe"' : 'Chưa chọn xe', Colors.white60);
    }
    if (g.siren && g.alarmMsg.isNotEmpty) return ('🚨 ${g.alarmTitle}', kDanger);
    if (g.guard && g.linked) return ('🔒 Đang canh xe', _ok);
    if (g.linked) return ('✅ Đã kết nối – chưa canh', Colors.white);
    if (g.sleeping) return ('😴 Xe đã tắt – tắt công tắc rồi bật lại để dùng', Colors.white60);
    if (g.connected) return ('🔑 Đang ghép đôi… (nhập PIN nếu được hỏi)', _warn);
    if (!g.hasBike) return ('Chưa chọn xe', Colors.white60);
    return ('📡 Đang tìm xe… (bật công tắc trên xe)', _warn);
  }

  Widget _card(List<Widget> children) => Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: kPanel, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );

  Widget _h(String t) =>
      Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: kAccent));

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: g,
      builder: (context, _) {
        final (state, color) = _state();
        return Scaffold(
          appBar: AppBar(title: const Text('Canh xe')),
          body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
            if (g.siren)
              Container(
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: kDanger, borderRadius: BorderRadius.circular(16)),
                child: Column(children: [
                  Text(g.alarmTitle.isEmpty ? '🚨 BÁO ĐỘNG' : g.alarmTitle,
                      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
                  if (g.alarmMsg.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(g.alarmMsg, textAlign: TextAlign.center),
                    ),
                  const SizedBox(height: 12),
                  FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: kDanger,
                        minimumSize: const Size.fromHeight(56)),
                    onPressed: g.mute,
                    child: const Text('🔇 TẮT ÂM THANH',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                  ),
                ]),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(state,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: color)),
            ),
            _card([
              Text(g.hasBike ? 'Xe: ${g.name} (${g.addr})' : 'Chưa chọn xe – bấm Chọn xe',
                  style: const TextStyle(color: Colors.white70)),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _scan,
                icon: const Icon(Icons.bluetooth_searching),
                label: const Text('Chọn xe'),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('🔒 Canh xe',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                value: g.guard,
                onChanged: (g.running && (g.linked || g.guard)) ? _setGuard : null,
              ),
            ]),
            if (g.armingAway)
              _card([
                const Text('🚶 Đang chờ bạn rời xa xe để tự bật canh',
                    style: TextStyle(fontWeight: FontWeight.w800, color: kAccent)),
                const SizedBox(height: 4),
                const Text('Ra khỏi vùng an toàn liên tục 5 giây là tự bật, kể cả khi tắt màn hình.',
                    style: TextStyle(color: Colors.white70)),
                TextButton(onPressed: () => g.armAway(false), child: const Text('Huỷ tự bật')),
              ]),
            Opacity(
              opacity: g.linked ? 1 : 0.4,
              child: _card(_metrics()),
            ),
            _card([
              _h('Chỗ đỗ xe'),
              const SizedBox(height: 6),
              Text(
                  g.parkTime == null
                      ? 'Chưa có – vị trí được lưu khi bạn bật canh xe.'
                      : 'Đỗ lúc ${two(g.parkTime!.hour)}:${two(g.parkTime!.minute)}, '
                          '${two(g.parkTime!.day)}/${two(g.parkTime!.month)}',
                  style: const TextStyle(color: Colors.white70)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    onPressed: () => Navigator.of(context)
                        .push(MaterialPageRoute(builder: (_) => const FindBikeScreen())),
                    icon: const Icon(Icons.travel_explore),
                    label: const Text('Tìm xe'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    onPressed: () => Navigator.of(context)
                        .push(MaterialPageRoute(builder: (_) => const AlarmHistoryScreen())),
                    icon: const Icon(Icons.history),
                    label: const Text('Lịch sử báo động'),
                  ),
                ),
              ]),
            ]),
            _card([
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: g.linked ? _sleep : null,
                icon: const Icon(Icons.power_settings_new),
                label: const Text('Tắt xe từ xa'),
              ),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: g.testSiren,
                icon: Icon(g.siren ? Icons.volume_off : Icons.campaign),
                label: Text(g.siren ? 'Tắt còi' : 'Thử còi (3 giây)'),
              ),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: (g.running || g.hasBike) ? _toggleRun : null,
                icon: Icon(g.running ? Icons.stop_circle_outlined : Icons.play_circle_outline),
                label: Text(g.running ? 'Dừng chạy nền' : 'Chạy nền canh xe'),
              ),
            ]),
            _card([
              _h('Chạy nền khi tắt màn hình'),
              const SizedBox(height: 6),
              Text(
                g.battOk
                    ? '✓ Đã bỏ tối ưu pin. Nhớ: không vuốt tắt app trong Đa nhiệm khi đang canh.'
                    : '⚠ Chưa bỏ tối ưu pin – máy có thể tắt app khi tắt màn hình. Bấm Hướng dẫn bên dưới.',
                style: TextStyle(color: g.battOk ? Colors.white70 : _warn),
              ),
              if (!g.fullScreenOk)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('⚠ Chưa cho phép hiện màn hình báo động khi máy khoá – bấm Hướng dẫn',
                      style: TextStyle(color: _warn)),
                ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _bgGuide,
                icon: const Icon(Icons.menu_book),
                label: Text('Hướng dẫn cho máy ${g.maker}'),
              ),
            ]),
            _card(_settings()),
            _card([
              _h('Nhật ký'),
              const SizedBox(height: 6),
              Text(g.log.isEmpty ? '—' : g.log.take(30).join('\n'),
                  style: const TextStyle(
                      fontFamily: 'monospace', fontSize: 12, color: Colors.white60)),
            ]),
          ]),
        );
      },
    );
  }

  List<Widget> _metrics() {
    const big = TextStyle(fontSize: 18, fontWeight: FontWeight.w800);
    const note = TextStyle(fontSize: 13, color: Colors.white60);
    final pct = g.pct, mv = g.mv, r = g.rssi;
    String batt = 'Nguồn: —', battNote = '';
    Color battColor = Colors.white;
    if (g.linked && pct != null && mv != null) {
      final v = '${(mv / 1000).toStringAsFixed(2)}V';
      if (pct < 0) {
        batt = 'Nguồn: không đo';
      } else if (g.usb) {
        final weak = mv < _usbWeakMv;
        batt = weak ? 'Nguồn: Điện yếu' : 'Nguồn: Có điện ✓';
        battColor = weak ? _warn : Colors.white;
        battNote = '$v · dưới 5V là bình thường · % xem trên đèn cục pin';
      } else {
        batt = 'Pin: $pct% · $v';
        battColor = pct <= 20 ? kDanger : Colors.white;
      }
    }
    return [
      Text(batt, style: big.copyWith(color: battColor)),
      if (battNote.isNotEmpty) Text(battNote, style: note),
      const SizedBox(height: 10),
      Text(r == null || !g.linked ? 'Khoảng cách: —' : 'Khoảng cách: ${distWord(r)} ${distText(r)}',
          style: big),
      if (r != null && g.linked)
        Text('tín hiệu trung bình $r dBm${g.near ? ' · trong vùng an toàn' : ''}', style: note),
      const SizedBox(height: 10),
      Text('Rung: ${g.linked ? (g.vib ?? '—') : '—'}  (ngưỡng ${g.vibTh})', style: big),
    ];
  }

  List<Widget> _settings() {
    const note = TextStyle(color: Colors.white70);
    return [
      _h('Cài đặt canh xe'),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Đọc cảnh báo bằng giọng nói'),
        subtitle: const Text('"Xe đang bị rung!", "Mất kết nối với xe!"... qua tai nghe, kể cả khi khoá máy'),
        value: g.guardVoice,
        onChanged: (v) => g.setPrefs({'guardVoice': v}),
      ),
      const SizedBox(height: 8),
      const Text('Loại nguồn trên xe', style: note),
      RadioGroup<bool>(
        groupValue: g.usb,
        onChanged: (v) => g.setPrefs({'usb': v}),
        child: const Column(children: [
          RadioListTile<bool>(
              contentPadding: EdgeInsets.zero,
              value: true,
              title: Text('Pin 5V qua cổng USB (cục sạc dự phòng)')),
          RadioListTile<bool>(
              contentPadding: EdgeInsets.zero, value: false, title: Text('4 pin NiMH (đo được %)')),
        ]),
      ),
      const SizedBox(height: 8),
      Text('Báo "xe đang ra xa" khi tín hiệu yếu hơn: ${g.early} dBm (${distText(g.early)})',
          style: note),
      Slider(
        min: -100,
        max: -60,
        divisions: 40,
        value: g.early.clamp(-100, -60).toDouble(),
        onChanged: (v) => g.setPrefs({'early': v.round()}),
      ),
      Text('Ngưỡng rung để báo: ${g.vibTh} (càng nhỏ càng nhạy)', style: note),
      Slider(
        min: 1,
        max: 30,
        divisions: 29,
        value: g.vibTh.clamp(1, 30).toDouble(),
        onChanged: (v) => g.setPrefs({'vibTh': v.round()}),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Vùng an toàn: ở gần xe thì rung không báo'),
        value: g.zoneOn,
        onChanged: (v) => g.setPrefs({'zoneOn': v}),
      ),
      Text(
          g.zoneOn
              ? 'Ranh giới: ${g.zone} dBm (${distText(g.zone)}) – gần hơn chỗ này thì rung bỏ qua'
              : 'Đang tắt: mọi lần rung đều tính',
          style: note),
      Slider(
        min: -95,
        max: -50,
        divisions: 45,
        value: g.zone.clamp(-95, -50).toDouble(),
        onChanged: g.zoneOn ? (v) => g.setPrefs({'zone': v.round()}) : null,
      ),
      OutlinedButton.icon(
        onPressed: () async {
          final v = await g.zoneFromHere();
          if (v == null) {
            _snack('Cần kết nối với xe vài giây trước');
          } else {
            g.refresh();
          }
        },
        icon: const Icon(Icons.my_location),
        label: const Text('Lấy vị trí hiện tại làm ranh giới'),
      ),
    ];
  }
}
