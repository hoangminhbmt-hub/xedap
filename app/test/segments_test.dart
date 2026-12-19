import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/models.dart';
import 'package:hanh_trinh/places.dart';
import 'package:hanh_trinh/segments.dart';
import 'package:hanh_trinh/weather.dart';
import 'package:latlong2/latlong.dart' show LatLng;

/// Lộ trình chữ Z: đi Đông 4 km (Nguyễn Tất Thành), rẽ Bắc 0,8 km (Lê Duẩn), rẽ Đông 3,5 km (Y Jút)
(List<TrackPoint>, List<double>) zRoute() {
  const lat0 = 12.66, lng0 = 108.03;
  const mLat = 1 / 110574.0, mLng = 1 / 108640.0; // độ cho 1 m ở vĩ độ ~12,7
  final t0 = DateTime(2026, 12, 19, 5);
  final pts = <TrackPoint>[];
  final km = <double>[];
  var x = 0.0, y = 0.0, d = 0.0;
  void add() {
    pts.add(TrackPoint(lat0 + y * mLat, lng0 + x * mLng, 500, 4, t0.add(Duration(seconds: pts.length * 5))));
    km.add(d / 1000);
  }

  add();
  for (final (dx, dy, len) in [(1.0, 0.0, 4000.0), (0.0, 1.0, 800.0), (1.0, 0.0, 3500.0)]) {
    for (var s = 20.0; s <= len; s += 20) {
      x += dx * 20;
      y += dy * 20;
      d += 20;
      add();
    }
  }
  return (pts, km);
}

PlaceMark mark(List<TrackPoint> pts, List<double> km, double atKm, String street) {
  final i = km.indexWhere((k) => k >= atKm);
  return PlaceMark('Tân Lập', 'Đắk Lắk', km[i], pts[i].lat, pts[i].lng, pts[i].time, street);
}

void main() {
  final (pts, km) = zRoute();
  final marks = [
    mark(pts, km, 0, 'Đường Nguyễn Tất Thành'),
    mark(pts, km, 2.0, 'Lê Hồng Phong'), // tra nhầm sang đường cắt ngang
    mark(pts, km, 2.25, 'Đường Nguyễn Tất Thành'),
    mark(pts, km, 4.2, 'Lê Duẩn'), // mẫu tra sau chỗ rẽ thật (km 4,0)
    mark(pts, km, 5.05, 'Y Jút'),
  ];
  final ll = [for (final p in pts) p.latLng];

  test('chia đoạn: gộp mốc tra nhầm, ranh giới đặt đúng chỗ rẽ', () {
    final segs = routeSegments(ll, marks);
    expect(segs.map((s) => s.name), ['Nguyễn Tất Thành', 'Lê Duẩn', 'Y Jút']);
    expect(segs[0].meters / 1000, closeTo(4.0, 0.1));
    expect(segs[1].meters / 1000, closeTo(0.8, 0.1));
    expect(segs[2].meters / 1000, closeTo(3.5, 0.1));
  });

  test('chỉ ghi đoạn từ 1 km (chuyến ngắn)', () {
    final long = longSegments(routeSegments(ll, marks));
    expect(long.map((s) => s.name), ['Nguyễn Tất Thành', 'Y Jút']);
    expect(segmentText(long.first), 'Nguyễn Tất Thành · 4,0 km');
  });

  test('chuyến dài tự nâng mức (4% chuyến), tối đa 8 nhãn', () {
    final segs = [
      for (var i = 0; i < 20; i++)
        Segment('Đường $i', i * 5000.0, i * 5000.0 + (i.isEven ? 4500 : 3500), const LatLng(0, 0)),
    ];
    // tổng ~98,5 km -> mức ~3,9 km: chỉ các đoạn 4,5 km; tối đa 8
    final long = longSegments(segs);
    expect(long.length, 8);
    expect(long.every((s) => s.meters == 4500), isTrue);
  });

  test('nhãn ảnh: km đoạn dài trước, rồi tên đường xuất phát và về đích', () {
    final r = Ride(
        id: 'z', mode: VehicleMode.bike, start: pts.first.time, distanceM: 8500, maxKmh: 30,
        elevGain: 0, kcal: 200, movingSec: 1800, elapsedSec: 1800, points: pts, places: marks);
    final l = shareLabels(r);
    expect(l.map((e) => e.kind), [LabelKind.start, LabelKind.end, LabelKind.seg, LabelKind.seg]);
    expect(l[0].text, 'Nguyễn Tất Thành');
    expect(l[1].text, 'Y Jút');
  });

  test('ngược gió: gió Đông thổi tới, đi về phía Đông 7,5/8,5 km', () {
    expect(headwindShare(ll, 90), closeTo(7.5 / 8.3, 0.02));
    expect(headwindShare(ll, 270), closeTo(0, 0.01)); // gió Tây: xuôi gió
    expect(windDirText(45), 'ĐB');
    expect(windDirText(350), 'B');
    final r = Ride(
        id: 'w', mode: VehicleMode.bike, start: pts.first.time, distanceM: 8500, maxKmh: 30,
        elevGain: 0, kcal: 200, movingSec: 1800, elapsedSec: 1800, points: pts,
        weather: const Weather(
            temp: 22.4, tempMin: 22, tempMax: 23, feels: 21, rain: 0, wind: 14, gust: 25,
            humidity: 84, code: 3, windDir: 90, uv: 0, aqi: 38));
    final (temp, rest1, line2) = weatherLines(r)!;
    expect(temp, '22°');
    expect(rest1, ' cảm giác 21° · ẩm 84% · nhiều mây · không mưa');
    expect(line2, 'gió Đ 14 km/h, giật 25 · ngược gió 90% · UV 0 · AQI 38 tốt');
    // Lưu và đọc lại chuyến đi giữ nguyên thời tiết
    final back = Ride.fromJson(r.toJson());
    expect(back.weather!.aqi, 38);
    expect(back.weather!.windDir, 90);
  });

  test('nhận ra tên đường thưa (quãng > 700 m không có tên)', () {
    PlaceMark m(double km, String st) => PlaceMark('Tân Lập', 'Đắk Lắk', km, 0, 0, DateTime(2026), st);
    // giống chuyến 19/12: 4 mốc cho 12,65 km
    expect(streetsSparse([m(0, 'Phùng Chí Kiên'), m(0.3, 'Hoàng Diệu'), m(6.3, 'Trần Phú'), m(6.5, 'Phạm Hùng')], 12.65),
        isTrue);
    expect(streetsSparse([for (var k = 0.0; k <= 3.0; k += 0.4) m(k, 'Y Jút')], 3.2), isFalse);
    expect(streetsSparse([m(0, ''), m(1, '')], 2), isTrue);
  });

  test('chấm km nằm giữa khúc thẳng dài nhất, không rơi vào góc rẽ', () {
    // hình chữ L: Đông 1,2 km rồi rẽ Bắc 0,6 km (cùng một tên đường)
    final pts = <LatLng>[
      for (var m = 0.0; m <= 1200; m += 20) LatLng(12.68, 108.03 + m / 108900),
      for (var m = 20.0; m <= 600; m += 20) LatLng(12.68 + m / 110600, 108.03 + 1200 / 108900),
    ];
    final cum = cumulative(pts);
    final p = straightMid(pts, cum, 0, cum.last);
    // giữa khúc Đông (~600 m), không phải nửa quãng (900 m) hay góc rẽ (1200 m)
    expect(p.latitude, closeTo(12.68, 1e-6));
    final xM = (p.longitude - 108.03) * 108900;
    expect(xM, closeTo(600, 60));
  });
}

