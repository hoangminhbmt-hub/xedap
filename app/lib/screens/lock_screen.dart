import 'dart:async';

import 'package:flutter/material.dart';

import '../app_lock.dart';
import '../widgets.dart';
import 'ride_screen.dart' show showSosSheet;

/// Bàn phím số to + 4 chấm. [onBio]: nút vân tay ở góc dưới trái (null = không có).
class PinPad extends StatefulWidget {
  final String title;
  final String? message; // dòng báo dưới chấm (sai mã, chờ...)
  final bool messageIsError;
  final bool enabled;
  final ValueChanged<String> onDone;
  final VoidCallback? onBio;
  const PinPad({
    super.key,
    required this.title,
    required this.onDone,
    this.message,
    this.messageIsError = false,
    this.enabled = true,
    this.onBio,
  });

  @override
  State<PinPad> createState() => PinPadState();
}

class PinPadState extends State<PinPad> {
  String _pin = '';

  void clear() => setState(() => _pin = '');

  void _key(String k) {
    if (!widget.enabled) return;
    if (k == '<') {
      if (_pin.isNotEmpty) {
        setState(() => _pin = _pin.substring(0, _pin.length - 1));
      }
      return;
    }
    if (_pin.length >= AppLock.pinLen) return;
    setState(() => _pin += k);
    if (_pin.length == AppLock.pinLen) {
      final p = _pin;
      // cho thấy chấm cuối rồi mới xử lý
      Future.delayed(const Duration(milliseconds: 120), () {
        if (!mounted) return;
        setState(() => _pin = '');
        widget.onDone(p);
      });
    }
  }

