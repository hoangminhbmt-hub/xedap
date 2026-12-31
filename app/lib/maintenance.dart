import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'format.dart';
import 'guard.dart';
import 'models.dart';
import 'voice.dart';
import 'zalo.dart';

/// Một hạng mục bảo dưỡng: đếm số km đã đi kể từ lần reset (vừa thay / vừa làm xong).
class MaintItem {
  String uid; // không đổi khi sửa tên, để các máy nhận ra cùng một mục
  VehicleMode mode;
  String name;
  int everyKm; // đến hạn sau mỗi chừng này km
  double km; // đã đi kể từ lần reset
  DateTime? resetAt;
  double? lastRunKm; // lần trước reset lúc đã đi bao nhiêu km
  bool enabled; // tắt = không đếm, không nhắc
  bool soonSent; // đã báo "sắp đến hạn"
  double? dueSentKm; // lần báo "đến hạn" gần nhất ở mốc km nào
  MaintItem(this.mode, this.name, this.everyKm,
      {String? uid, this.km = 0, this.resetAt, this.lastRunKm, this.enabled = true, this.soonSent = false, this.dueSentKm})
      : uid = uid ?? '${mode.index}|$name';

  Map<String, dynamic> toJson() => {
        'u': uid,
        'm': mode.index,
        'n': name,
        'e': everyKm,
        'k': km,
        if (resetAt != null) 't': resetAt!.millisecondsSinceEpoch,
        if (lastRunKm != null) 'p': lastRunKm,
        if (!enabled) 'off': true,
        if (soonSent) 'ss': true,
        if (dueSentKm != null) 'ds': dueSentKm,
      };

  factory MaintItem.fromJson(Map<String, dynamic> j) => MaintItem(
        VehicleMode.values[j['m'] as int],
        j['n'] as String,
        j['e'] as int,
        uid: j['u'] as String?,
        km: (j['k'] as num).toDouble(),
        resetAt: j['t'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['t'] as int),
        lastRunKm: (j['p'] as num?)?.toDouble(),
        enabled: j['off'] != true,
        soonSent: j['ss'] == true,
        dueSentKm: (j['ds'] as num?)?.toDouble(),
      );
}

/// "Tra dầu sên (xích)" -> "Tra dầu sên"
String shortName(String name) {
  final s = name.replaceAll(RegExp(r'\s*\([^)]*\)'), '').trim();
  return s.isEmpty ? name.trim() : s;
}

/// Nhắc bảo dưỡng: mỗi chuyến ghi bằng app cộng km vào các hạng mục của đúng loại xe.
class Maintenance extends ChangeNotifier {
  Maintenance._();
  static final i = Maintenance._();

  List<MaintItem> items = defaults();

  static List<MaintItem> defaults() => [
        MaintItem(VehicleMode.moto, 'Thay nhớt máy', 1500),
        MaintItem(VehicleMode.moto, 'Tra dầu sên (xích)', 500),
        MaintItem(VehicleMode.moto, 'Thay nhớt láp / hộp số', 5000),
        MaintItem(VehicleMode.moto, 'Kiểm tra má phanh', 5000),
        MaintItem(VehicleMode.moto, 'Vệ sinh / thay lọc gió', 8000),
        MaintItem(VehicleMode.moto, 'Thay bugi', 8000),
        MaintItem(VehicleMode.bike, 'Tra dầu sên (xích)', 200),
        MaintItem(VehicleMode.bike, 'Kiểm tra phanh', 500),
        MaintItem(VehicleMode.bike, 'Kiểm tra lốp', 1000),
        MaintItem(VehicleMode.bike, 'Thay xích', 3000),
      ];

  List<MaintItem> of(VehicleMode m) => items.where((x) => x.mode == m).toList();
  List<MaintItem> _active(VehicleMode m) => of(m).where((x) => x.enabled).toList();
  double left(MaintItem m) => m.everyKm - m.km;
  bool due(MaintItem m) => left(m) <= 0;
  bool soon(MaintItem m) => !due(m) && left(m) <= m.everyKm * 0.1;
  List<MaintItem> dueItems(VehicleMode mode) => _active(mode).where(due).toList();

