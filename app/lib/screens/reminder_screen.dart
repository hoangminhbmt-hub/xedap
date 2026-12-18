import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../guard.dart';
import '../maintenance.dart';
import '../widgets.dart';

/// Cách tự nhắc bảo dưỡng: thông báo + giọng nói (luôn có), SMS và email tự gửi.
class ReminderScreen extends StatefulWidget {
  const ReminderScreen({super.key});
  @override
  State<ReminderScreen> createState() => _ReminderScreenState();
}

class _ReminderScreenState extends State<ReminderScreen> {
  final m = Maintenance.i;
  late final _phone = TextEditingController(text: m.smsNumber);
  late final _gmail = TextEditingController(text: m.emailUser);
  late final _to = TextEditingController(text: m.emailTo);
  final _pw = TextEditingController();
  bool _hasPw = false, _busy = false;

  @override
  void initState() {
    super.initState();
    m.hasEmailPassword().then((v) {
      if (mounted) setState(() => _hasPw = v);
    });
  }

  @override
  void dispose() {
    _phone.dispose();
    _gmail.dispose();
    _to.dispose();
    _pw.dispose();
    super.dispose();
  }

  void _snack(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _saveText() => m.setChannels(
      number: _phone.text.trim(), user: _gmail.text.trim(), to: _to.text.trim());

  Future<void> _test() async {
    setState(() => _busy = true);
    await _saveText();
    if (_pw.text.trim().isNotEmpty) {
      await m.setEmailPassword(_pw.text);
      _pw.clear();
      _hasPw = true;
    }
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
          body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
            const ListTile(
              leading: Icon(Icons.notifications_active, color: kStart),
              title: Text('Thông báo trên điện thoại + giọng nói'),
              subtitle: Text('Luôn bật. Tự báo khi sắp đến hạn (còn 10%) và khi đến hạn; '
                  'chưa reset thì cứ quá thêm 100 km báo lại.'),
            ),
            const Divider(),
            SwitchListTile(
              secondary: const Icon(Icons.sms_outlined),
              title: const Text('Tự nhắn SMS'),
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
                  onChanged: (_) => _saveText(),
                ),
              ),
            const Divider(),
            SwitchListTile(
              secondary: const Icon(Icons.email_outlined),
              title: const Text('Tự gửi email (Gmail)'),
              subtitle: const Text('Cần Gmail + "mật khẩu ứng dụng" (16 chữ), nhập một lần'),
              value: m.emailOn,
              onChanged: (v) => m.setChannels(email: v),
            ),
            if (m.emailOn) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  controller: _gmail,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                      labelText: 'Gmail của bạn (dùng để gửi)', border: OutlineInputBorder()),
                  onChanged: (_) => _saveText(),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  controller: _pw,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: _hasPw ? 'Mật khẩu ứng dụng: đã lưu (nhập để đổi)' : 'Mật khẩu ứng dụng (16 chữ)',
                    border: const OutlineInputBorder(),
                  ),
                  onSubmitted: (v) async {
                    if (v.trim().isEmpty) return;
                    await m.setEmailPassword(v);
                    _pw.clear();
                    setState(() => _hasPw = true);
                    _snack('Đã lưu mật khẩu ứng dụng (cất trong vùng bảo mật của máy).');
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  controller: _to,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                      labelText: 'Gửi tới (để trống = gửi cho chính Gmail trên)',
                      border: OutlineInputBorder()),
                  onChanged: (_) => _saveText(),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: kPanel, borderRadius: BorderRadius.circular(12)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Cách lấy mật khẩu ứng dụng Gmail (một lần):',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    const Text(
                      '1. Tài khoản Google phải bật Xác minh 2 bước.\n'
                      '2. Bấm nút dưới → đăng nhập Google → đặt tên "Hanh Trinh" → Tạo.\n'
                      '3. Chép dãy 16 chữ hiện ra, dán vào ô Mật khẩu ứng dụng ở trên, bấm ✓ trên bàn phím.\n'
                      'Đây KHÔNG phải mật khẩu Gmail chính; xoá được bất cứ lúc nào trong tài khoản Google.',
                      style: TextStyle(fontSize: 13, height: 1.4),
                    ),
                    TextButton.icon(
                      onPressed: () => launchUrl(Uri.parse('https://myaccount.google.com/apppasswords'),
                          mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('Mở trang tạo mật khẩu ứng dụng'),
                    ),
                  ]),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: _busy ? null : _test,
                icon: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send),
                label: const Text('Gửi thử ngay'),
              ),
            ),
            if (m.lastSend.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Text('Lần gửi gần nhất: ${m.lastSend}',
                    style: const TextStyle(color: Colors.white60, fontSize: 13)),
              ),
          ]),
        ),
      );
}
