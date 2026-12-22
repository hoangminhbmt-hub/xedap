import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'settings.dart';

/// Giải mã gói nhịp tim chuẩn Bluetooth (0x2A37). null = dây chưa bắt được nhịp.
int? parseHr(List<int> b) {
  if (b.length < 2) return null;
  final wide = b[0] & 1 == 1;
  if (wide && b.length < 3) return null;
  final v = wide ? b[1] | b[2] << 8 : b[1];
  return v < 30 || v > 230 ? null : v;
}

/// Nhịp tim tối đa ước tính theo tuổi (208 − 0,7 × tuổi)
int maxHrOf(int birthYear, [DateTime? now]) =>
    (208 - 0.7 * ((now ?? DateTime.now()).year - birthYear)).round();

/// Ba mức gắng sức theo phần trăm nhịp tối đa: dưới 64%, 64–76%, từ 77%
enum HrZone {
  easy('Nhẹ', Color(0xFF4DA3FF)),
  medium('Vừa sức', Color(0xFF2ED573)),
  hard('Nặng', Color(0xFFFF4757));

  final String label;
  final Color color;
  const HrZone(this.label, this.color);

  static HrZone of(int bpm, int maxHr) => bpm < maxHr * 0.64
      ? easy
      : bpm < maxHr * 0.77
      ? medium
      : hard;
}

/// Mức báo gợi ý: nơi bắt đầu mức Nặng, làm tròn 5 nhịp
int suggestLimit(int maxHr) => (maxHr * 0.77 / 5).round() * 5;

/// Nhịp tim của một chuyến: mẫu 5 giây một lần (giây đang đi, nhịp)
class HrLog {
  final List<(int, int)> samples;
  final int peak;
  final int limit; // mức báo lúc đi, 0 = không đặt
  final int maxHr; // nhịp tối đa ước tính, 0 = chưa có năm sinh
  const HrLog(this.samples, {this.peak = 0, this.limit = 0, this.maxHr = 0});

  static const step = 5, gap = 15;

  int get avg => samples.isEmpty
      ? 0
      : (samples.fold(0, (a, e) => a + e.$2) / samples.length).round();

  /// Số giây ở từng mức (không tính lúc mất tín hiệu)
  Map<HrZone, int> get zones {
    final m = {for (final z in HrZone.values) z: 0};
    if (maxHr <= 0) return m;
    for (var i = 0; i < samples.length; i++) {
      final dt = i + 1 < samples.length
          ? samples[i + 1].$1 - samples[i].$1
          : step;
      final z = HrZone.of(samples[i].$2, maxHr);
      m[z] = m[z]! + (dt > gap ? step : dt);
    }
    return m;
  }

  Map<String, dynamic> toJson() => {
    's': [
      for (final (t, b) in samples) ...[t, b],
    ],
    'p': peak,
    'l': limit,
    'm': maxHr,
  };

  factory HrLog.fromJson(Map<String, dynamic> j) {
    final s = (j['s'] as List).cast<num>();
    return HrLog(
      [
        for (var i = 0; i + 1 < s.length; i += 2)
          (s[i].toInt(), s[i + 1].toInt()),
      ],
      peak: j['p'] as int? ?? 0,
      limit: j['l'] as int? ?? 0,
      maxHr: j['m'] as int? ?? 0,
    );
  }
}

/// Ghi nhịp tim trong chuyến và quyết định lúc nào cần nói. Không đụng tới Bluetooth nên thử được.
class HrTrack {
  final samples = <(int, int)>[];
  int peak = 0;
  int _next = 0;
  DateTime? _overSince, _said, _lostSince;
  bool _seen = false, _lostSaid = false;

  /// Vượt mức liên tục bao lâu thì báo; nhắc lại sau bao lâu; mất tín hiệu bao lâu thì báo
  static const over = Duration(seconds: 10);
  static const again = Duration(minutes: 2);
  static const lost = Duration(seconds: 60);

  bool get seen => _seen;

