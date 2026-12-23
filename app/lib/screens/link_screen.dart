import 'package:flutter/material.dart';

import '../cloud.dart';
import '../format.dart';
import '../link.dart';
import '../widgets.dart';

/// Chữ ngắn ở dòng "Chuyến đi chung các máy" trong Cài đặt
String linkState() => Link.needLogin
    ? 'Cần đăng nhập lại'
    : !Link.on
    ? 'Chưa bật'
    : Link.fail == null
    ? 'Đang bật'
    : Link.fail == CloudFail.setup
    ? 'Máy chủ chưa sẵn sàng'
    : 'Chờ có mạng';

class LinkScreen extends StatefulWidget {
  const LinkScreen({super.key});
  @override
  State<LinkScreen> createState() => _LinkScreenState();
}

class _LinkScreenState extends State<LinkScreen> {
  final _mail = TextEditingController(), _pw = TextEditingController();
  bool _show = false, _busy = false;
  String _error = '';

  @override
  void dispose() {
    _mail.dispose();
    _pw.dispose();
    super.dispose();
  }

  Future<void> _in() async {
    if (_busy) return;
    if (_mail.text.trim().isEmpty || _pw.text.isEmpty) {
      return setState(() => _error = 'Bạn điền đủ email và mật khẩu nhé.');
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await Link.signIn(_mail.text, _pw.text);
      _pw.clear();
    } on CloudError catch (e) {
      _error = e.why == CloudFail.login
          ? 'Sai email hoặc mật khẩu.'
          : 'Chưa kết nối được. Bạn xem lại mạng rồi thử lại nhé.';
    } catch (_) {
      _error = 'Chưa đăng nhập được. Bạn thử lại nhé.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _do(Future<void> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
    } catch (_) {}
    if (mounted) setState(() => _busy = false);
  }

  Widget _small(String s) =>
      Text(s, style: const TextStyle(fontSize: 16, color: Colors.white70));

  Widget _strong(String s) => Text(
    s,
    style: const TextStyle(
      fontSize: 19,
      color: kAccent,
      fontWeight: FontWeight.w800,
    ),
  );

  Widget _button(String t, VoidCallback f, {bool quiet = false}) => SizedBox(
    width: double.infinity,
    height: 58,
    child: FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: quiet ? kPanel : kAccent,
        foregroundColor: quiet ? Colors.white70 : Colors.black,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      onPressed: f,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          t,
          maxLines: 1,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
      ),
    ),
  );

  InputDecoration _look(String label, [Widget? end]) => InputDecoration(
    labelText: label,
    suffixIcon: end,
    filled: true,
    fillColor: kPanel,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide.none,
    ),
  );

  List<Widget> _login() => [
    _small('Dùng chung tài khoản với app Nhắc việc.'),
    const SizedBox(height: 16),
    AutofillGroup(
      child: Column(
        children: [
          TextField(
            controller: _mail,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            autofillHints: const [AutofillHints.username],
            style: const TextStyle(fontSize: 19),
            decoration: _look('Email'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _pw,
            obscureText: !_show,
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: const [AutofillHints.password],
            onSubmitted: (_) => _in(),
            style: const TextStyle(fontSize: 19),
            decoration: _look(
              'Mật khẩu',
              IconButton(
                tooltip: _show ? 'Ẩn mật khẩu' : 'Hiện mật khẩu',
                icon: Icon(
                  _show
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
                onPressed: () => setState(() => _show = !_show),
              ),
            ),
          ),
        ],
      ),
    ),
    const SizedBox(height: 16),
    _button(_busy ? 'Đang đăng nhập…' : 'Đăng nhập', _in),
    const SizedBox(height: 12),
    if (_error.isNotEmpty) _strong(_error),
  ];

  String get _status {
    if (Link.fail == CloudFail.setup) {
      return 'Máy chủ chưa sẵn sàng: cần chạy file SQL trên Supabase.';
    }
    if (Link.fail != null) return 'Chưa có mạng, app sẽ tự thử lại.';
    final t = Link.last;
    return t == null
        ? 'Đang cập nhật…'
        : 'Đã cập nhật lúc ${t.hour}:${two(t.minute)}';
  }

  List<Widget> _on() => [
    _strong(_status),
    if (Link.waiting > 0) ...[
      const SizedBox(height: 4),
      _small('Còn ${Link.waiting} mục chờ gửi.'),
    ],
    const SizedBox(height: 6),
    _small(Link.cloud.email ?? ''),
    const SizedBox(height: 16),
    _button(_busy ? 'Đang cập nhật…' : 'Cập nhật ngay', () => _do(Link.now)),
    const SizedBox(height: 12),
    _small(
      'Mất mạng vẫn ghi chuyến bình thường, mở app lúc có mạng là tự gửi.',
    ),
    const SizedBox(height: 32),
    _button('Đăng xuất máy này', () => _do(Link.signOut), quiet: true),
    const SizedBox(height: 8),
    _small('Đăng xuất thì chuyến đi trên máy này vẫn còn.'),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Dùng nhiều máy')),
    body: ValueListenableBuilder(
      valueListenable: Link.view,
      builder: (_, _, _) => ListView(
        padding: const EdgeInsets.all(20),
        children: Link.on ? _on() : _login(),
      ),
    ),
  );
}
