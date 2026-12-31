import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chores.dart';
import 'cloud.dart';
import 'error_log.dart';
import 'maintenance.dart';
import 'settings.dart';
import 'stay.dart';
import 'storage.dart';
import 'sync.dart';
import 'sync_parts.dart';
import 'tracker.dart';

/// Dùng nhiều máy: gửi ngay khi có gì đổi, nhận khi mở app và mỗi phút lúc app
/// đang mở. Chưa đăng nhập thì không làm gì cả
class Link with WidgetsBindingObserver {
  Link._();
  static final _me = Link._();
  static Cloud cloud = Cloud(); // bài kiểm thử thay bằng bản giả
  static Sync? _sync;
  static Chores? _chores;
  static Timer? _soon, _tick;
  static bool _again = false, _here = true, _out = true;
  static Future<void>? _running;

  /// Đổi số thì màn hình vẽ lại
  static final view = ValueNotifier(0);
  static DateTime? last; // lần cập nhật xong gần nhất
  static CloudFail? fail;
  static bool get on => cloud.signedIn;
  static int get waiting => _sync?.waiting ?? 0;

  /// Việc của xe vừa bấm Xong bên Nhắc việc, chờ hỏi đếm lại km
  static List<MaintItem> get asking => on ? _chores?.asking ?? [] : [];

  static Future<void> notYet(MaintItem i) async {
    await _chores?.notYet(i);
    unawaited(now());
  }

  static void askLater(MaintItem i) => _chores?.later.add(Chores.idOf(i));

  /// Máy chủ hủy phiên (không phải người dùng tự đăng xuất)
  static bool get needLogin => !on && _sync?.uid != null && !_out;

  /// Gọi sau khi đã đọc xong Cài đặt và Bảo dưỡng
  static Future<void> start() async {
    if (!cloud.ready || _sync != null) return;
    try {
      _out =
          (await SharedPreferences.getInstance()).getBool('sync.out') ?? true;
      await Trip.load();
      final s = Sync([
        RidePart(),
        PlacePart(),
        StayPart(),
        await MaintPart.open(),
      ]);
      await s.load(
        broken: Maintenance.i.broken || Trip.broken || AppSettings.placesBroken,
      );
      final c = Chores();
      await c.load();
      _chores = c;
      _sync = s;
      await cloud.load();
    } catch (e, st) {
      ErrorLog.add('mở phần dùng nhiều máy lỗi', e, st);
      return;
    }
    WidgetsBinding.instance.addObserver(_me);
    for (final l in _sources) {
      l.addListener(_changed);
    }
    if (on) {
      _watch();
      unawaited(now());
    }
    view.value++;
  }

  static List<Listenable> get _sources => [
    RideStore.changes,
    Trip.changes,
    Maintenance.i,
    AppSettings.i,
  ];

  /// Chỉ dùng trong bài kiểm thử
  static void stop() {
    _soon?.cancel();
    _tick?.cancel();
    WidgetsBinding.instance.removeObserver(_me);
    for (final l in _sources) {
      l.removeListener(_changed);
    }
    _sync = null;
    _chores = null;
    last = null;
    fail = null;
  }

  static void _watch() {
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      // đang ghi chuyến thì để dành pin và mạng cho GPS, bản đồ
      if (_here && !Tracker.i.active) now();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _here = true;
      if (!Tracker.i.active) now();
    } else if (s == AppLifecycleState.paused) {
      _here = false;
      _chores?.later.clear();
      if (_soon?.isActive ?? false) flush(); // gửi nốt trước khi rời app
    }
  }

  static void _changed() {
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 2), flush);
  }

  /// Ghi nhận thay đổi trên máy, có gì mới thì gửi
  static Future<void> flush() async {
    _soon?.cancel();
    final s = _sync;
    if (s == null) return;
    if (_running != null) {
      _again = true;
      return _running;
    }
    try {
      await s.track();
    } catch (e, st) {
      ErrorLog.add('ghi nhận thay đổi lỗi', e, st);
    }
    if (on && s.waiting > 0) await now();
  }

  /// Ném [CloudError] nếu không đăng nhập được
  static Future<void> signIn(String email, String password) async {
    await cloud.signIn(email, password);
    await _running; // lần chạy dở của phiên cũ
    await _sync!.join(cloud.uid!);
    await _setOut(false);
    fail = null;
    _watch();
    await now();
  }

  /// Dữ liệu trên máy vẫn giữ nguyên
  static Future<void> signOut() async {
    _tick?.cancel();
    await _setOut(true);
    await cloud.signOut();
    last = null;
    fail = null;
    view.value++;
  }

  static Future<void> _setOut(bool v) async {
    _out = v;
    await (await SharedPreferences.getInstance()).setBool('sync.out', v);
  }

  static Future<void> now() {
    if (!on || _sync == null) return Future.value();
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = _loop().whenComplete(() {
      _running = null;
      view.value++;
    });
  }

  static Future<void> _loop() async {
    do {
      _again = false;
      final uid = cloud.uid;
      bool mine() => cloud.uid == uid;
      try {
        // hỏi việc của xe trước, xét sau khi km và RESET của các máy đã khớp
        final chores = _chores!;
        List<NetRow>? got;
        CloudError? bad;
        try {
          got = await chores.pull(cloud, uid!);
        } on CloudError catch (e) {
          bad = e; // phần kia vẫn đồng bộ bình thường
        }
        await _sync!.run(cloud, mine: mine);
        if (!mine()) return;
        if (got != null) await chores.settle(cloud, got, mine: mine);
        if (!mine()) return;
        if (bad != null) throw bad;
        fail = null;
        last = DateTime.now();
      } on CloudError catch (e) {
        fail = e.why;
      } catch (e, st) {
        fail = CloudFail.net;
        ErrorLog.add('dùng nhiều máy lỗi', e, st);
      }
    } while (_again && fail == null && on);
  }
}
