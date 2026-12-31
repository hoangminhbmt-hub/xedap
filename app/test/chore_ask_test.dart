import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/app_lock.dart';
import 'package:hanh_trinh/chores.dart';
import 'package:hanh_trinh/cloud.dart';
import 'package:hanh_trinh/link.dart';
import 'package:hanh_trinh/main.dart' show Home;
import 'package:hanh_trinh/maintenance.dart';
import 'package:hanh_trinh/models.dart';
import 'package:hanh_trinh/places.dart';
import 'package:hanh_trinh/settings.dart';
import 'package:hanh_trinh/sync.dart';
import 'package:hanh_trinh/tracker.dart';
import 'package:hanh_trinh/widgets.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Mem implements Safe {
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String? x) async {}
}

class _Paths extends PathProviderPlatform {
  final String dir;
  _Paths(this.dir);
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
  @override
  Future<String?> getApplicationCachePath() async => dir;
}

class _Fake extends Cloud {
  _Fake() : super(url: 'x', anon: 'x', safe: _Mem());
  bool inside = false;
  List<NetRow> chores = [];
  final sent = <NetRow>[];
  @override
  bool get signedIn => inside;
  @override
  String? get uid => inside ? 'u' : null;
  @override
  Future<void> signIn(String email, String password) async => inside = true;
  @override
  Future<List<NetRow>> pull(int after, int limit) async => [];
  @override
  Future<void> push(List<NetRow> r) async {}
  @override
  Future<List<NetRow>> pullChores(int after, int limit) async =>
      chores.where((r) => r.rev > after).toList();
  @override
  Future<void> pushChores(List<NetRow> r) async => sent.addAll(r);
}

