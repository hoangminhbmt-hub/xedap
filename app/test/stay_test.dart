import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/fc_place.dart';
import 'package:hanh_trinh/poi.dart';
import 'package:hanh_trinh/screens/trip_screen.dart';
import 'package:hanh_trinh/settings.dart';
import 'package:hanh_trinh/stay.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _el(String n, String t, double lat, double lng, [String? ph]) => {
      'lat': lat,
      'lon': lng,
      'tags': {'name': n, 'tourism': t, 'phone': ?ph},
    };

void main() {
  const lake = LatLng(11.94, 108.44);
  final now = DateTime(2026, 12, 22, 9);

  test('đọc chỗ ở: bỏ trùng, số điện thoại đầu tiên, toà nhà có center', () {
    final l = parseStays([
      _el('Sammy', 'hotel', 11.9356, 108.4328),
      _el('SAMMY', 'hotel', 11.9357, 108.4329, '+84 633 545454; 0633 1'),
      {'center': {'lat': 11.95, 'lon': 108.45}, 'tags': {'name': 'Nhà B', 'tourism': 'guest_house'}},
      {'lat': 1.0, 'lon': 2.0, 'tags': {'tourism': 'hotel'}},
    ]);
    expect(l.length, 2);
    expect(l.first.phone, '+84633545454');
    expect(l.last.typeText, 'Nhà nghỉ');
  });

  test('lọc theo khoảng cách và loại, gần nhất trước', () {
    final l = parseStays([
      _el('Xa', 'hotel', 11.98, 108.44),
      _el('Vừa', 'hotel', 11.955, 108.44),
      _el('Gần', 'hostel', 11.942, 108.44),
    ]);
    expect(nearest(l, lake, radius: 3000).map((x) => x.$1.name), ['Gần', 'Vừa']);
    expect(nearest(l, lake, radius: 5000).length, 3);
    expect(nearest(l, lake, radius: 3000, filter: StayFilter.hotel).single.$1.name, 'Vừa');
    expect(nearest(l, lake, radius: 3000, filter: StayFilter.other).single.$1.name, 'Gần');
  });

  test('đường đạp xe: km, leo dốc, phút; dữ liệu hỏng thì null', () {
    final r = parseRoute({
      'features': [
        {
          'properties': {'track-length': '3092', 'filtered ascend': '40'},
          'geometry': {'coordinates': [[108.44, 11.94, 1484.5], [108.45, 11.95, 1500]]},
        },
      ],
    })!;
    expect(r.meters, 3092);
    expect(r.points.first, const LatLng(11.94, 108.44));
    expect(r.minutes, 18); // 13,3 phút + 4 phút leo
    expect(parseRoute(null), isNull);
    expect(parseRoute({'features': []}), isNull);
  });

  test('địa điểm dọc đường: bỏ khách sạn, xếp theo thứ tự gặp', () {
    const pts = [LatLng(11.94, 108.44), LatLng(11.95, 108.44), LatLng(11.96, 108.44)];
    final l = alongRoute(const [
      Poi('Chợ', '🛒', 1, 0, 0, 2),
      Poi('Chùa', '🛕', 2, 0, 0, 1),
      Poi('KS', '🏨', 3, 0, 0, 0),
    ], pts);
    expect(l.map((x) => x.$1.name), ['Chùa', 'Chợ']);
    expect(l.first.$2, closeTo(1106, 10));
  });

  test('tên địa danh: tỉnh và thành phố trung ương, đường phố xếp sau', () {
    Map<String, dynamic> f(Map<String, dynamic> p) => {
          'properties': {'countrycode': 'VN', ...p},
          'geometry': {'coordinates': [108.4, 11.9]},
        };
    final l = parseSpots({
      'features': [
        f({'name': 'Hồ Xuân Hương', 'osm_key': 'highway', 'city': 'Hà Giang', 'state': 'Tuyên Quang'}),
        f({'name': 'Hồ Xuân Hương', 'osm_key': 'water', 'district': 'Xuân Hương', 'city': 'Đà Lạt', 'state': 'Lâm Đồng'}),
        f({'name': 'Bãi Sau', 'osm_key': 'natural', 'district': 'Vũng Tàu', 'city': 'Thành phố Hồ Chí Minh'}),
        f({'name': 'X', 'countrycode': 'LA'}),
      ],
    });
    expect(l.map((p) => p.name), [
      'Hồ Xuân Hương, Đà Lạt, Lâm Đồng',
      'Bãi Sau, Vũng Tàu, Thành phố Hồ Chí Minh',
      'Hồ Xuân Hương, Hà Giang, Tuyên Quang',
    ]);
  });

  test('link đặt phòng: tên, ngày, số người', () {
    const s = Stay('Sammy', 'hotel', 11.9, 108.4);
    final t = Trip(from: DateTime(2026, 12, 30), nights: 3, guests: 3);
    final b = bookLink(BookSite.booking, s, 'Đà Lạt', t).queryParameters;
    expect(b['ss'], 'Sammy Hotel Da Lat');
    expect((b['checkin'], b['checkout']), ('2026-12-30', '2027-01-02'));
    expect((b['group_adults'], b['no_rooms']), ('3', '2'));
    expect(bookLink(BookSite.agoda, s, 'Đà Lạt', t).queryParameters['q'],
        'Khách sạn Sammy Đà Lạt site:agoda.com');
    expect(bookLink(BookSite.traveloka, s, 'Đà Lạt', t).queryParameters['q'],
        'Khách sạn Sammy Đà Lạt site:traveloka.com');
    for (final x in [BookSite.agoda, BookSite.traveloka]) {
      final u = bookLink(x, s, 'Đà Lạt', t);
      expect((u.host, u.queryParameters['k1']), ('duckduckgo.com', '-1'), reason: 'không quảng cáo');
    }
    expect(bookQuery(const Stay('Dalat Palace Hotel', 'hotel', 0, 0), 'Đà Lạt'), 'Dalat Palace Hotel Đà Lạt');
    expect(bookQuery(const Stay('Khách sạn Đà Lạt Xanh', 'hotel', 0, 0), 'Đà Lạt'), 'Khách sạn Đà Lạt Xanh');
  });

  test('lưu lựa chọn; ngày đã qua thì về ngày mai', () async {
    SharedPreferences.setMockInitialValues({});
    final t = await Trip.load(now);
    expect((t.from, t.to), (DateTime(2026, 12, 23), DateTime(2026, 12, 24)));
    const s = Stay('Sammy', 'hotel', 11.9, 108.4, phone: '0633545454');
    t
      ..place = const FcPlace('Hồ Lắk, Đắk Lắk', 12.4, 108.18)
      ..radius = 5000
      ..nights = 2
      ..toggle(s);
    await t.save();
    final u = await Trip.load(now);
    expect((u.place!.short, u.radius, u.nights, u.saved.single.phone), ('Hồ Lắk', 5000, 2, '0633545454'));
    u.toggle(s);
    expect(u.saved, isEmpty);
    expect((await Trip.load(DateTime(2027, 1, 5))).from, DateTime(2027, 1, 6));
  });

  testWidgets('mất mạng: báo rõ, vẫn mở chỗ đã lưu và xem dự báo ở đó', (t) async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.i.load();
    final trip = Trip(from: DateTime(2030, 1, 1), place: const FcPlace('Hồ Xuân Hương, Đà Lạt', 11.94, 108.44))
      ..toggle(const Stay('Sammy', 'hotel', 11.9356, 108.4328));
    await trip.save();
    t.view.physicalSize = const Size(900, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    bool? result;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async => result = await Navigator.push<bool>(
              c, MaterialPageRoute(builder: (_) => const TripScreen())),
          child: const Text('mở'),
        ),
      ),
    ));
    await t.tap(find.text('mở'));
    await t.pumpAndSettle();
    expect(find.textContaining('Không tải được danh sách'), findsOneWidget);
    await t.tap(find.textContaining('Đã lưu ('));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Sammy'));
    await t.tap(find.text('Sammy'));
    await t.pumpAndSettle();
    expect(find.textContaining('Đường chim bay'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Xem dự báo ở đây'), 200, scrollable: find.byType(Scrollable).last);
    await t.pumpAndSettle();
    await t.tap(find.text('Xem dự báo ở đây'));
    await t.pumpAndSettle();
    expect(result, true);
    expect(AppSettings.i.fcPlace!.name, 'Sammy');
  });

  test('tên gửi sang Booking: không dấu, bỏ chữ Khách sạn / Nhà nghỉ', () {
    String q(String n, String town, [String type = 'hotel']) => bookingQuery(Stay(n, type, 0, 0), town);
    expect(q('Khách Sạn International', 'Cần Thơ'), 'International Hotel Can Tho');
    expect(q('KS. Cát tường', 'Cần Thơ'), 'Cat tuong Hotel Can Tho');
    expect(q('Nhà hàng - Khách sạn Cửu Long', 'Cần Thơ'), 'Cuu Long Hotel Can Tho');
    expect(q('Sàigòn Cần Thơ Hotel', 'Cần Thơ'), 'Saigon Can Tho Hotel');
    expect(q('Khách sạn Đà Lạt Xanh', 'Đà Lạt'), 'Da Lat Xanh Hotel');
    expect(q('Nhà nghỉ Hoàng Quân', 'Đà Lạt', 'guest_house'), 'Hoang Quan Da Lat');
    expect(q('Rosa Homestay', 'Đà Lạt', 'guest_house'), 'Rosa Homestay Da Lat');
    expect(q('Khách sạn', 'Cần Thơ'), 'Hotel Can Tho');
    expect(bookQuery(const Stay('KS. Cát tường', 'hotel', 0, 0), 'Cần Thơ'), 'Khách sạn Cát tường Cần Thơ');
  });

  test('tên thành phố: không lấy tên quận, giữ tên cũ quen thuộc', () {
    expect(townName({'district': 'Ninh Kiều', 'city': 'Cần Thơ'}), 'Cần Thơ');
    expect(townName({'district': 'Hội An', 'city': 'Đà Nẵng'}), 'Hội An');
    expect(townName({'district': 'Vũng Tàu', 'city': 'Thành phố Hồ Chí Minh'}), 'Vũng Tàu');
    expect(townName({'district': 'Bến Thành', 'city': 'Thành phố Hồ Chí Minh'}), 'Hồ Chí Minh');
    expect(townName({'city': 'Đà Lạt', 'county': 'Phường Xuân Hương - Đà Lạt', 'state': 'Lâm Đồng'}), 'Đà Lạt');
    expect(townName({'county': 'Phường Đông Gia Nghĩa', 'state': 'Lâm Đồng'}), 'Đông Gia Nghĩa');
    expect(townName({'state': 'Đắk Lắk'}), 'Đắk Lắk');
  });

  test('đọc bảng số km: thiếu hoặc hỏng thì bỏ', () {
    expect(parseRoadTable({'code': 'Ok', 'distances': [[0, 812.4, null]]}, 2), [812.4, null]);
    expect(parseRoadTable({'code': 'Ok', 'distances': [[0, 1]]}, 2), isNull);
    expect(parseRoadTable({'code': 'NoTable'}, 2), isNull);
    expect(parseRoadTable(null, 2), isNull);
  });

  testWidgets('danh sách xếp gần trước theo đúng số km đang hiện', (t) async {
    // chim bay: A < B < C; đường đi: C 0,8 < B 1,4 < A 1,5
    const a = Stay('A', 'hotel', 11.941, 108.44), b = Stay('B', 'hotel', 11.942, 108.44), c = Stay('C', 'hotel', 11.943, 108.44);
    SharedPreferences.setMockInitialValues({});
    await (Trip(from: DateTime(2030, 1, 1), place: const FcPlace('Nơi thử xếp', 11.94, 108.44))
          ..toggle(b)
          ..toggle(a)
          ..toggle(c))
        .save();
    t.view.physicalSize = const Size(900, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final real = TripScreen.askRoads;
    addTearDown(() => TripScreen.askRoads = real);
    final km = {11.941: 1500.0, 11.942: 1400.0, 11.943: 800.0};
    var calls = 0;
    TripScreen.askRoads = (_, to) async {
      await Future<void>.delayed(const Duration(seconds: 1));
      return ++calls <= 2 ? null : [for (final p in to) km[p.latitude]];
    };
    List<String> order() {
      final l = [for (final n in ['A', 'B', 'C']) (n, t.getTopLeft(find.text(n)).dy)]..sort((x, y) => x.$2.compareTo(y.$2));
      return [for (final x in l) x.$1];
    }

    await t.pumpWidget(const MaterialApp(home: TripScreen()));
    await t.pump();
    await t.pump();
    await t.tap(find.textContaining('Đã lưu ('));
    await t.pump();
    expect(order(), ['A', 'B', 'C']);
    expect(find.text('chim bay'), findsNWidgets(3));
    expect(find.textContaining('đang tính đường đi'), findsOneWidget);
    await t.pump(const Duration(seconds: 2)); // lần đầu máy chủ hỏng: vẫn chim bay
    expect(find.text('chim bay'), findsNWidgets(3));
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(seconds: 1)); // tự hỏi lại
    }
    expect(order(), ['C', 'B', 'A']);
    expect(find.text('đường đi'), findsNWidgets(3));
    expect(find.text('0,8 km'), findsOneWidget);
    expect(find.textContaining('gần nhất trước'), findsOneWidget);
  });

  test('phòng đã đặt: lưu, xếp theo ngày, tự bỏ sau ngày trả phòng', () async {
    SharedPreferences.setMockInitialValues({});
    const a = Stay('A', 'hotel', 11.9, 108.4), b = Stay('B', 'hotel', 11.8, 108.4);
    final t = Trip(from: DateTime(2026, 12, 30), nights: 2, guests: 3)..book(a);
    t.from = DateTime(2026, 12, 24);
    t
      ..book(b)
      ..book(b);
    expect(t.booked.map((x) => x.stay.name), ['B', 'A']);
    await t.save();
    expect((await Trip.load(DateTime(2026, 12, 26, 9))).booked.length, 2);
    final u = await Trip.load(DateTime(2026, 12, 27));
    expect((u.booked.single.stay.name, u.booked.single.guests), ('A', 3));
    u.unbook(a);
    expect(u.booked, isEmpty);
  });

  testWidgets('đặt phòng: mở trang, quay về thì hỏi, bấm Đã đặt thì ghim lên đầu', (t) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(900, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final opened = <Uri>[];
    var works = false;
    BookBar.fakeOpen = (u) async {
      opened.add(u);
      return works;
    };
    addTearDown(() => BookBar.fakeOpen = null);
    final trip = Trip(from: DateTime(2030, 1, 1), place: const FcPlace('Hồ Xuân Hương, Đà Lạt', 11.94, 108.44))
      ..toggle(const Stay('Sammy', 'hotel', 11.9356, 108.4328, phone: '0906473322'));
    await trip.save();
    void life(AppLifecycleState s) => t.binding.handleAppLifecycleStateChanged(s);
    Future<void> awayAndBack() async {
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        life(s);
      }
      await t.pumpAndSettle();
    }

    await t.pumpWidget(const MaterialApp(home: TripScreen()));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('Đã lưu ('));
    await t.pumpAndSettle();
    await t.tap(find.text('Sammy'));
    await t.pumpAndSettle();

    // không mở được trang: báo, không hỏi
    await t.tap(find.text('Booking'));
    await t.pumpAndSettle();
    expect(find.textContaining('Không mở được'), findsOneWidget);
    await awayAndBack();
    expect(find.textContaining('Đã đặt phòng ở'), findsNothing);

    works = true;
    await t.tap(find.text('Booking'));
    await t.pumpAndSettle();
    expect(opened.last.host, 'www.booking.com');
    expect(find.textContaining('Đã đặt phòng ở'), findsNothing, reason: 'chưa rời app');
    await awayAndBack();
    await t.tap(find.text('Chưa'));
    await t.pumpAndSettle();
    expect(find.textContaining('✓ Đã đặt'), findsNothing);
    await awayAndBack();
    expect(find.textContaining('Đã đặt phòng ở'), findsNothing, reason: 'chỉ hỏi một lần');

    await t.tap(find.text('Gọi'));
    await t.pumpAndSettle();
    expect(opened.last.scheme, 'tel');
    await awayAndBack();
    await t.tap(find.text('Đã đặt'));
    await t.pumpAndSettle();
    expect(find.textContaining('✓ Đã đặt'), findsOneWidget);

    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.text('Phòng đã đặt'), findsOneWidget);
    expect((await Trip.load(DateTime(2029))).booked.single.stay.name, 'Sammy');
    await t.tap(find.byTooltip('Bỏ dấu đã đặt'));
    await t.pumpAndSettle();
    await t.tap(find.text('Bỏ dấu'));
    await t.pumpAndSettle();
    expect(find.text('Phòng đã đặt'), findsNothing);
  });
}
