import 'dart:async';

import 'package:flutter/material.dart';

import '../format.dart';
import '../guard.dart';
import '../settings.dart';
import '../sharing.dart';
import '../tracker.dart';
import '../voice.dart';
import '../widgets.dart';

/// Đếm ngược sau khi phát hiện té ngã. Không ai bấm "Tôi ổn" thì tự nhắn tin (và gọi) người thân.
class CrashScreen extends StatefulWidget {
  final bool test;
  const CrashScreen({this.test = false, super.key});
  @override
  State<CrashScreen> createState() => _CrashScreenState();
}

class _CrashScreenState extends State<CrashScreen> {
  late int _left = widget.test ? 10 : 30;
  Timer? _timer;
  String? _result; // đã xử lý xong: câu báo kết quả

  @override
  void initState() {
    super.initState();
    Guard.crashSiren(true);
    _ask();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_result != null) return;
      setState(() => _left--);
      if (_left > 0 && _left % 10 == 0) _ask();
      if (_left <= 0) _send();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    Guard.crashSiren(false);
    Tracker.i.crashActive = false;
    super.dispose();
  }

  void _ask() => Voice.say('Phát hiện té ngã. Bạn có sao không? Bấm Tôi ổn để huỷ.', force: true);

  void _ok() {
    Guard.crashSiren(false);
    Voice.say('Đã huỷ cảnh báo.', force: true);
    Navigator.pop(context);
  }

  Future<void> _send() async {
    _timer?.cancel();
    await Guard.crashSiren(false);
    if (widget.test) {
      setState(() => _result = 'Chế độ thử: hết giờ. Khi té ngã thật, lúc này ứng dụng sẽ tự nhắn tin'
          '${AppSettings.i.contacts.isEmpty ? ' (bạn chưa nhập số người thân)' : ' tới ${AppSettings.i.contacts.length} người thân'}'
          '${AppSettings.i.autoCall ? ' và gọi người đầu tiên' : ''}.');
      Voice.say('Chế độ thử, không gửi tin nhắn.', force: true);
      return;
    }
    final s = AppSettings.i;
    final c = Tracker.i.current;
    final now = DateTime.now();
    final text = 'KHẨN CẤP (Hành Trình): Tôi có thể đã bị ngã khi đi xe lúc '
        '${two(now.hour)}:${two(now.minute)}. '
        '${c == null ? 'Chưa xác định được vị trí.' : 'Vị trí: https://maps.google.com/?q=${c.latitude},${c.longitude}'}';
    if (s.contacts.isEmpty) {
      setState(() => _result = 'Chưa có số người thân để nhắn tin. Mở bảng chia sẻ để gửi vị trí…');
      Voice.say('Chưa có số người thân. Hãy gửi vị trí cho người thân.', force: true);
      Sharing.sos().catchError((_) {});
      return;
    }
    final n = await Guard.sendSms(s.contacts, text);
    setState(() => _result = n > 0
        ? 'Đã nhắn tin cứu hộ tới $n người thân.'
        : 'Không gửi được tin nhắn (thiếu quyền SMS hoặc mất sóng). Hãy gọi 115 hoặc người thân.');
    Voice.say(n > 0 ? 'Đã nhắn tin cứu hộ tới $n người thân.' : 'Không gửi được tin nhắn.',
        force: true);
    if (s.autoCall) await Guard.callNumber(s.contacts.first);
  }

  @override
  Widget build(BuildContext context) {
    final done = _result != null;
    return PopScope(
      canPop: done,
      child: Scaffold(
        backgroundColor: done ? kBg : const Color(0xFFB71C1C),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (widget.test)
                const Text('CHẾ ĐỘ THỬ – không gửi tin',
                    textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800)),
              const Spacer(),
              Text(done ? 'Đã xử lý' : 'PHÁT HIỆN TÉ NGÃ',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900)),
              const SizedBox(height: 16),
              if (!done) ...[
                Text('$_left',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 120, fontWeight: FontWeight.w900, height: 1)),
                const SizedBox(height: 8),
                const Text('giây nữa sẽ tự nhắn tin cứu hộ cho người thân',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 18)),
              ] else
                Text(_result!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18)),
              const Spacer(),
              if (!done) ...[
                FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFFB71C1C),
                      minimumSize: const Size.fromHeight(80)),
                  onPressed: _ok,
                  child: const Text('TÔI ỔN – HUỶ',
                      style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white),
                      minimumSize: const Size.fromHeight(56)),
                  onPressed: _send,
                  child: const Text('Gửi ngay', style: TextStyle(fontSize: 18)),
                ),
              ] else
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Đóng'),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
