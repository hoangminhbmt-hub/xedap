import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mailer/mailer.dart';
import 'package:mailer/smtp_server/gmail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'format.dart';
import 'guard.dart';
import 'models.dart';
import 'voice.dart';

/// Một hạng mục bảo dưỡng: đếm số km đã đi kể từ lần reset (vừa thay / vừa làm xong).
class MaintItem {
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
      {this.km = 0, this.resetAt, this.lastRunKm, this.enabled = true, this.soonSent = false, this.dueSentKm});

  Map<String, dynamic> toJson() => {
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
        km: (j['k'] as num).toDouble(),
        resetAt: j['t'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['t'] as int),
        lastRunKm: (j['p'] as num?)?.toDouble(),
        enabled: j['off'] != true,
        soonSent: j['ss'] == true,
        dueSentKm: (j['ds'] as num?)?.toDouble(),
      );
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
  bool smsOn = false, emailOn = false;
  String smsNumber = '', emailUser = '', emailTo = '';
  String lastSend = ''; // kết quả lần gửi gần nhất (hiện cho người dùng xem)
  static const _secure = FlutterSecureStorage();
  static const _pwKey = 'maint.gmailAppPassword';

  Future<bool> hasEmailPassword() async => ((await _secure.read(key: _pwKey)) ?? '').isNotEmpty;
  Future<void> setEmailPassword(String pw) =>
      _secure.write(key: _pwKey, value: pw.replaceAll(' ', '').trim());

  Future<void> setChannels({bool? sms, String? number, bool? email, String? user, String? to}) {
    smsOn = sms ?? smsOn;
    smsNumber = number ?? smsNumber;
    emailOn = email ?? emailOn;
    emailUser = user ?? emailUser;
    emailTo = to ?? emailTo;
    return _save();
  }

  static const _key = 'maint.v2';

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      smsOn = p.getBool('maint.smsOn') ?? false;
      emailOn = p.getBool('maint.emailOn') ?? false;
      smsNumber = p.getString('maint.smsNumber') ?? '';
      emailUser = p.getString('maint.emailUser') ?? '';
      emailTo = p.getString('maint.emailTo') ?? '';
      lastSend = p.getString('maint.lastSend') ?? '';
      if (raw != null) {
        items = [
          for (final e in jsonDecode(raw) as List) MaintItem.fromJson(e as Map<String, dynamic>),
        ];
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _save() async {
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, jsonEncode([for (final m in items) m.toJson()]));
      await p.setBool('maint.smsOn', smsOn);
      await p.setBool('maint.emailOn', emailOn);
      await p.setString('maint.smsNumber', smsNumber);
      await p.setString('maint.emailUser', emailUser);
      await p.setString('maint.emailTo', emailTo);
      await p.setString('maint.lastSend', lastSend);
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

  /// Nội dung nhắc (dùng chung cho thông báo, SMS, email)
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

  /// Tự báo qua mọi kênh đã bật: thông báo điện thoại + giọng nói (luôn có), SMS, email.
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
    if (smsOn && smsNumber.trim().isNotEmpty) {
      final n = await Guard.sendSms([smsNumber.trim()], text);
      res.add(n > 0 ? 'SMS đã gửi' : 'SMS lỗi (thiếu quyền SMS hoặc mất sóng)');
    }
    if (emailOn && emailUser.trim().isNotEmpty) {
      res.add(await _email(title, text));
    }
    final now = DateTime.now();
    lastSend = '${two(now.hour)}:${two(now.minute)} ${two(now.day)}/${two(now.month)}: '
        '${res.isEmpty ? 'chỉ thông báo trên điện thoại' : res.join(' · ')}';
    await _save();
  }

  Future<String> _email(String subject, String body) async {
    final pw = (await _secure.read(key: _pwKey)) ?? '';
    if (pw.isEmpty) return 'Email lỗi: chưa nhập mật khẩu ứng dụng';
    final user = emailUser.trim();
    final msg = Message()
      ..from = Address(user, 'Hành Trình')
      ..recipients.add(emailTo.trim().isEmpty ? user : emailTo.trim())
      ..subject = subject
      ..text = body;
    try {
      await send(msg, gmail(user, pw), timeout: const Duration(seconds: 30));
      return 'Email đã gửi';
    } catch (e) {
      final t = e.toString();
      return t.contains('535') || t.toLowerCase().contains('auth')
          ? 'Email lỗi: sai Gmail hoặc mật khẩu ứng dụng'
          : 'Email lỗi: không gửi được (mạng?)';
    }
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
