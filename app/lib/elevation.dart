/// Leo dốc từ độ cao GPS: GPS đo độ cao kém (nhiễu ±10 m), cộng thẳng sẽ ra số quá lớn.
/// Cách làm: bỏ điểm độ cao 0 (không có số liệu), làm mượt bằng trung bình trượt (~30 điểm ≈ 30 giây),
/// rồi chỉ cộng khi lên quá [step] mét so với mốc thấp gần nhất.
double elevationGain(Iterable<double> raw, {int window = 31, double step = 5}) {
  final alts = raw.where((a) => a != 0 && a.isFinite).toList();
  if (alts.length < 3) return 0;
  final half = window ~/ 2;
  var gain = 0.0;
  double? ref;
  for (var i = 0; i < alts.length; i++) {
    final from = i - half < 0 ? 0 : i - half;
    final to = i + half >= alts.length ? alts.length - 1 : i + half;
    var sum = 0.0;
    for (var k = from; k <= to; k++) {
      sum += alts[k];
    }
    final a = sum / (to - from + 1);
    final r = ref ??= a;
    if (a - r > step) {
      gain += a - r;
      ref = a;
    } else if (a < r - step) {
      ref = a;
    }
  }
  return gain;
}

/// Bản trực tiếp khi đang chạy: trung bình [window] điểm gần nhất + ngưỡng [step].
class LiveElevation {
  final int window;
  final double step;
  LiveElevation({this.window = 15, this.step = 5});
  final _buf = <double>[];
  double? _ref;
  double gain = 0;

  void reset() {
    _buf.clear();
    _ref = null;
    gain = 0;
  }

  /// [accuracy]: sai số độ cao (m) nếu máy báo; quá 20 m thì bỏ điểm.
  void add(double alt, {double accuracy = 0}) {
    if (alt == 0 || !alt.isFinite || accuracy > 20) return;
    _buf.add(alt);
    if (_buf.length > window) _buf.removeAt(0);
    if (_buf.length < 3) return;
    final a = _buf.reduce((x, y) => x + y) / _buf.length;
    final r = _ref ??= a;
    if (a - r > step) {
      gain += a - r;
      _ref = a;
    } else if (a < r - step) {
      _ref = a;
    }
  }
}
