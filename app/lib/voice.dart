import 'package:flutter_tts/flutter_tts.dart';

import 'settings.dart';

/// Đọc thông báo tiếng Việt. Âm thanh tự phát qua tai nghe Bluetooth đang kết nối.
class Voice {
  static final _tts = FlutterTts();
  static bool _ready = false;

  static Future<void> init() async {
    if (_ready) return;
    try {
      await _tts.setLanguage('vi-VN');
      await _tts.setSpeechRate(AppSettings.i.voiceRate);
      await _tts.setVolume(1.0);
      await _tts.setQueueMode(1); // xếp hàng, không cắt ngang câu đang đọc
    } catch (_) {}
    _ready = true;
  }

  static Future<void> say(String text, {bool force = false}) async {
    if (!force && !AppSettings.i.voice) return;
    await init();
    try {
      await _tts.setSpeechRate(AppSettings.i.voiceRate);
      await _tts.speak(text);
    } catch (_) {}
  }

  static Future<bool> hasVietnamese() async {
    try {
      final r = await _tts.isLanguageAvailable('vi-VN');
      return r == true || r == 1;
    } catch (_) {
      return false;
    }
  }
}