  /// Gọi mỗi giây. [moving] = giây đang đi; trả câu cần đọc (nếu có).
  String? feed(
    DateTime now,
    int moving,
    int? bpm, {
    required int limit,
    bool walk = false,
  }) {
    if (bpm == null) {
      _overSince = null;
      if (!_seen || _lostSaid) return null;
      _lostSince ??= now;
      if (now.difference(_lostSince!) < lost) return null;
      _lostSaid = true;
      return 'Mất tín hiệu dây đeo tim.';
    }
    _seen = true;
    _lostSince = null;
    _lostSaid = false;
    peak = max(peak, bpm);
    if (moving >= _next) {
      samples.add((moving, bpm));
      _next = moving + HrLog.step;
    }
    if (limit <= 0 || bpm <= limit) {
      _overSince = null;
      return null;
    }
    _overSince ??= now;
    if (now.difference(_overSince!) < over) return null;
    if (_said != null && now.difference(_said!) < again) return null;
    _said = now;
    return 'Chú ý! Nhịp tim $bpm, vượt mức $limit. '
        'Bạn nên ${walk ? 'đi' : 'đạp'} chậm lại.';
  }

  HrLog? log({required int limit, required int maxHr}) => samples.isEmpty
      ? null
      : HrLog(List.of(samples), peak: peak, limit: limit, maxHr: maxHr);
}

/// Dây đeo ngực đo nhịp tim (XOSS, Magene…) – phần Bluetooth ở HeartLink.kt.
class Heart extends ChangeNotifier {
  static final i = Heart._();
  Heart._();

  static const _ch = MethodChannel('xedap/heart');
  static const _ev = EventChannel('xedap/heart/events');

  /// off | search | connecting | on | btoff | perm | nohr
  String state = 'off';
  int? battery;
  int? _bpm;
  Timer? _stale;
  StreamSubscription<dynamic>? _sub;
  bool _ride = false, _screen = false;

  /// Nhịp tim hiện tại; null khi dây chưa bắt được nhịp hoặc im quá 6 giây
  int? get bpm => _bpm;
  bool get paired => AppSettings.i.hrAddr.isNotEmpty;

  void _listen() => _sub ??= _ev.receiveBroadcastStream().listen(
    (e) => onEvent(Map<String, dynamic>.from(e as Map)),
    onError: (_) {},
  );

  @visibleForTesting
  void onEvent(Map<String, dynamic> m) {
    if (m['st'] case final String s) {
      state = s;
      if (s != 'on') _clear();
    }
    if (m['bat'] case final int b) battery = b.clamp(0, 100);
    if (m['hr'] case final List<int> b) {
      _bpm = parseHr(b);
      _stale?.cancel();
      _stale = Timer(const Duration(seconds: 6), () {
        _bpm = null;
        notifyListeners();
      });
    }
    notifyListeners();
  }

  void _clear() {
    _bpm = null;
    _stale?.cancel();
    _stale = null;
  }

  static Future<T?> _call<T>(String m, [dynamic a]) async {
    try {
      return await _ch.invokeMethod<T>(m, a);
    } on MissingPluginException {
      return null;
    }
  }

  /// Chỉ giữ kết nối khi đang ghi chuyến hoặc đang mở màn Cảm biến tim (đỡ tốn pin)
  void ride(bool on) {
    _ride = on;
    _sync();
  }

  void screen(bool on) {
    _screen = on;
    _sync();
  }

  Future<void> _sync() async {
    if (paired && (_ride || _screen)) {
      _listen();
      final s = AppSettings.i;
      try {
        await _call('connect', {'addr': s.hrAddr, 'name': s.hrName});
      } on PlatformException catch (_) {
        onEvent({'st': 'perm'});
      }
    } else {
      _clear();
      state = 'off';
      await _call('disconnect');
    }
  }

  /// Quét 8 giây; ném PlatformException với câu tiếng Việt.
  Future<List<({String addr, String name})>> scan() async {
    final r = await _ch.invokeMethod<List>('scan');
    return [
      for (final e in r ?? [])
        (addr: (e as Map)['addr'] as String, name: e['name'] as String),
    ];
  }

  Future<void> pick(String addr, String name) async {
    battery = null;
    AppSettings.i.update(
      (s) => s
        ..hrAddr = addr
        ..hrName = name,
    );
    await _sync();
    notifyListeners();
  }

  Future<void> forget() => pick('', '');
}
