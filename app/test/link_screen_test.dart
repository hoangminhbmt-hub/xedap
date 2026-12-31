import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/cloud.dart';
import 'package:hanh_trinh/link.dart';
import 'package:hanh_trinh/maintenance.dart';
import 'package:hanh_trinh/models.dart';
import 'package:hanh_trinh/screens/history_screen.dart';
import 'package:hanh_trinh/screens/link_screen.dart';
import 'package:hanh_trinh/screens/settings_screen.dart';
import 'package:hanh_trinh/screens/summary_screen.dart';
import 'package:hanh_trinh/settings.dart';
import 'package:hanh_trinh/sharing.dart';
import 'package:hanh_trinh/storage.dart';
import 'package:hanh_trinh/sync.dart';
import 'package:hanh_trinh/widgets.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Mem implements Safe {
  String? v;
  @override
  Future<String?> read() async => v;
  @override
  Future<void> write(String? x) async => v = x;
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
  CloudFail? broken;
  final sent = <NetRow>[];
  List<NetRow> rows = [];
  @override
  bool get signedIn => inside;
  @override
  String? get uid => inside ? 'u' : null;
  @override
  String? get email => inside ? 'ten@email.com' : null;
  @override
  Future<void> signIn(String email, String password) async {
    if (password != 'dung') throw const CloudError(CloudFail.login);
    inside = true;
  }

  @override
  Future<void> signOut() async => inside = false;
  @override
  Future<List<NetRow>> pull(int after, int limit) async {
    if (broken == CloudFail.login) inside = false;
    if (broken != null) throw CloudError(broken!);
    return rows.where((r) => r.rev > after).toList();
  }

  @override
  Future<void> push(List<NetRow> r) async => sent.addAll(r);
  @override
  Future<List<NetRow>> pullChores(int after, int limit) async => [];
  @override
  Future<void> pushChores(List<NetRow> r) async {}
}

Ride _ride(String id) => Ride.fromJson(
  jsonDecode(jsonEncode(Sharing.demoRide(weight: 60).toJson()..['id'] = id))
      as Map<String, dynamic>,
);

