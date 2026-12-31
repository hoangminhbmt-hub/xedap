import 'models.dart';
import 'settings.dart';

/// Những mục có thể bật / tắt trên ảnh chia sẻ. Số km và đường đi luôn có.
/// Lưu theo tên (AppSettings.shareHide) nên thêm mục mới thì mặc định là hiện.
enum ShareItem {
  heart('Nhịp tim'),
  heartColor('Màu nhịp tim'),
  names('Tên đường, km'),
  arrows('Mũi tên'),
  weather('Thời tiết'),
  date('Ngày giờ'),
  time('Thời gian đi'),
  speed('Tốc độ'),
  steps('Số bước'),
  kcal('Calo'),
  climb('Leo dốc');

  final String label;
  const ShareItem(this.label);

  String labelFor(Ride r) => this == speed && r.mode.isWalk ? 'Nhịp đi' : label;

  bool get on => !AppSettings.i.shareHide.contains(name);

  void set(bool v) => AppSettings.i.update(
    (s) => s.shareHide = [
      for (final x in s.shareHide)
        if (x != name) x,
      if (!v) name,
    ],
  );

  /// Mục này có số liệu trong chuyến [r] không (không có thì khỏi hỏi)
  bool fits(Ride r) => switch (this) {
    heart => r.heart != null,
    heartColor =>
      r.heart != null &&
          r.heart!.maxHr > 0 &&
          r.heart!.points.isNotEmpty &&
          r.heart!.points.last.m > 0,
    names => r.places.isNotEmpty,
    weather => r.weather != null,
    steps => r.mode.isWalk,
    kcal => r.mode != VehicleMode.moto,
    climb => !r.mode.isWalk,
    _ => true,
  };
}