/// Bấm Xong bên Nhắc việc rồi mở Hành Trình: thẻ hỏi trên màn chính thật
void main() {
  for (final scale in [1.0, 1.3, 1.5]) {
    testWidgets('thẻ hỏi đếm lại km, chữ ${(scale * 100).round()}%', (t) async {
      final m = t.binding.defaultBinaryMessenger;
      for (final c in [
        'xedap/guard',
        'xedap/heart',
        'xedap/heart/events',
        'xedap/guard/events',
      ]) {
        m.setMockMethodCallHandler(MethodChannel(c), (_) async => null);
      }
      m.setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (_) async => null,
      );
      m.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/geolocator'),
        (_) async => false, // tắt định vị
      );
      t.view.physicalSize = const Size(320 * 3, 693 * 3);
      t.view.devicePixelRatio = 3;
      t.view.padding = const FakeViewPadding(top: 43 * 3, bottom: 14 * 3);
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      final root = Directory.systemTemp.createTempSync('ht_ask');
      addTearDown(() {
        try {
          root.deleteSync(recursive: true);
        } on FileSystemException {
          // bộ nhớ đệm bản đồ còn giữ file (Windows): để hệ thống tự dọn
        }
      });
      PathProviderPlatform.instance = _Paths(root.path);
      final f = _Fake();
      Link.cloud = f;
      addTearDown(() {
        Link.stop();
        Link.cloud = Cloud();
        Tracker.i.state = TrackState.idle;
        AppLock.i
          ..enabled = false
          ..locked = false;
      });
      SharedPreferences.setMockInitialValues({'mode': VehicleMode.bike.index});
      await AppSettings.i.load();
      Tracker.i.place = const Place(
        'Phùng Chí Kiên',
        'Buôn Ma Thuột',
        'Đắk Lắk',
      );
      await t.runAsync(() async {
        const d = 'C:/dev/flutter/bin/cache/artifacts/material_fonts';
        for (final (k, l) in const [
          (
            'Roboto',
            ['roboto-regular.ttf', 'roboto-bold.ttf', 'roboto-black.ttf'],
          ),
          ('MaterialIcons', ['materialicons-regular.otf']),
        ]) {
          final x = FontLoader(k);
          for (final n in l) {
            x.addFont(
              Future.value(
                ByteData.sublistView(File('$d/$n').readAsBytesSync()),
              ),
            );
          }
          await x.load();
        }
      });
      Maintenance.i.items = Maintenance.defaults();
      MaintItem of(String n) => Maintenance.i
          .of(VehicleMode.bike)
          .firstWhere((i) => i.name.startsWith(n));
      final sen = of('Tra dầu'), phanh = of('Kiểm tra phanh');
      sen.km = 203;
      phanh.km = 510;

      final nav = GlobalKey<NavigatorState>();
      await t.pumpWidget(
        RepaintBoundary(
          key: const Key('all'),
          child: MaterialApp(
            navigatorKey: nav,
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              useMaterial3: true,
              brightness: Brightness.dark,
              fontFamily: 'Roboto',
              scaffoldBackgroundColor: kBg,
              colorScheme: const ColorScheme.dark(
                primary: kAccent,
                onPrimary: Colors.black,
                secondary: kStart,
                surface: kPanel,
                error: kDanger,
              ),
            ),
            home: const Home(),
          ),
        ),
      );
      Future<void> wait() async {
        for (var i = 0; i < 8; i++) {
          // đọc ghi file thật cần giờ thật
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)),
          );
          await t.pump(const Duration(milliseconds: 150));
        }
        expect(t.takeException(), isNull);
      }

      Future<void> snap(String n) async {
        final out = Platform.environment['SCAN_OUT'];
        if (out == null) return;
        await t.runAsync(() async {
          final i = await t
              .renderObject<RenderRepaintBoundary>(find.byKey(const Key('all')))
              .toImage(pixelRatio: 1.5);
          final d = await i.toByteData(format: ui.ImageByteFormat.png);
          File('$out/$n-${(scale * 100).round()}.png')
              .writeAsBytesSync(d!.buffer.asUint8List());
        });
      }

      // như khi app quay lại: đồng bộ rồi mới hỏi
      Future<void> sync() async {
        await t.runAsync(Link.now);
        await wait();
      }

      final q1 = find.text('Đã tra dầu sên xong?'),
          q2 = find.text('Đã kiểm tra phanh xong?');
      await t.runAsync(Link.start);
      await wait();
      expect(f.sent, isEmpty, reason: 'chưa đăng nhập thì không gửi gì');
      await t.runAsync(() => Link.signIn('a', 'b'));
      await wait();
      expect(f.sent.length, 2);
      expect(q1, findsNothing);

      // đang khóa thì chưa hỏi
      AppLock.i
        ..enabled = true
        ..locked = true;
      f.chores = [NetRow(Chores.idOf(sen), null, 9, 1)];
      await sync();
      expect(q1, findsNothing);
      // đang đạp cũng chưa hỏi
      Tracker.i.state = TrackState.running;
      await AppLock.i.set(enabled: false);
      await wait();
      expect(q1, findsNothing);
      // đang xem màn khác cũng chờ
      Tracker.i.state = TrackState.idle;
      nav.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      );
      await wait();
      await sync();
      expect(q1, findsNothing);
      nav.currentState!.pop();
      await wait();
      await sync();
      expect(q1.hitTestable(), findsOneWidget);
      expect(find.text('Xe đạp').hitTestable(), findsOneWidget);
      expect(find.text('Đếm lại từ 0').hitTestable(), findsOneWidget);
      expect(find.text('Chưa làm').hitTestable(), findsOneWidget);
      await snap('the-hoi');

      // chạm ra ngoài không mất; nút Back: thôi, lần mở app sau hỏi lại
      await t.tapAt(const Offset(160, 60));
      await wait();
      expect(q1, findsOneWidget);
      await t.binding.handlePopRoute();
      await wait();
      expect(q1, findsNothing);
      await sync();
      expect(q1, findsNothing);
      await snap('nhan-den-han');
      // nhãn "Đến hạn" không chui dưới nút SOS
      expect(
        t.getRect(find.text('🔧 Đến hạn: tra dầu sên +1')).right,
        lessThan(t.getRect(find.text('SOS')).left - 8),
      );
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await wait();
      expect(q1, findsOneWidget);

      // chưa làm: gửi lại đúng dòng đó
      f.sent.clear();
      await t.tap(find.text('Chưa làm'));
      await wait();
      expect(q1, findsNothing);
      expect(find.text('Việc sẽ hiện lại bên Nhắc việc.'), findsOneWidget);
      expect(f.sent.single.id, Chores.idOf(sen));
      expect(f.sent.single.data!['km'], 203);
      expect(sen.km, 203);

      // Xong cả hai việc: hỏi lần lượt
      final t2 = DateTime.now().millisecondsSinceEpoch + 5000;
      f.chores = [
        NetRow(Chores.idOf(sen), null, t2, 2),
        NetRow(Chores.idOf(phanh), null, t2, 3),
      ];
      await sync();
      expect(q1, findsOneWidget);
      expect(q2, findsNothing);
      await t.tap(find.text('Đếm lại từ 0'));
      await wait();
      expect((sen.km, sen.lastRunKm), (0, 203));
      expect(q1, findsNothing);
      expect(q2, findsOneWidget);

      // điện thoại kia trả lời trước: thẻ tự đóng
      await Maintenance.i.reset(phanh);
      await wait();
      expect(q2, findsNothing);
      expect(Link.asking, isEmpty);
      await snap('sau-khi-dem-lai');

      Link.stop();
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 1));
    });
  }
}
