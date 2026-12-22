import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Cầu nối tới phần canh xe viết bằng Kotlin (GuardService) – xem MainActivity.kt.
class Guard extends ChangeNotifier {
  static final i = Guard._();
  Guard._();

  static const _ch = MethodChannel('xedap/guard');
  static const _ev = EventChannel('xedap/guard/events');

  Map<String, dynamic> s = {};

  /// Gọi khi cần chuyển sang tab Canh xe (bấm vào thông báo canh xe).
  final openTab = ValueNotifier<String?>(null);

  /// Bấm "Tắt hẳn" trên thông báo canh xe (tăng mỗi lần bấm)
  final shutdownReq = ValueNotifier<int>(0);

  /// Bấm "Để chạy tiếp" trên thông báo nhắc tắt app (tăng mỗi lần bấm)
  final offKeep = ValueNotifier<int>(0);

  bool get running => s['running'] == true;
  bool get connected => s['connected'] == true;
  bool get linked => s['linked'] == true;
  bool get guard => s['guard'] == true;
  bool get sleeping => s['sleeping'] == true;
  bool get siren => s['siren'] == true;
  String get alarmTitle => s['alarmTitle'] ?? '';
  String get alarmMsg => s['alarmMsg'] ?? '';
  int? get pct => s['pct'];
  int? get mv => s['mv'];
  String? get flag => s['flag'];
  int? get vib => s['vib'];
  int? get rssi => s['rssi'];
  bool get near => s['near'] == true;
  String get addr => s['addr'] ?? '';
  String get name => s['name'] ?? 'XeDap';
  bool get hasBike => addr.isNotEmpty;
  int get early => s['early'] ?? -85;
  int get vibTh => s['vibTh'] ?? 5;
  bool get zoneOn => s['zoneOn'] ?? true;
  int get zone => s['zone'] ?? -72;
  bool get usb => s['usb'] ?? true;
  bool get battOk => s['battOk'] ?? true;
  bool get fullScreenOk => s['fullScreenOk'] ?? true;
  String get maker => s['maker'] ?? '';
  bool get btPerm => s['btPerm'] ?? false;
  bool get btOn => s['btOn'] ?? false;
  List<String> get log => ((s['log'] as List?) ?? []).cast<String>();

  void init() {
    _ev.receiveBroadcastStream().listen((e) {
      final m = Map<String, dynamic>.from(e as Map);
      if (m['shutdown'] == true) {
        shutdownReq.value++;
        return;
      }
      if (m['offKeep'] == true) {
        offKeep.value++;
        return;
      }
      if (m.containsKey('openTab')) {
        openTab.value = m['openTab'] as String?;
        return;
      }
      s = m;
      notifyListeners();
    }, onError: (_) {});
    _call<String>('takeTab').then((t) {
      if (t != null) openTab.value = t;
    });
    _call('autoStart');
  }

  static Future<T?> _call<T>(String m, [dynamic a]) async {
    try {
      return await _ch.invokeMethod<T>(m, a);
    } on MissingPluginException {
      return null;
    }
  }

  Future<void> refresh() async {
    final m = await _call<Map>('state');
    if (m != null) {
      s = Map<String, dynamic>.from(m);
      notifyListeners();
    }
  }

  Future<bool> askPermissions() async => await _call<bool>('askPermissions') ?? false;
  Future<bool> start() async => await _call<bool>('start') ?? false;
  Future<void> stop() => _call('stop');
  Future<bool> setGuard(bool on, {bool quiet = false, bool savePark = true}) async =>
      await _call<bool>('setGuard', {'on': on, 'quiet': quiet, 'savePark': savePark}) ?? false;
  Future<void> armAway(bool on) => _call('armAway', on);
  Future<void> setPark(double lat, double lng) => _call('setPark', {'lat': lat, 'lng': lng});
  Future<List<Map<String, dynamic>>> events() async {
    final l = (await _call<List>('events')) ?? [];
    final out = <Map<String, dynamic>>[];
    for (final e in l) {
      try {
        out.add(Map<String, dynamic>.from(jsonDecode(e as String) as Map));
      } catch (_) {}
    }
    return out;
  }

  Future<void> clearEvents() => _call('clearEvents');

