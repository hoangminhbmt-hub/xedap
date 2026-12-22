import 'dart:math';

/// Nhắc tắt app khi quên kết thúc chuyến. Chỉ là phép tính nên thử được.
/// Phần quên tắt kết nối xe nằm ở OffReminder.kt (chạy cả khi đã vuốt bỏ app).
class OffNag {
  static const most = 3;
  static const say =
      'Ứng dụng Hành Trình vẫn đang chạy. Nếu không dùng nữa, bạn tắt đi cho đỡ tốn pin nhé.';

  DateTime? _since;
  int _said = 0;
  bool _keep = false;

  /// Đã nhắc trong lần dừng này (đi tiếp thì gỡ thông báo)
  bool get shown => _said > 0;

  /// Bấm "Để chạy tiếp": thôi nhắc cho tới lần dừng sau
  void keepOn() => _keep = true;

  /// [since] = lúc bắt đầu đứng yên; đổi nghĩa là đã đi tiếp. Trả về true khi cần nhắc.
  bool feed(DateTime now, DateTime since, int minutes) {
    if (since != _since) {
      _since = since;
      _said = 0;
      _keep = false;
    }
    if (minutes <= 0 || _keep || _said >= most) return false;
    final n = now.difference(since).inSeconds ~/ (minutes * 60);
    if (n <= _said) return false;
    _said = max(_said + 1, n);
    return true;
  }

  /// 21 giờ đến 4 giờ: chỉ hiện thông báo, không đọc to
  static bool night(DateTime t) => t.hour >= 21 || t.hour < 4;
}

/// Đã đứng yên từ lúc nào. Rời chỗ quá 80 m, hoặc đi vòng quanh đủ 150 m, là đang đi.
class StillWatch {
  DateTime since;
  (double, double)? _at;
  double _dist = 0;
  StillWatch(this.since);

  void reset(DateTime now, double distance) {
    since = now;
    _at = null;
    _dist = distance;
  }

  void feed(DateTime now, double lat, double lng, double distance) {
    final a = _at;
    if (a == null) {
      _at = (lat, lng);
      return;
    }
    final dy = (lat - a.$1) * 111000;
    final dx = (lng - a.$2) * 111000 * cos(lat * pi / 180);
    if (sqrt(dx * dx + dy * dy) > 80 || distance - _dist > 150) {
      since = now;
      _at = (lat, lng);
      _dist = distance;
    }
  }
}
