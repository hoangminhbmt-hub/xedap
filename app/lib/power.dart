import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'error_log.dart';
import 'guard.dart';
import 'link.dart';
import 'storage.dart';
import 'tracker.dart';
import 'voice.dart';
import 'widgets.dart';

/// Các phần đang chạy nền (tốn pin). Rỗng = không chạy gì.
List<String> backgroundParts() => [
  if (Tracker.i.state != TrackState.idle) 'Ghi chuyến đi (GPS)',
  if (Guard.i.running)
    Guard.i.guard ? 'Canh xe (đang canh)' : 'Kết nối xe (Bluetooth)',
];

/// Tắt hẳn: lưu chuyến đang ghi, ngắt canh xe, đọc xác nhận rồi đóng app.
Future<void> shutdownApp({bool sleepBike = false}) async {
  final t = Tracker.i;
  if (t.state != TrackState.idle) {
    final ride = t.stop(speak: false);
    if (ride != null && ride.points.length >= 2) await RideStore.save(ride);
  }
  final sent = Link.flush(); // gửi chuyến vừa đi trong lúc đọc xác nhận
  final g = Guard.i;
  try {
    if (sleepBike && g.linked) await g.sleepBike();
    if (g.running) await g.stop();
  } catch (e, st) {
    ErrorLog.add('tắt canh xe lỗi', e, st);
  }
  await Voice.say(
    'Đã tắt hẳn Hành Trình. Ứng dụng không còn chạy nền. '
    'Lời nhắc dự báo đạp xe vẫn báo đúng giờ.',
    force: true,
  );
  await Future.delayed(const Duration(milliseconds: 3800)); // chờ đọc xong
  // mạng chậm thì chờ thêm chút; chưa kịp thì lần mở sau gửi tiếp
  await sent.timeout(const Duration(seconds: 6), onTimeout: () {});
  ErrorLog.add('đang đóng app');
  try {
    await Guard.exitApp();
  } catch (e, st) {
    ErrorLog.add('không đóng được app', e, st);
    SystemNavigator.pop(); // cách đóng dự phòng
  }
}

/// Dải trạng thái luôn hiện phía trên thanh tab: xanh = đang chạy nền, xám = đã tắt hết.
class PowerStrip extends StatelessWidget {
  final VoidCallback onPower;
  const PowerStrip({required this.onPower, super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([Guard.i, Tracker.i]),
    builder: (context, _) {
      final parts = backgroundParts();
      final on = parts.isNotEmpty;
      final color = on ? const Color(0xFF1E8E3E) : const Color(0xFF3A3F47);
      return Material(
        color: color,
        child: InkWell(
          onTap: onPower,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            child: Row(
              children: [
                Icon(
                  on ? Icons.circle : Icons.circle_outlined,
                  size: 14,
                  color: Colors.white,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    on
                        ? 'ĐANG CHẠY NỀN: ${parts.join(' + ')}'
                        : 'Không chạy nền – không tốn pin',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black26,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.power_settings_new,
                        size: 20,
                        color: Colors.white,
                      ),
                      SizedBox(width: 4),
                      Text(
                        'Tắt hẳn',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Bảng xác nhận tắt hẳn.
Future<void> showShutdownSheet(BuildContext context) async {
  final parts = backgroundParts();
  final g = Guard.i;
  var sleep = false;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: kPanel,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.power_settings_new, color: kDanger, size: 30),
                  SizedBox(width: 10),
                  Text(
                    'Tắt hẳn ứng dụng?',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                parts.isEmpty
                    ? 'Hiện không có gì chạy nền. Tắt hẳn sẽ đóng ứng dụng.'
                    : 'Đang chạy nền: ${parts.join(', ')}.\n'
                          '${Tracker.i.state != TrackState.idle ? '• Chuyến đang ghi sẽ được lưu lại.\n' : ''}'
                          '${g.guard ? '• Xe sẽ KHÔNG còn được canh.\n' : ''}'
                          'Sau khi tắt, ứng dụng không chạy gì nữa và không tốn pin. '
                          'Mở lại thì canh xe không tự bật.',
                style: const TextStyle(fontSize: 16, height: 1.4),
              ),
              if (g.linked)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: sleep,
                  onChanged: (v) => setS(() => sleep = v ?? false),
                  title: const Text(
                    'Cho xe ngủ luôn (tiết kiệm pin mạch trên xe)',
                  ),
                ),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: kDanger,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(60),
                ),
                onPressed: () => Navigator.pop(ctx, true),
                icon: const Icon(Icons.power_settings_new, size: 28),
                label: const Text(
                  'TẮT HẲN',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text(
                  'Không, để chạy tiếp',
                  style: TextStyle(fontSize: 16),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(
        children: [
          CircularProgressIndicator(),
          SizedBox(width: 16),
          Expanded(child: Text('Đang tắt hẳn…')),
        ],
      ),
    ),
  );
  await shutdownApp(sleepBike: sleep);
}
