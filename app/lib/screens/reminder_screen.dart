import 'package:flutter/material.dart';

import '../guard.dart';
import '../maintenance.dart';
import '../widgets.dart';
import '../zalo.dart';

/// Cách tự nhắc bảo dưỡng: thông báo + giọng nói (luôn có), Zalo tự gửi, SMS tự gửi.
class ReminderScreen extends StatefulWidget {
  const ReminderScreen({super.key});
  @override
  State<ReminderScreen> createState() => _ReminderScreenState();
}

class _ReminderScreenState extends State<ReminderScreen> {
  final m = Maintenance.i;
  late final _phone = TextEditingController(text: m.smsNumber);
  final _code = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  void _snack(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _saveCode() async {
    final c = _code.text.replaceAll(RegExp(r'\D'), '');
    if (c.length != 8) {
      _snack('Mã ghép nối gồm 8 chữ số (hiện ra khi chạy file SQL trên Supabase).');
      return;
    }
    await m.setZaloCode(c);
    _code.clear();
    if (mounted) FocusScope.of(context).unfocus();
    await _test();
  }

  Future<void> _test() async {
    setState(() => _busy = true);
    await m.setChannels(number: _phone.text.trim());
    await m.sendTest();
    if (!mounted) return;
    setState(() => _busy = false);
    _snack('Đã gửi thử – ${m.lastSend}');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: m,
        builder: (context, _) => Scaffold(
          appBar: AppBar(title: const Text('Cách tự nhắc bảo dưỡng')),
          body: ListView(padding: const EdgeInsets.only(bottom: 16), children: [
            const ListTile(
              leading: Icon(Icons.notifications_active, color: kStart),
              title: Text('Thông báo trên điện thoại + giọng nói'),
              subtitle: Text('Luôn bật. Tự báo khi sắp đến hạn (còn 10%) và khi đến hạn; '
                  'chưa reset thì cứ quá thêm 100 km báo lại.'),
            ),
            const Divider(),
            // ---------- Zalo ----------
            ListTile(
              leading: const Icon(Icons.chat, color: Color(0xFF0068FF)),
              title: const Text('Tự nhắn Zalo', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(!Zalo.available
                  ? 'Bản cài này không có kết nối Zalo.'
                  : m.zaloOn
                      ? 'ĐANG BẬT – tự gửi qua bot Zalo của bạn (cùng bot hồ cá).'
                          '${m.zaloQueue.isEmpty ? '' : '\nCòn ${m.zaloQueue.length} tin chờ có mạng để gửi.'}'
                      : 'Chưa bật – nhập mã ghép nối 8 số bên dưới.'),
            ),
            if (Zalo.available)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _code,
                      keyboardType: TextInputType.number,
                      maxLength: 8,
                      decoration: InputDecoration(
                        labelText: m.zaloOn ? 'Mã ghép nối: đã lưu (nhập để đổi)' : 'Mã ghép nối (8 số)',
                        border: const OutlineInputBorder(),
                        counterText: '',
                      ),
                      onSubmitted: (_) => _saveCode(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(80, 56)),
                    onPressed: _busy ? null : _saveCode,
                    child: const Text('Lưu'),
                  ),
                ]),
              ),
            if (Zalo.available && !m.zaloOn)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: kPanel, borderRadius: BorderRadius.circular(12)),
                  child: const Text(
                    'Lấy mã (một lần): mở Supabase > SQL Editor, dán file "1-hanh-trinh-zalo.sql", '
                    'bấm Run. Mã 8 số hiện ở ô kết quả – nhập vào đây rồi bấm Lưu. '
                    'App sẽ gửi thử ngay một tin Zalo.',
                    style: TextStyle(fontSize: 13, height: 1.4),
                  ),
                ),
              ),
            const Divider(height: 32),
            // ---------- SMS ----------
            SwitchListTile(
              secondary: const Icon(Icons.sms_outlined),
              title: const Text('Tự nhắn SMS (tuỳ chọn)'),
              subtitle: const Text('Gửi tin nhắn tới số dưới đây (tính phí SMS bình thường)'),
              value: m.smsOn,
              onChanged: (v) async {
                if (v) {
                  final ok = await Guard.askPerms(['android.permission.SEND_SMS']);
                  if (!ok) {
                    _snack('Cần cho phép gửi SMS.');
                    return;
                  }
                }
                await m.setChannels(sms: v);
              },
            ),
            if (m.smsOn)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                      labelText: 'Số điện thoại nhận nhắc (số của bạn)', border: OutlineInputBorder()),
                  onChanged: (v) => m.setChannels(number: v.trim()),
                ),
              ),
          ]),
          // Nút chính luôn ở đáy, không phải kéo xuống
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (m.lastSend.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('Lần gửi gần nhất: ${m.lastSend}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white60, fontSize: 12)),
                  ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: _busy ? null : _test,
                  icon: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.send),
                  label: const Text('Gửi thử ngay'),
                ),
              ]),
            ),
          ),
        ),
      );
}