  // ---------- Cách nhắc tự động ----------
  bool smsOn = false;
  String smsNumber = '';
  String lastSend = ''; // kết quả lần gửi gần nhất (hiện cho người dùng xem)
  List<String> zaloQueue = []; // tin Zalo chưa gửi được (mất sóng) – gửi lại sau
  String _zaloCode = '';
  static const _secure = FlutterSecureStorage();
  static const _zaloKey = 'maint.zaloCode';

  /// Đã nhập mã ghép nối Zalo (và bản cài có kết nối Zalo)
  bool get zaloOn => _zaloCode.isNotEmpty && Zalo.available;

  Future<void> setZaloCode(String code) async {
    _zaloCode = code.replaceAll(RegExp(r'\D'), '');
    await _secure.write(key: _zaloKey, value: _zaloCode);
    await _save();
  }

  Future<void> setChannels({bool? sms, String? number}) {
    smsOn = sms ?? smsOn;
    smsNumber = number ?? smsNumber;
    return _save();
  }

  /// Gửi các tin Zalo còn tồn (gọi khi mở app / bắt đầu chuyến). Trả về kết quả tin cuối.
  bool _flushing = false;
  Future<String?> flushZalo() async {
    if (!zaloOn || zaloQueue.isEmpty || _flushing) return null;
    _flushing = true;
    String? last;
    try {
      while (zaloQueue.isNotEmpty) {
        last = await Zalo.send(_zaloCode, zaloQueue.first);
        if (Zalo.retryable(last)) break; // mất mạng: để lần sau
        zaloQueue.removeAt(0); // gửi xong, hoặc lỗi không thử lại được (sai mã…)
      }
      await _save();
    } finally {
      _flushing = false;
    }
    return last;
  }

