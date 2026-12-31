import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../nav.dart';
import '../settings.dart';
import '../tracker.dart';
import 'nav_screen.dart';

/// Nơi muốn đi thật, chọn từ một lộ trình đã đạp thử
typedef LearnGoal = ({String name, LatLng dest});

/// Mở phần đạp thử trên bản đồ. [saved]: vào thẳng danh sách đã lưu.
/// Người dùng bấm "Đi thật" thì đóng lại và dẫn đường bằng xe đạp.
Future<void> openLearn(BuildContext context, {bool saved = false}) async {
  if (Tracker.i.active) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đang ghi chuyến thật. Kết thúc chuyến rồi hãy đạp thử.'),
      ),
    );
    return;
  }
  final goal = await Navigator.of(context).push<LearnGoal>(
    MaterialPageRoute(builder: (_) => LearnScreen(saved: saved)),
  );
  if (goal != null && context.mounted) {
    await startNav(context, goal.name, goal.dest, Vehicle.bike);
  }
}

/// Đạp thử trên bản đồ: trang web nằm sẵn trong app (assets/hocban), vẽ bằng LearnView.kt.
/// Chuyến đạp thử lưu riêng trong trang đó, KHÔNG vào RideStore: không cộng km, calo, bảo dưỡng.
class LearnScreen extends StatefulWidget {
  final bool saved;
  const LearnScreen({this.saved = false, super.key});
  @override
  State<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends State<LearnScreen> with WidgetsBindingObserver {
  MethodChannel? _ch;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WakelockPlus.enable().catchError((_) {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ch?.setMethodCallHandler(null);
    _sleepAgain();
    super.dispose();
  }

  /// Chỉ một lần: màn này đóng hẳn SAU khi màn dẫn đường đã mở,
  /// tắt lần nữa lúc đó sẽ làm màn hình ngủ giữa chừng khi đang dẫn đường
  bool _awake = true;
  void _sleepAgain() {
    if (!_awake) return;
    _awake = false;
    WakelockPlus.disable().catchError((_) {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused) _call('pause');
    if (s == AppLifecycleState.resumed) _call('resume');
  }

  Future<Object?> _call(String m) async {
    try {
      return await _ch?.invokeMethod<Object?>(m);
    } catch (_) {
      return null;
    }
  }

  void _created(int id) {
    _ch = MethodChannel('xedap/learn/$id')
      ..setMethodCallHandler((c) async {
        if (!mounted) return;
        if (c.method == 'close') Navigator.of(context).pop();
        if (c.method == 'nav') {
          _sleepAgain();
          final a = c.arguments as Map;
          Navigator.of(context).pop<LearnGoal>((
            name: a['name'] as String,
            dest: LatLng(
              (a['lat'] as num).toDouble(),
              (a['lng'] as num).toDouble(),
            ),
          ));
        }
      });
  }

  Future<void> _back() async {
    final moved = await _call('back') == true;
    if (!moved && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope<LearnGoal>(
    canPop: false,
    onPopInvokedWithResult: (did, _) {
      if (!did) _back();
    },
    child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle
          .dark, // nền trang sáng: chữ thanh trạng thái màu tối
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: AndroidView(
            viewType: 'xedap/learn',
            creationParams: {
              'saved': widget.saved,
              'kg': AppSettings.i.weight,
              // trang web không tự theo cỡ chữ điện thoại
              'chu': MediaQuery.textScalerOf(context).scale(16) / 16,
            },
            creationParamsCodec: const StandardMessageCodec(),
            onPlatformViewCreated: _created,
            gestureRecognizers: {
              Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
            },
          ),
        ),
      ),
    ),
  );
}