  bool get guardVoice => s['guardVoice'] ?? true;
  bool get armingAway => s['armAway'] == true;
  double? get parkLat => (s['parkLat'] as num?)?.toDouble();
  double? get parkLng => (s['parkLng'] as num?)?.toDouble();
  DateTime? get parkTime =>
      s['parkTime'] == null ? null : DateTime.fromMillisecondsSinceEpoch(s['parkTime'] as int);

  /// Chuỗi ngắn về nguồn điện của mạch trên xe (null nếu chưa kết nối)
  String? get bikePower {
    if (!linked || pct == null || mv == null) return null;
    if (pct! < 0) return 'Xe: đã kết nối';
    if (usb) return mv! < 4300 ? 'Xe: điện yếu' : 'Xe: có điện ✓';
    return 'Pin xe ${pct!}%';
  }

  // ---- Té ngã: quyền, SMS, gọi, còi ----
  static Future<bool> askPerms(List<String> perms) async =>
      await _call<bool>('askPerms', perms) ?? false;
  static Future<int> sendSms(List<String> numbers, String text) async =>
      await _call<int>('sendSms', {'numbers': numbers, 'text': text}) ?? 0;
  static Future<bool> callNumber(String n) async => await _call<bool>('call', n) ?? false;
  static Future<void> crashSiren(bool on) => _call('crashSiren', on);

  /// Thông báo trên điện thoại; bấm vào mở app tại [tab]
  static Future<void> notify(int id, String title, String text, {String tab = 'maint'}) =>
      _call('notify', {'id': id, 'title': title, 'text': text, 'tab': tab});

  // ---- Nhắc tắt app cho đỡ tốn pin (OffReminder.kt) ----
  static Future<void> riding(bool on) => _call('riding', on);
  static Future<void> offPrefs(int min, bool say) =>
      _call('offPrefs', {'min': min, 'say': say});
  static Future<void> offNotice(String title, String text, String off) =>
      _call('offNotice', {'title': title, 'text': text, 'off': off});
  static Future<void> offCancel() => _call('offCancel');
  Future<void> mute() => _call('mute');
  Future<void> testSiren() => _call('testSiren');
  Future<void> sleepBike() => _call('sleepBike');

  /// Đóng app và bỏ khỏi danh sách ứng dụng gần đây
  static Future<void> exitApp() => _call('exitApp');

  /// Báo thức đạp xe xong: thôi hiện trên màn hình khoá
  static Future<void> alarmDone() => _call('alarmDone');
  Future<void> enableBt() => _call('enableBt');
  Future<void> ignoreBattery() => _call('ignoreBattery');
  Future<void> fullScreenSetting() => _call('fullScreenSetting');
  Future<void> oemSettings() => _call('oemSettings');
  Future<String> oemSteps() async => await _call<String>('oemSteps') ?? '';
  Future<int?> zoneFromHere() => _call<int>('zoneFromHere');
  Future<void> pick(String addr, String name) => _call('pick', {'addr': addr, 'name': name});
  Future<void> setPrefs(Map<String, dynamic> p) async {
    s = {...s, ...p};
    notifyListeners();
    await _call('setPrefs', p);
  }

  /// Quét 8 giây; ném lỗi PlatformException với message tiếng Việt.
  Future<List<Map<String, dynamic>>> scan() async {
    final r = await _ch.invokeMethod<List>('scan');
    return (r ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  // ---- Chia sẻ thẳng vào app (dùng chung kênh Android) ----
  static Future<List<String>> installed(List<String> pkgs) async =>
      ((await _call<List>('installed', pkgs)) ?? []).cast<String>();

  static Future<bool> shareTo(String pkg, String path, String mime, String text) async =>
      await _call<bool>('shareTo', {'pkg': pkg, 'path': path, 'mime': mime, 'text': text}) ??
      false;

  static Future<bool> saveImage(String path) async =>
      await _call<bool>('saveImage', {'path': path}) ?? false;
}

// Ước lượng khoảng cách rất thô theo tín hiệu (giống Proto.kt)
String distText(int r) => r > -60
    ? '~1–2 m'
    : r > -65
        ? '~2–3 m'
        : r > -70
            ? '~3–5 m'
            : r > -75
                ? '~5–8 m'
                : r > -80
                    ? '~8–12 m'
                    : r > -85
                        ? '~12–15 m'
                        : '> 15 m';

String distWord(int r) => r > -60
    ? 'Rất gần'
    : r > -75
        ? 'Gần'
        : r > -88
            ? 'Xa'
            : 'Rất xa';
