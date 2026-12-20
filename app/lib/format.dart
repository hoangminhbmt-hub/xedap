// Định dạng số liệu để hiển thị và để đọc bằng giọng nói tiếng Việt.

String two(int n) => n.toString().padLeft(2, '0');

String fmtNum(double v, [int dec = 1]) =>
    v.toStringAsFixed(dec).replaceAll('.', ',');

/// 1500 -> "1.500"
String fmtThousands(num v) {
  final s = v.round().abs().toString();
  final b = StringBuffer(v < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return b.toString();
}

String fmtKm(double meters) => fmtNum(meters / 1000, 2);

/// Đi bộ: quãng đường bằng mét – 690 -> "690", 1840 -> "1.840"
String fmtMeters(double meters) => fmtThousands(meters);

/// Nhịp đi: phút cho mỗi km – 4,2 km/h -> "14:17"; đứng yên -> "–"
String fmtPace(double kmh) {
  if (kmh < 0.5) return '–';
  final s = (3600 / kmh).round();
  return s >= 3600 ? '>60' : '${s ~/ 60}:${two(s % 60)}';
}

/// Số bước ước tính (mỗi bước ~0,7 m)
int stepsOf(double meters) => (meters / 0.7).round();

String fmtDur(int s) {
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, ss = s % 60;
  return h > 0 ? '$h:${two(m)}:${two(ss)}' : '${two(m)}:${two(ss)}';
}

const _wd = [
  'Thứ Hai',
  'Thứ Ba',
  'Thứ Tư',
  'Thứ Năm',
  'Thứ Sáu',
  'Thứ Bảy',
  'Chủ Nhật',
];

String fmtDate(DateTime d) =>
    '${_wd[d.weekday - 1]}, ${two(d.day)}/${two(d.month)}/${d.year} • ${two(d.hour)}:${two(d.minute)}';

// ---- Câu nói ----

String sayNum(double v) {
  final r = (v * 10).round() / 10;
  if (r == r.roundToDouble()) return '${r.round()}';
  final i = r.truncate();
  final d = ((r - i) * 10).round().abs();
  return '$i phẩy $d';
}

String sayKm(double meters) => '${sayNum(meters / 1000)} ki lô mét';

/// Đi bộ đọc bằng mét: "650 mét", "1840 mét" (làm tròn 10 m)
String sayMeters(double m) => '${(m / 10).round() * 10} mét';

String sayKmh(double v) => '${v.round()} ki lô mét trên giờ';

String sayDur(int s) {
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, ss = s % 60;
  final parts = <String>[];
  if (h > 0) parts.add('$h giờ');
  if (m > 0) parts.add('$m phút');
  if (h == 0 && ss > 0) parts.add('$ss giây');
  return parts.isEmpty ? '0 giây' : parts.join(' ');
}