void main() {
  for (final scale in [1.0, 1.3, 1.5]) {
    testWidgets('dùng nhiều máy, chữ ${(scale * 100).round()}%', (t) async {
      t.view.physicalSize = const Size(320, 693);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      final root = Directory.systemTemp.createTempSync('ht_link');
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
      });
      SharedPreferences.setMockInitialValues({});
      final xa = base64Encode(
        gzip.encode(utf8.encode(jsonEncode(_ride('xa').toJson()))),
      );
      f.rows = [
        NetRow('r:xa', {'z': xa}, 5, 1),
      ];

      Future<void> wait([int n = 10]) async {
        for (var i = 0; i < n; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
          await t.pump(const Duration(milliseconds: 250));
        }
        expect(t.takeException(), isNull);
      }

      // đọc ghi file thật nên chờ tới khi xong, không đoán thời gian
      Future<void> until(bool Function() ok) async {
        for (var i = 0; i < 400 && !ok(); i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 3)),
          );
          await t.pump(const Duration(milliseconds: 20));
        }
        await wait(3);
        expect(ok(), true);
      }

      final out = Platform.environment['SCAN_OUT'];
      Future<void> snap(String n) async {
        if (out == null) return;
        final b = t.renderObject<RenderRepaintBoundary>(
          find.byKey(const Key('all')),
        );
        await t.runAsync(() async {
          final i = await b.toImage(pixelRatio: 1.3);
          final d = await i.toByteData(format: ui.ImageByteFormat.png);
          File('$out/ht-$n-${(scale * 100).round()}.png')
              .writeAsBytesSync(d!.buffer.asUint8List());
        });
      }

      // phông thật, vì phông giả của bộ kiểm thử quá rộng so với màn hình nhỏ
      await t.runAsync(() async {
        const d = 'C:/dev/flutter/bin/cache/artifacts/material_fonts';
        for (final (k, n) in const [
          ('Roboto', 'roboto-regular.ttf'),
          ('MaterialIcons', 'materialicons-regular.otf'),
        ]) {
          final b = File('$d/$n').readAsBytesSync();
          await (FontLoader(
            k,
          )..addFont(Future.value(b.buffer.asByteData()))).load();
        }
        await AppSettings.i.load();
        await Maintenance.i.load();
        await RideStore.save(_ride('day'));
        await Link.start();
      });
      final nav = GlobalKey<NavigatorState>();
      await t.pumpWidget(
        RepaintBoundary(
          key: const Key('all'),
          child: MaterialApp(
            navigatorKey: nav,
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              brightness: Brightness.dark,
              scaffoldBackgroundColor: kBg,
              colorScheme: const ColorScheme.dark(
                primary: kAccent,
                onPrimary: Colors.black,
                surface: kPanel,
                error: kDanger,
              ),
              appBarTheme: const AppBarTheme(backgroundColor: kBg),
            ),
            home: const SettingsScreen(),
          ),
        ),
      );
      await wait();
      expect(find.text('Chưa bật'), findsOneWidget);
      await snap('1');
      await t.tap(find.text('Chuyến đi chung các máy'));
      await wait();
      await t.tap(find.text('Đăng nhập'));
      await wait();
      expect(find.textContaining('điền đủ'), findsOneWidget);
      await t.enterText(find.byType(TextField).first, 'ten@email.com');
      await t.enterText(find.byType(TextField).last, 'sai');
      await t.tap(find.text('Đăng nhập'));
      await wait();
      expect(find.text('Sai email hoặc mật khẩu.'), findsOneWidget);
      await snap('2');
      await t.enterText(find.byType(TextField).last, 'dung');
      await t.tap(find.text('Đăng nhập'));
      await until(() => Link.last != null && f.sent.isNotEmpty);
      expect(find.textContaining('Đã cập nhật lúc'), findsOneWidget);
      expect(f.sent.map((r) => r.id), contains('r:day'));
      expect(f.sent.map((r) => r.id), isNot(contains('r:xa')));
      await snap('3');

      f.broken = CloudFail.setup;
      await t.tap(find.text('Cập nhật ngay'));
      await until(() => Link.fail == CloudFail.setup);
      expect(find.textContaining('file SQL'), findsOneWidget);
      f.broken = null;
      await t.tap(find.text('Cập nhật ngay'));
      await until(() => Link.fail == null);
      await t.tap(find.byType(BackButton));
      await wait();
      expect(find.text('Đang bật'), findsOneWidget);

      // chuyến máy kia hiện trong Lịch sử
      final all = (await t.runAsync(RideStore.all))!;
      expect(all.map((r) => r.id).toSet(), {'xa', 'day'});
      nav.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const HistoryScreen()),
      );
      await wait();
      nav.currentState!.pop();
      await wait();

      // máy kia xóa: mất ở máy này trong vòng một phút
      f.rows = [const NetRow('r:xa', null, 9, 2)];
      await t.pump(const Duration(seconds: 61));
      await until(() => !File('${root.path}/rides/xa.json').existsSync());
      expect((await t.runAsync(RideStore.all))!.single.id, 'day');

      // xóa ở máy này: báo rõ là mất trên mọi máy, rồi gửi đi
      f.sent.clear();
      nav.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => SummaryScreen(_ride('day'))),
      );
      await wait();
      await t.tap(find.byIcon(Icons.delete_outline).first);
      await wait();
      expect(find.textContaining('trên mọi máy'), findsOneWidget);
      await t.tap(find.text('Xóa'));
      await until(() => f.sent.any((r) => r.id == 'r:day' && r.data == null));
      final gone = f.sent.where((r) => r.id == 'r:day');
      expect(gone.last.data, isNull);

      // phiên bị hủy: báo cần đăng nhập lại
      f.broken = CloudFail.login;
      await t.pump(const Duration(seconds: 61));
      await until(() => Link.needLogin);
      expect(Link.needLogin, true);
      expect(find.text('Cần đăng nhập lại'), findsOneWidget);
      f.broken = null;
      await t.runAsync(() => Link.signIn('a', 'dung'));
      expect(linkState(), 'Đang bật');
      await t.runAsync(Link.signOut);
      expect(linkState(), 'Chưa bật');
      Link.stop();
      await t.pumpWidget(const SizedBox());
      await wait(3);
      await t.pump(const Duration(minutes: 3));
    });
  }
}