  static const _key = 'maint.v2';
  bool broken = false; // đọc dữ liệu trên máy bị lỗi

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      smsOn = p.getBool('maint.smsOn') ?? false;
      smsNumber = p.getString('maint.smsNumber') ?? '';
      lastSend = p.getString('maint.lastSend') ?? '';
      zaloQueue = p.getStringList('maint.zaloQueue') ?? [];
      _zaloCode = (await _secure.read(key: _zaloKey)) ?? '';
      if (raw != null) {
        items = [
          for (final e in jsonDecode(raw) as List) MaintItem.fromJson(e as Map<String, dynamic>),
        ];
      }
    } catch (_) {
      broken = true;
    }
    notifyListeners();
  }

  Future<void> _save() async {
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, jsonEncode([for (final m in items) m.toJson()]));
      await p.setBool('maint.smsOn', smsOn);
      await p.setString('maint.smsNumber', smsNumber);
      await p.setString('maint.lastSend', lastSend);
      await p.setStringList('maint.zaloQueue', zaloQueue);
    } catch (_) {}
  }

  /// Sau mỗi chuyến: cộng km vào các hạng mục đang bật của loại xe đó, rồi tự nhắc nếu cần
  Future<void> addKm(VehicleMode mode, double km) async {
    for (final m in _active(mode)) {
      m.km += km;
    }
    final alerts = checkAlerts(mode);
    await _save();
    if (alerts.isNotEmpty) await deliver(mode, alerts);
  }

  /// Hạng mục cần báo: "sắp đến hạn" một lần; "đến hạn" lần đầu rồi cứ quá thêm 100 km báo lại.
  List<(MaintItem, bool)> checkAlerts(VehicleMode mode) {
    final out = <(MaintItem, bool)>[];
    for (final m in _active(mode)) {
      if (due(m)) {
        final last = m.dueSentKm;
        if (last == null || m.km - last >= 100) {
          m.dueSentKm = m.km;
          m.soonSent = true;
          out.add((m, true));
        }
      } else if (soon(m) && !m.soonSent) {
        m.soonSent = true;
        out.add((m, false));
      }
    }
    return out;
  }

  /// Nội dung nhắc (dùng chung cho thông báo, Zalo, SMS)
  String alertText(VehicleMode mode, List<(MaintItem, bool)> alerts) {
    final lines = [
      for (final (m, isDue) in alerts)
        isDue
            ? '- ĐẾN HẠN ${m.name.toUpperCase()}: đã đi ${fmtThousands(m.km)} km (mốc ${fmtThousands(m.everyKm)} km)'
            : '- Sắp đến hạn ${m.name.toLowerCase()}: ${leftText(m)} (mốc ${fmtThousands(m.everyKm)} km)',
    ];
    return '[Hành Trình] Bảo dưỡng ${mode.label.toLowerCase()}:\n${lines.join('\n')}\n'
        'Làm xong thì mở app Hành Trình > Cài đặt > Bảo dưỡng, bấm RESET mục đó.';
  }

  /// Tự báo qua mọi kênh đã bật: thông báo điện thoại + giọng nói (luôn có), Zalo, SMS.
  Future<void> deliver(VehicleMode mode, List<(MaintItem, bool)> alerts, {bool test = false}) async {
    final anyDue = alerts.any((a) => a.$2);
    final title = '${test ? '[THỬ] ' : ''}🔧 ${mode.label}: '
        '${anyDue ? 'đến hạn' : 'sắp đến hạn'} ${alerts.map((a) => a.$1.name.toLowerCase()).join(', ')}';
    final text = alertText(mode, alerts);
    await Guard.notify(200 + mode.index, title, text.replaceFirst(RegExp(r'^\[Hành Trình\] [^\n]*\n'), ''));
    Voice.say('Nhắc bảo dưỡng ${mode.label.toLowerCase()}: '
        '${alerts.map((a) => '${a.$2 ? 'đã đến hạn' : 'sắp đến hạn'} ${a.$1.name.toLowerCase()}').join(', ')}.',
        force: true);
    final res = <String>[];
    if (zaloOn) {
      zaloQueue.add(test ? text.replaceFirst('[Hành Trình] ', '[Hành Trình] [THỬ] ') : text);
      if (zaloQueue.length > 20) zaloQueue.removeRange(0, zaloQueue.length - 20);
      res.add(Zalo.explain(await flushZalo() ?? 'mang'));
    }
    if (smsOn && smsNumber.trim().isNotEmpty) {
      final n = await Guard.sendSms([smsNumber.trim()], text);
      res.add(n > 0 ? 'SMS đã gửi' : 'SMS lỗi (thiếu quyền SMS hoặc mất sóng)');
    }
    final now = DateTime.now();
    lastSend = '${two(now.hour)}:${two(now.minute)} ${two(now.day)}/${two(now.month)}: '
        '${res.isEmpty ? 'chỉ thông báo trên điện thoại' : res.join(' · ')}';
    await _save();
  }

  /// Gửi thử qua mọi kênh đã bật
  Future<void> sendTest() async {
    if (items.isEmpty) return;
    final sample = items.first;
    await deliver(sample.mode, [(sample, true)], test: true);
  }

  /// Vừa thay / vừa làm xong: tính lại từ 0
  Future<void> reset(MaintItem m) {
    m.lastRunKm = m.km;
    m.km = 0;
    m.soonSent = false;
    m.dueSentKm = null;
    m.resetAt = DateTime.now();
    return _save();
  }

  Future<void> add(MaintItem m) {
    m.resetAt ??= DateTime.now(); // bắt đầu đếm từ lúc thêm
    if (items.any((x) => x.uid == m.uid)) m.uid += '|${m.resetAt!.millisecondsSinceEpoch}';
    items.add(m);
    return _save();
  }

  Future<void> changed() => _save();

  Future<void> remove(MaintItem m) {
    items.remove(m);
    return _save();
  }

  /// Câu nhắc khi bắt đầu chuyến (rỗng nếu không có gì đến hạn)
  String reminder(VehicleMode mode) {
    final d = dueItems(mode);
    if (d.isEmpty) return '';
    return 'Nhắc bảo dưỡng: đã đến hạn ${d.map((m) => m.name.toLowerCase()).join(', ')}. ';
  }

  /// "còn 320 km" / "quá 120 km"
  String leftText(MaintItem m) {
    final l = left(m);
    return l >= 0 ? 'còn ${fmtThousands(l)} km' : 'quá ${fmtThousands(-l)} km';
  }
}
