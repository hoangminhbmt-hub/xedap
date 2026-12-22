import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Khoá ứng dụng: mã 4 số (lưu dạng băm, không lưu mã thật) + vân tay của điện thoại.
/// Rời app (tắt màn hình, sang app khác) là khoá ngay. Ghi đường, canh xe, báo thức vẫn chạy khi khoá.
class AppLock extends ChangeNotifier {
  AppLock._();
  static final i = AppLock._();

  static const pinLen = 4;
  static const maxFails = 5;
  static const waitSec = 30;

  bool enabled = false;
  bool bio = true; // mở bằng vân tay
  String? _pin; // "muối:băm"

  bool locked = false;
  int fails = 0;
  DateTime? waitUntil; // gõ sai nhiều: chờ tới giờ này
  bool _authing = false; // đang hỏi vân tay / mã điện thoại (app tạm ẩn, không tính là rời app)
  int _hold = 0; // màn báo thức / té ngã đang mở: tạm không che

  /// Có hiện màn khoá không
  bool get showing => enabled && locked && _hold == 0;
  bool get hasPin => _pin != null;

  final _auth = LocalAuthentication();

  /// Dựng ảnh thử: giả có / không có vân tay
  @visibleForTesting
  static bool? fakeBio;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    _pin = p.getString('lockPin');
    enabled = (p.getBool('lockOn') ?? false) && _pin != null;
    bio = p.getBool('lockBio') ?? true;
    final w = p.getInt('lockWait');
    waitUntil = w == null ? null : DateTime.fromMillisecondsSinceEpoch(w);
    fails = p.getInt('lockFails') ?? 0;
    locked = enabled; // mở app: khoá
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('lockOn', enabled);
    await p.setBool('lockBio', bio);
    if (_pin != null) await p.setString('lockPin', _pin!);
    await p.setInt('lockFails', fails);
    if (waitUntil != null) {
      await p.setInt('lockWait', waitUntil!.millisecondsSinceEpoch);
    } else {
      await p.remove('lockWait');
    }
  }

  static String _hash(String salt, String pin) {
    var h = utf8.encode('$salt:$pin');
    for (var k = 0; k < 5000; k++) {
      h = Uint8List.fromList(sha256.convert(h).bytes);
    }
    return base64Url.encode(h);
  }

  /// Đặt mã mới và bật khoá
  Future<void> setPin(String pin) async {
    final r = Random.secure();
    final salt = base64Url.encode(List.generate(12, (_) => r.nextInt(256)));
    _pin = '$salt:${_hash(salt, pin)}';
    enabled = true;
    fails = 0;
    waitUntil = null;
    await _save();
    notifyListeners();
  }

  Future<void> set({bool? enabled, bool? bio}) async {
    if (enabled != null) this.enabled = enabled && _pin != null;
    if (bio != null) this.bio = bio;
    if (!this.enabled) locked = false;
    await _save();
    notifyListeners();
  }

  /// Còn phải chờ bao nhiêu giây mới gõ mã tiếp (0 = gõ được)
  int waitLeft([DateTime? now]) {
    final w = waitUntil;
    if (w == null) return 0;
    final s = w.difference(now ?? DateTime.now()).inMilliseconds;
    return s <= 0 ? 0 : (s / 1000).ceil();
  }

  bool matches(String pin) {
    final s = _pin?.split(':');
    if (s == null || s.length != 2) return false;
    return _hash(s[0], pin) == s[1];
  }

  /// Gõ mã: đúng thì mở; sai 5 lần thì chờ 30 giây
  Future<bool> tryPin(String pin, [DateTime? now]) async {
    now ??= DateTime.now();
    if (waitLeft(now) > 0) return false;
    if (matches(pin)) {
      _unlock();
      await _save();
      return true;
    }
    fails++;
    if (fails >= maxFails) {
      fails = 0;
      waitUntil = now.add(const Duration(seconds: waitSec));
    }
    await _save();
    notifyListeners();
    return false;
  }

  void _unlock() {
    locked = false;
    fails = 0;
    waitUntil = null;
    notifyListeners();
  }

  /// Máy có vân tay (đã cài ít nhất một ngón)
  Future<bool> hasBio() async {
    if (fakeBio != null) return fakeBio!;
    try {
      return (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Hỏi vân tay (onlyBio) hoặc mã khoá màn hình của điện thoại. Trả lời: null = được,
  /// không thì là câu báo lỗi; '' = người dùng tự huỷ.
  Future<String?> _ask(String reason, {required bool onlyBio}) async {
    if (_authing) return '';
    _authing = true;
    try {
      final ok = await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: onlyBio,
        persistAcrossBackgrounding: true,
      );
      return ok ? null : '';
    } on LocalAuthException catch (e) {
      return switch (e.code) {
        LocalAuthExceptionCode.userCanceled ||
        LocalAuthExceptionCode.systemCanceled ||
        LocalAuthExceptionCode.timeout ||
        LocalAuthExceptionCode.userRequestedFallback => '',
        LocalAuthExceptionCode.noCredentialsSet =>
          'Điện thoại chưa cài mã khoá màn hình.',
        LocalAuthExceptionCode.noBiometricsEnrolled =>
          'Điện thoại chưa cài vân tay.',
        LocalAuthExceptionCode.noBiometricHardware =>
          'Điện thoại không có vân tay.',
        LocalAuthExceptionCode.temporaryLockout ||
        LocalAuthExceptionCode.biometricLockout =>
          'Vân tay bị khoá tạm do thử sai nhiều – hãy gõ mã.',
        _ => 'Không dùng được vân tay – hãy gõ mã.',
      };
    } on PlatformException {
      return 'Không dùng được vân tay – hãy gõ mã.';
    } catch (_) {
      return 'Không dùng được vân tay – hãy gõ mã.';
    } finally {
      // trả app về sau khi hộp hỏi đóng hẳn
      Future.delayed(const Duration(milliseconds: 800), () => _authing = false);
    }
  }

  /// Màn khoá: chạm vân tay để mở
  Future<String?> unlockBio() async {
    final r = await _ask('Mở khoá Hành Trình', onlyBio: true);
    if (r == null) _unlock();
    return r;
  }

  /// Quên mã: mở bằng mã khoá màn hình của điện thoại (PIN / hình vẽ / vân tay)
  Future<String?> unlockDevice() async {
    final r = await _ask(
      'Quên mã: mở bằng mã khoá của điện thoại',
      onlyBio: false,
    );
    if (r == null) {
      _unlock();
      await _save();
    }
    return r;
  }

  /// Bật vân tay trong Cài đặt: thử một lần cho chắc
  Future<String?> testBio() => _ask('Chạm vân tay để bật', onlyBio: true);

  /// App bị ẩn (tắt màn hình, sang app khác): khoá ngay – màn khoá che luôn ảnh
  /// trong danh sách app gần đây. Không tính lúc đang hỏi vân tay / mã điện thoại.
  void left([DateTime? now]) {
    if (_authing || !enabled || locked) return;
    final t = _trust;
    if (_away) return;
    if (t != null) {
      if ((now ?? DateTime.now()).difference(t).inSeconds < 10) {
        _away = true;
        return;
      }
      _trust = null;
    }
    locked = true;
    notifyListeners();
  }

  static const trustMin = 15;
  DateTime? _trust; // vừa bấm mở trang đặt phòng lúc này
  bool _away = false; // đang ở trang đặt phòng

  /// Sắp mở trang đặt phòng trong app: lần rời này chưa khoá, về trong 15 phút thì khỏi hỏi vân tay
  void trustNext([DateTime? now]) {
    _trust = now ?? DateTime.now();
    _away = false;
  }

  /// Không mở được trang: thôi, rời app vẫn khoá ngay
  void cancelTrust() {
    if (!_away) _trust = null;
  }

  /// App hiện lại
  void back([DateTime? now]) {
    if (!_away) return;
    final late = (now ?? DateTime.now()).difference(_trust!).inMinutes >= trustMin;
    _away = false;
    _trust = null;
    if (late && enabled && !locked) {
      locked = true;
      notifyListeners();
    }
  }

  /// Màn báo thức / té ngã: hiện trên màn khoá cho tới khi đóng
  Future<T> over<T>(Future<T> Function() open) async {
    _hold++;
    notifyListeners();
    try {
      return await open();
    } finally {
      _hold--;
      notifyListeners();
    }
  }
}