  Widget _btn(String k, double d) {
    Widget child;
    VoidCallback? tap = () => _key(k);
    Color bg = const Color(0xFF262A31);
    if (k == 'bio') {
      if (widget.onBio == null) return SizedBox(width: d, height: d);
      child = Icon(Icons.fingerprint, size: d * 0.55, color: kAccent);
      tap = widget.onBio;
      bg = Colors.transparent;
    } else if (k == '<') {
      child = Icon(Icons.backspace_outlined, size: d * 0.38);
      bg = Colors.transparent;
    } else {
      child = Padding(
        padding: EdgeInsets.all(d * 0.18),
        child: FittedBox(
          child: Text(
            k,
            style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w600),
          ),
        ),
      );
    }
    return SizedBox(
      width: d,
      height: d,
      child: Material(
        color: bg,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: tap,
          child: Center(child: child),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['bio', '0', '<'],
    ];
    return Column(
      children: [
        Text(
          widget.title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var k = 0; k < AppLock.pinLen; k++)
              Container(
                width: 18,
                height: 18,
                margin: const EdgeInsets.symmetric(horizontal: 9),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: k < _pin.length ? kAccent : null,
                  border: Border.all(color: kAccent, width: 2),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 44,
          child: Center(
            child: FittedBox(
              child: Text(
                widget.message ?? '',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  color: widget.messageIsError ? kDanger : Colors.white70,
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (_, c) {
              const gap = 14.0;
              final d = [
                (c.maxWidth - 2 * gap) / 3,
                (c.maxHeight - 3 * gap) / 4,
                84.0,
              ].reduce((a, b) => a < b ? a : b);
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final r in rows)
                      Padding(
                        padding: EdgeInsets.only(
                          bottom: r == rows.last ? 0 : gap,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final k in r)
                              Padding(
                                padding: EdgeInsets.only(
                                  right: k == r.last ? 0 : gap,
                                ),
                                child: _btn(k, d),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Màn khoá: hỏi vân tay ngay; không được thì gõ mã. Có nút SOS và "Quên mã?".
class LockScreen extends StatefulWidget {
  const LockScreen({super.key});
  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final _pad = GlobalKey<PinPadState>();
  String? _msg;
  bool _err = false;
  bool _bioOk = false;
  Timer? _tick;

  AppLock get l => AppLock.i;

  @override
  void initState() {
    super.initState();
    _startTick();
    if (l.bio) {
      l.hasBio().then((ok) {
        if (!mounted) return;
        setState(() => _bioOk = ok);
        if (ok && l.waitLeft() == 0) _bio();
      });
    }
  }

  void _startTick() {
    _tick?.cancel();
    if (l.waitLeft() == 0) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (l.waitLeft() == 0) {
        t.cancel();
        _msg = null;
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _bio() async {
    final r = await l.unlockBio();
    if (!mounted || r == null || r.isEmpty) return;
    setState(() {
      _msg = r;
      _err = true;
    });
  }

  Future<void> _pin(String p) async {
    if (await l.tryPin(p)) return;
    if (!mounted) return;
    final w = l.waitLeft();
    setState(() {
      _err = true;
      _msg = w > 0
          ? null
          : 'Sai mã – còn ${AppLock.maxFails - l.fails} lần thử';
    });
    _startTick();
  }

  Future<void> _forgot() async {
    final r = await l.unlockDevice();
    if (!mounted || r == null) return;
    setState(() {
      _err = true;
      _msg = r.isEmpty ? null : r;
    });
  }

  @override
  Widget build(BuildContext context) {
    final w = l.waitLeft();
    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Column(
            children: [
              const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.lock_outline, color: kAccent),
                  SizedBox(width: 8),
                  Text(
                    'Hành Trình',
                    style: TextStyle(fontSize: 18, color: Colors.white70),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Expanded(
                child: PinPad(
                  key: _pad,
                  title: 'Nhập mã mở khoá',
                  enabled: w == 0,
                  message: w > 0 ? 'Sai nhiều lần – chờ $w giây' : _msg,
                  messageIsError: w > 0 || _err,
                  onDone: _pin,
                  onBio: _bioOk && l.bio ? _bio : null,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: _forgot,
                      child: const FittedBox(
                        child: Text('Quên mã?', style: TextStyle(fontSize: 18)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: kDanger,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 52),
                      ),
                      onPressed: () => showSosSheet(context),

                      child: const FittedBox(
                        child: Text(
                          'SOS',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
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

/// Đặt mã: gõ 2 lần. Trả về mã (hoặc null nếu bấm quay lại).
class PinSetupScreen extends StatefulWidget {
  const PinSetupScreen({super.key});
  @override
  State<PinSetupScreen> createState() => _PinSetupScreenState();
}

class _PinSetupScreenState extends State<PinSetupScreen> {
  String? _first;
  String? _msg;

  void _done(String p) {
    if (_first == null) {
      setState(() {
        _first = p;
        _msg = null;
      });
    } else if (p == _first) {
      Navigator.pop(context, p);
    } else {
      setState(() {
        _first = null;
        _msg = 'Hai lần không giống nhau – gõ lại từ đầu';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Đặt mã mở khoá')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: PinPad(
            key: ValueKey(_first == null),
            title: _first == null ? 'Gõ mã 4 số' : 'Gõ lại mã để chắc chắn',
            message: _msg ?? 'Nhớ mã này để mở app',
            messageIsError: _msg != null,
            onDone: _done,
          ),
        ),
      ),
    );
  }
}

/// Mục "Khoá ứng dụng" trong Cài đặt
class LockSettings extends StatelessWidget {
  const LockSettings({super.key});

  Future<void> _snack(BuildContext c, String m) async =>
      ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

  /// Thử vân tay một lần; được thì bật, không thì báo
  Future<void> _turnBio(BuildContext c) async {
    final l = AppLock.i;
    if (!await l.hasBio()) {
      await l.set(bio: false);
      if (c.mounted) {
        _snack(c, 'Điện thoại chưa cài vân tay – app mở bằng mã số.');
      }
      return;
    }
    final r = await l.testBio();
    await l.set(bio: r == null);
    if (!c.mounted) return;
    _snack(
      c,
      r == null
          ? 'Đã bật mở bằng vân tay.'
          : r.isEmpty
          ? 'Chưa bật vân tay – app mở bằng mã số.'
          : r,
    );
  }

  Future<void> _newPin(BuildContext c, {required bool first}) async {
    final pin = await Navigator.of(
      c,
    ).push<String>(MaterialPageRoute(builder: (_) => const PinSetupScreen()));
    if (pin == null || !c.mounted) return;
    await AppLock.i.setPin(pin);
    if (!c.mounted) return;
    if (first) {
      if (AppLock.i.bio) await _turnBio(c);
    } else {
      _snack(c, 'Đã đổi mã.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppLock.i,
      builder: (context, _) {
        final l = AppLock.i;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              title: const Text('Khoá ứng dụng'),
              subtitle: const Text('Mở app phải gõ mã 4 số hoặc chạm vân tay'),
              value: l.enabled,
              onChanged: (v) =>
                  v ? _newPin(context, first: true) : l.set(enabled: false),
            ),
            if (l.enabled) ...[
              SwitchListTile(
                title: const Text('Mở bằng vân tay'),
                value: l.bio,
                onChanged: (v) => v ? _turnBio(context) : l.set(bio: false),
              ),
              ListTile(
                title: const Text('Mã mở khoá'),
                trailing: TextButton(
                  onPressed: () => _newPin(context, first: false),
                  child: const Text('Đổi mã', style: TextStyle(fontSize: 16)),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 10, 16, 4),
                child: Text(
                  'Rời app là khoá ngay. Ghi đường, canh xe, báo thức, lời nhắc vẫn chạy khi app đang khoá. '
                  'Quên mã: bấm "Quên mã?" rồi mở bằng mã khoá của điện thoại.',
                  style: TextStyle(color: Colors.white60),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
