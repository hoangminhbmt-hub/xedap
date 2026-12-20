import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/format.dart';
import 'package:hanh_trinh/models.dart';
import 'package:hanh_trinh/places.dart';
import 'package:hanh_trinh/segments.dart';
import 'package:hanh_trinh/walk_filter.dart';
import 'package:latlong2/latlong.dart' show LatLng;

const lat0 = 12.66, lng0 = 108.03;
const mLat = 1 / 110574.0, mLng = 1 / 108640.0; // độ cho 1 m ở Buôn Ma Thuột

/// Đi bộ hình chữ L: Đông 400 m (Lê Duẩn), Bắc 30 m (hẻm – quá ngắn), Bắc tiếp 250 m (Phan Bội Châu)
(List<TrackPoint>, List<double>) lRoute() {
  final t0 = DateTime(2026, 12, 21, 5);
  final pts = <TrackPoint>[];
  final km = <double>[];
  var x = 0.0, y = 0.0, d = 0.0;
  void add() {
    pts.add(TrackPoint(lat0 + y * mLat, lng0 + x * mLng, 500, 1.2, t0.add(Duration(seconds: pts.length * 4))));
    km.add(d / 1000);
  }

  add();
  for (final (dx, dy, len) in [(1.0, 0.0, 400.0), (0.0, 1.0, 280.0)]) {
    for (var s = 5.0; s <= len; s += 5) {
      x += dx * 5;
      y += dy * 5;
      d += 5;
      add();
    }
  }
  return (pts, km);
}

PlaceMark mark(List<TrackPoint> pts, List<double> km, double atM, String street) {
  final i = km.indexWhere((k) => k * 1000 >= atM);
  return PlaceMark('Tân Lợi', 'Đắk Lắk', km[i], pts[i].lat, pts[i].lng, pts[i].time, street);
}

void main() {
  group('lọc GPS đi bộ', () {
    final t0 = DateTime(2026, 12, 21, 5);
    test('đứng yên 5 phút, GPS rung ±6 m: không cộng mét nào', () {
      final f = WalkFilter();
      final rnd = Random(1);
      var total = 0.0;
      for (var i = 0; i < 300; i++) {
        final r = f.feed(lat0 + (rnd.nextDouble() - 0.5) * 12 * mLat,
            lng0 + (rnd.nextDouble() - 0.5) * 12 * mLng, 6, t0.add(Duration(seconds: i)));
        total += r.add;
      }
      expect(total, lessThan(10));
    });

    test('đi thẳng 500 m (có rung ±3 m): đo ra 470–530 m', () {
      final f = WalkFilter();
      final rnd = Random(2);
      var total = 0.0;
      for (var i = 0; i <= 400; i++) {
        final x = i * 1.25; // 4,5 km/h
        final r = f.feed(lat0 + (rnd.nextDouble() - 0.5) * 6 * mLat,
            lng0 + (x + (rnd.nextDouble() - 0.5) * 6) * mLng, 5, t0.add(Duration(seconds: i)));
        total += r.add;
      }
      expect(total, inInclusiveRange(470, 530));
    });

    test('GPS nhảy xa 200 m trong 2 giây: không cộng', () {
      final f = WalkFilter();
      f.feed(lat0, lng0, 5, t0);
      final r = f.feed(lat0, lng0 + 200 * mLng, 5, t0.add(const Duration(seconds: 2)));
      expect(r.add, 0);
    });

    test('sai số GPS lớn (40 m): bỏ điểm', () {
      final f = WalkFilter();
      expect(f.feed(lat0, lng0, 40, t0).keep, isFalse);
    });
  });

  group('đoạn đường tính bằng mét', () {
    final (pts, km) = lRoute();
    final ll = [for (final p in pts) p.latLng];
    final marks = [
      mark(pts, km, 0, 'Đường Lê Duẩn'),
      mark(pts, km, 405, 'Hẻm 12 Lê Duẩn'), // chỉ 30 m: gộp vào đoạn bên cạnh
      mark(pts, km, 435, 'Phan Bội Châu'),
    ];

    test('đoạn dưới 50 m được gộp, số mét đúng', () {
      final segs = routeSegments(ll, marks, walk: true);
      expect(segs.map((s) => s.name), ['Lê Duẩn', 'Phan Bội Châu']);
      expect(segs[0].meters, closeTo(400, 25));
      expect(segs[1].meters, closeTo(280, 25));
      expect(segs.last.endM, closeTo(680, 1));
      expect(segmentText(segs[0], walk: true), matches(RegExp(r'^Lê Duẩn · \d{3} m$')));
    });

    test('đoạn đang đi: tên đường và số mét từ chỗ rẽ vào', () {
      final live = liveSegment(marks, 600);
      expect(live!.$1, 'Phan Bội Châu');
      expect(live.$2, closeTo(165, 1));
      expect(liveSegment(marks.take(1).toList(), 120)!.$2, 120);
      expect(liveSegment([], 50), isNull);
    });

    test('thời gian đi một đoạn', () {
      final segs = routeSegments(ll, marks, walk: true);
      final sec = segmentSeconds(pts, cumulative(ll), segs[0]);
      expect(sec, closeTo(400 / 5 * 4, 12)); // 5 m mỗi 4 giây
    });

    test('nhãn ảnh chia sẻ ghi mét', () {
      final r = Ride(
        id: '1',
        mode: VehicleMode.walk,
        start: pts.first.time,
        distanceM: 680,
        maxKmh: 5,
        elevGain: 0,
        kcal: 30,
        movingSec: 544,
        elapsedSec: 600,
        points: pts,
        places: marks,
      );
      final segLabels = shareLabels(r).where((l) => l.text.contains(' · ')).map((l) => l.text);
      expect(segLabels, isNotEmpty);
      expect(segLabels.every((t) => t.endsWith(' m')), isTrue);
    });
  });

  test('định dạng: mét, nhịp đi, câu đọc', () {
    expect(fmtMeters(690), '690');
    expect(fmtMeters(1840), '1.840');
    expect(fmtPace(4.2), '14:17');
    expect(fmtPace(0), '–');
    expect(sayMeters(604), '600 mét');
    expect(sayMeters(1838), '1840 mét');
    expect(stepsOf(700), 1000);
    expect(modesShown, [VehicleMode.walk, VehicleMode.bike, VehicleMode.moto]);
    expect(VehicleMode.values.indexOf(VehicleMode.walk), 2); // lịch sử cũ giữ nguyên số 0, 1
  });

  test('dùng LatLng', () => expect(const LatLng(1, 2).latitude, 1));
}
