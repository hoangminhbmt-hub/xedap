import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'elevation.dart';
import 'format.dart';
import 'guard.dart';
import 'heart.dart';
import 'maintenance.dart';
import 'models.dart';
import 'off_nag.dart';
import 'places.dart';
import 'settings.dart';
import 'voice.dart';
import 'walk_filter.dart';

enum TrackState { idle, running, paused }

/// Ghi hành trình: GPS, quãng đường, tốc độ, độ cao, calo, thông báo giọng nói.
class Tracker extends ChangeNotifier {
  static final i = Tracker._();
  Tracker._();

  TrackState state = TrackState.idle;
  bool autoPaused = false;
  LatLng? current;
  final points = <TrackPoint>[];

  double distance = 0, curKmh = 0, maxKmh = 0, elevGain = 0, kcal = 0;
  int _movingMs = 0;
  DateTime? startTime;

  Position? _last;
  final _elev = LiveElevation();
  DateTime? _lastTick, _slowSince, _lastFix;
  DateTime _lastSpeedWarn = DateTime(2000);
  double _nextAnnounce = 0;
  int _nextHydrate = 0;
  StreamSubscription<Position>? _sub;
  Timer? _timer;

  int get movingSec => _movingMs ~/ 1000;
  @visibleForTesting
  set movingSecForTest(int v) => _movingMs = v * 1000;
  int get elapsedSec =>
      startTime == null ? 0 : DateTime.now().difference(startTime!).inSeconds;
  double get avgKmh => _movingMs > 0 ? distance / (_movingMs / 1000) * 3.6 : 0;
  bool get active => state != TrackState.idle;
  bool get overLimit =>
      AppSettings.i.speedAlert && curKmh > AppSettings.i.limit;

  Future<String?> ensurePermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return 'Vui lòng bật Vị trí (GPS) trên điện thoại.';
    }
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied)
      p = await Geolocator.requestPermission();
    if (p == LocationPermission.denied ||
        p == LocationPermission.deniedForever) {
      return 'Ứng dụng cần quyền truy cập vị trí để ghi hành trình. '
          'Vào Cài đặt > Ứng dụng > Hành Trình > Quyền để cấp quyền.';
    }
    return null;
  }

  Future<void> locateOnce() async {
    if (await ensurePermission() != null) return;
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      current = LatLng(p.latitude, p.longitude);
      notifyListeners();
      _maybeGeo(force: true);
    } catch (_) {}
  }

  // ---------------- Địa danh ----------------
  Place? place;
  final places = <PlaceMark>[];
  DateTime _geoAt = DateTime(2000);
  LatLng? _geoPos;
  bool _geoBusy = false;

  /// Tra địa danh khi đã đi thêm 150 m và qua 20 giây (đi bộ: 40 m và 10 giây; hoặc ngay nếu force).
  Future<void> _maybeGeo({bool force = false}) async {
    final c = current;
    if (c == null || _geoBusy) return;
    final now = DateTime.now();
    if (!force) {
      final walk = AppSettings.i.mode.isWalk;
      if (now.difference(_geoAt).inSeconds < (walk ? 10 : 20)) return;
      final g = _geoPos;
      if (g != null &&
          Geolocator.distanceBetween(
                g.latitude,
                g.longitude,
                c.latitude,
                c.longitude,
              ) <
              (walk ? 40 : 150)) {
        return;
      }
    }
    _geoBusy = true;
    _geoAt = now;
    _geoPos = c;
    // cần tên đường để chia đoạn: điện thoại không trả thì hỏi thêm Photon
    final r = await Geo.lookup(c.latitude, c.longitude, needStreet: true);
    _geoBusy = false;
    if (r == null) return;
    place = r;
    if (state != TrackState.idle) _addMark(r, c);
    notifyListeners();
  }

  void _addMark(Place r, LatLng c) {
    final prev = places.isEmpty ? null : places.last;
    if (prev != null && prev.sameAs(r)) return;
    places.add(
      PlaceMark(
        r.ward,
        r.province,
        distance / 1000,
        c.latitude,
        c.longitude,
        DateTime.now(),
        r.street,
      ),
    );
    if (prev == null) return; // điểm xuất phát: không đọc
    final level = AppSettings.i.placeVoice;
    if (r.province.isNotEmpty && r.province != prev.province && level >= 1) {
      Voice.say(
        'Chào mừng đến ${r.province}.${level >= 2 && r.ward.isNotEmpty ? ' Bạn đang vào ${r.ward}.' : ''}',
      );
    } else if (level >= 2 && r.ward.isNotEmpty && r.ward != prev.ward) {
      Voice.say('Bạn đang vào ${r.ward}.');
    }
  }

  Future<String?> start() async {
    final err = await ensurePermission();
    if (err != null) return err;
    final s = AppSettings.i;

    points.clear();
    places.clear();
    _geoAt = DateTime(2000);
    _geoPos = null;
    distance = curKmh = maxKmh = elevGain = kcal = 0;
    _movingMs = 0;
    _last = null;
    _elev.reset();
    _slowSince = null;
    autoPaused = false;
    startTime = _lastTick = DateTime.now();
    _nextAnnounce = s.announceByKm ? s.announceKm * 1000 : s.announceMin * 60.0;
    _nextWalkSay = s.walkAnnounceM.toDouble();
    _walk.reset();
    _nextHydrate = 20 * 60;
    _still.reset(DateTime.now(), 0);
    Guard.riding(true);
    hr = HrTrack();
    if (s.mode != VehicleMode.moto) Heart.i.ride(true);
    state = TrackState.running;

    if (s.keepScreenOn) WakelockPlus.enable();

    _sub = Geolocator.getPositionStream(
      locationSettings: AndroidSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 1),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Hành Trình đang ghi',
          notificationText: 'Đang theo dõi vị trí và tốc độ của bạn',
          enableWakeLock: true,
          setOngoing: true,
        ),
      ),
    ).listen(_onPos, onError: (_) {});
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());

    // Đang canh xe thì tự tắt canh trước khi đi
    var intro = '';
    final g = Guard.i;
    if (g.armingAway) g.armAway(false);
    if (g.guard && g.linked) {
      await g.setGuard(false, quiet: true);
      intro = 'Đã tắt canh xe. ';
    }

    _impactAt = null;
    _speeds.clear();
    if (s.crashOn && !s.mode.isWalk) {
      _acc = accelerometerEventStream(
        samplingPeriod: SensorInterval.gameInterval,
      ).listen(_onAcc, onError: (_) {});
    }

    Maintenance.i.flushZalo();
    if (s.mode.isWalk) {
      Voice.say('${intro}Bắt đầu đi bộ. Chúc bạn khoẻ.');
    } else {
      final maint = Maintenance.i.reminder(s.mode);
      Voice.say(
        '${intro}Bắt đầu hành trình ${s.mode.label.toLowerCase()}. ${maint}Chúc bạn thượng lộ bình an.',
      );
    }
    notifyListeners();
    return null;
  }

  // ---------------- Quên kết thúc chuyến: nhắc tắt app ----------------
  final offNag = OffNag();
  final _still = StillWatch(DateTime.now());
  bool _offShown = false;

  void _offTick(DateTime now) {
    final s = AppSettings.i;
    if (offNag.feed(now, _still.since, s.offMin)) {
      final m = now.difference(_still.since).inMinutes;
      _offShown = true;
      Guard.offNotice(
        'Bạn đã đi xong chưa?',
        state == TrackState.paused
            ? 'Chuyến đi tạm dừng $m phút rồi mà app vẫn chạy, tốn pin.'
            : 'Đã dừng $m phút mà app vẫn đang ghi, tốn pin.',
        'Lưu và tắt hẳn',
      );
      if (s.offSay && !OffNag.night(now)) Voice.say(OffNag.say);
    } else if (_offShown && !offNag.shown) {
      _offClear(); // đã đi tiếp
    }
  }

  @visibleForTesting
  void offTickForTest(DateTime now) => _offTick(now);

  void _offClear() {
    if (!_offShown) return;
    _offShown = false;
    Guard.offCancel();
  }

  // ---------------- Nhịp tim ----------------
  var hr = HrTrack();
  static int get _maxHr =>
      AppSettings.i.birthYear == 0 ? 0 : maxHrOf(AppSettings.i.birthYear);

  /// Hiện dòng nhịp tim: đã có nhịp trong chuyến này, hoặc mới bắt đầu và còn đang tìm dây
  bool get showHeart =>
      active &&
      AppSettings.i.mode != VehicleMode.moto &&
      Heart.i.paired &&
      (hr.seen || Heart.i.bpm != null || elapsedSec < 90);

  void _heartTick(DateTime now, AppSettings s) {
    if (s.mode == VehicleMode.moto) return;
    final say = hr.feed(
      now,
      movingSec,
      Heart.i.bpm,
      limit: s.hrLimit,
      meters: distance,
      walk: s.mode.isWalk,
    );
    if (say != null && s.hrWarn) Voice.say(say);
  }

  String get _sayHeart {
    final b = Heart.i.bpm;
    return AppSettings.i.hrSay && b != null ? ' Nhịp tim $b.' : '';
  }

  // ---------------- Phát hiện té ngã ----------------
  /// Tăng mỗi lần phát hiện té ngã; giao diện nghe để mở màn hình đếm ngược.
  final crash = ValueNotifier<int>(0);
  bool crashActive = false;
  StreamSubscription<AccelerometerEvent>? _acc;
  DateTime? _impactAt;
  final _speeds = <(DateTime, double)>[];

  double _recentMaxKmh() {
    final from = DateTime.now().subtract(const Duration(seconds: 8));
    var m = 0.0;
    for (final (t, v) in _speeds) {
      if (t.isAfter(from) && v > m) m = v;
    }
    return m;
  }

  void _onAcc(AccelerometerEvent e) {
    if (state != TrackState.running || _impactAt != null || crashActive) return;
    final g = sqrt(e.x * e.x + e.y * e.y + e.z * e.z) / 9.81;
    if (g >= AppSettings.i.crashG && _recentMaxKmh() >= 10) {
      _impactAt = DateTime.now();
    }
  }

  void _checkCrash(DateTime now) {
    final at = _impactAt;
    if (at == null) return;
    final dt = now.difference(at).inSeconds;
    if (dt >= 4 && curKmh < 3) {
      _impactAt = null;
      crashActive = true;
      crashIsTest = false;
      crash.value++;
    } else if (dt > 15) {
      _impactAt = null; // va mạnh nhưng vẫn chạy tiếp: ổ gà, xóc
    }
  }

  /// Thử màn hình cảnh báo té ngã (không gửi tin).
  void testCrash() {
    crashActive = true;
    crashIsTest = true;
    crash.value++;
  }

  bool crashIsTest = false;

  void pause() {
    if (state != TrackState.running) return;
    _tick();
    state = TrackState.paused;
    _still.reset(DateTime.now(), distance);
    curKmh = 0;
    Voice.say('Tạm dừng hành trình.');
    notifyListeners();
  }

  void resume() {
    if (state != TrackState.paused) return;
    state = TrackState.running;
    _still.reset(DateTime.now(), distance);
    _last = null; // tránh cộng một đoạn nhảy vị trí
    _walk.reset();
    _lastTick = DateTime.now();
    Voice.say('Tiếp tục hành trình.');
    notifyListeners();
  }

  Ride? stop({bool speak = true}) {
    if (state == TrackState.idle) return null;
    _tick();
    _sub?.cancel();
    _timer?.cancel();
    _acc?.cancel();
    _sub = null;
    _timer = null;
    _acc = null;
    _impactAt = null;
    WakelockPlus.disable();
    Heart.i.ride(false);
    Guard.riding(false);
    _offClear();
    state = TrackState.idle;
    curKmh = 0;

    final ride = Ride(
      id: startTime!.millisecondsSinceEpoch.toString(),
      mode: AppSettings.i.mode,
      start: startTime!,
      distanceM: distance,
      maxKmh: maxKmh,
      // Tính lại trên cả chuyến (làm mượt hai phía, chính xác hơn bản trực tiếp)
      elevGain: points.length > 10
          ? elevationGain(points.map((p) => p.alt))
          : elevGain,
      kcal: kcal,
      movingSec: movingSec,
      elapsedSec: elapsedSec,
      points: List.of(points),
      places: List.of(places),
      heart: hr.log(limit: AppSettings.i.hrLimit, maxHr: _maxHr),
    );
    if (distance > 0 && !ride.mode.isWalk)
      Maintenance.i.addKm(ride.mode, distance / 1000);
    if (speak && ride.mode.isWalk) {
      Voice.say(
        'Kết thúc đi bộ. Đã đi ${sayMeters(distance)}, '
        'khoảng ${stepsOf(distance)} bước. Thời gian ${sayDur(movingSec)}.',
      );
    } else if (speak) {
      Voice.say(
        'Kết thúc hành trình. Tổng quãng đường ${sayKm(distance)}. '
        'Thời gian ${sayDur(movingSec)}. Tốc độ trung bình ${sayKmh(ride.avgKmh)}. '
        'Tốc độ tối đa ${sayKmh(maxKmh)}.',
      );
    }
    notifyListeners();
    return ride;
  }

  // ---------------- Đi bộ ----------------
  // Đi chậm thì GPS nhảy vài mét quanh chỗ đứng: chỉ cộng khi thật sự đi (xem WalkFilter)
  final _walk = WalkFilter();
  double _nextWalkSay = 200;

  /// Đi bộ: cộng quãng đường qua bộ lọc (xem walk_filter.dart); trả tốc độ hiện tại
  double _walkStep(Position p, double kmh, AppSettings s) {
    final r = _walk.feed(p.latitude, p.longitude, p.accuracy, p.timestamp);
    if (r.add > 0) {
      // đã lọc rung GPS nên cộng cả lúc vừa tự tạm dừng (bước đầu tiên khi đi tiếp)
      distance += r.add;
      kcal +=
          _met(r.kmh ?? kmh, s.mode) *
          s.weight *
          (r.add / max(r.kmh ?? 4, 1) * 3.6) /
          3600;
    }
    if (r.keep) {
      points.add(
        TrackPoint(p.latitude, p.longitude, p.altitude, p.speed, p.timestamp),
      );
    }
    if (p.speed >= 0) return r.kmh == 0 ? 0 : kmh;
    return r.kmh ?? kmh;
  }

  void _tick() {
    final now = DateTime.now();
    if (state == TrackState.running && !autoPaused) {
      _movingMs += now.difference(_lastTick ?? now).inMilliseconds;
    }
    _lastTick = now;
    if (state != TrackState.idle) _offTick(now);
    if (state != TrackState.running) return;

    // Mất tín hiệu GPS quá 5 giây: coi như tốc độ bằng 0.
    if (_lastFix != null && now.difference(_lastFix!).inSeconds > 5) curKmh = 0;
    _checkCrash(now);

    final s = AppSettings.i;
    _heartTick(now, s);
    if (!s.mode.isWalk && !s.announceByKm && movingSec >= _nextAnnounce) {
      _announce();
      _nextAnnounce += s.announceMin * 60;
    }
    if (s.hydrate && movingSec >= _nextHydrate) {
      Voice.say('Đã đến lúc uống nước rồi.');
      _nextHydrate += 20 * 60;
    }
    notifyListeners();
  }

  void _announce() {
    final s = AppSettings.i;
    if (s.mode.isWalk) {
      Voice.say(
        'Đã đi ${sayMeters(distance)}. Thời gian ${sayDur(movingSec)}.$_sayHeart',
      );
      return;
    }
    var text =
        'Quãng đường ${sayKm(distance)}. Thời gian ${sayDur(movingSec)}. '
        'Tốc độ trung bình ${sayKmh(avgKmh)}.';
    if (s.mode == VehicleMode.bike)
      text += ' Đã tiêu hao ${kcal.round()} ca lo.';
    Voice.say(text + _sayHeart);
  }

  static double _met(double kmh, VehicleMode mode) {
    if (mode == VehicleMode.moto) return 2.5;
    if (mode == VehicleMode.walk) {
      // đi bộ chậm / vừa / nhanh
      if (kmh < 3.5) return 2.8;
      if (kmh < 5) return 3.5;
      if (kmh < 6.5) return 4.3;
      return 5;
    }
    if (kmh < 16) return 4;
    if (kmh < 19) return 6;
    if (kmh < 22) return 8;
    if (kmh < 25) return 10;
    if (kmh < 30) return 12;
    return 16;
  }

  void _onPos(Position p) {
    current = LatLng(p.latitude, p.longitude);
    if (state != TrackState.running || p.accuracy > 30) {
      notifyListeners();
      return;
    }
    final s = AppSettings.i;
    final now = DateTime.now();
    _lastFix = now;
    _maybeGeo(force: places.isEmpty && now.difference(_geoAt).inSeconds >= 5);

    var kmh = p.speed >= 0 ? p.speed * 3.6 : 0.0;
    final last = _last;
    if (s.mode.isWalk) {
      kmh = _walkStep(p, kmh, s);
    } else if (last != null) {
      final d = Geolocator.distanceBetween(
        last.latitude,
        last.longitude,
        p.latitude,
        p.longitude,
      );
      final dt = p.timestamp.difference(last.timestamp).inMilliseconds / 1000;
      if (p.speed < 0 && dt > 0) kmh = d / dt * 3.6;
      if (!autoPaused && kmh > 1.5 && d < 300) {
        distance += d;
        if (dt > 0 && dt < 10) kcal += _met(kmh, s.mode) * s.weight * dt / 3600;
      }
    }
    _last = p;
    _still.feed(now, p.latitude, p.longitude, distance);
    curKmh = kmh;
    _speeds.add((now, kmh));
    while (_speeds.isNotEmpty &&
        now.difference(_speeds.first.$1).inSeconds > 15) {
      _speeds.removeAt(0);
    }
    if (p.accuracy < 20 && kmh < 250 && kmh > maxKmh) maxKmh = kmh;

    if (kmh > 1.5 && !s.mode.isWalk) {
      points.add(
        TrackPoint(p.latitude, p.longitude, p.altitude, p.speed, p.timestamp),
      );
    }

    // Độ cao: làm mượt + ngưỡng 5 m để lọc nhiễu GPS (xem elevation.dart)
    _elev.add(p.altitude, accuracy: p.altitudeAccuracy);
    elevGain = _elev.gain;

    // Tự tạm dừng khi dừng đèn đỏ, tự chạy tiếp khi di chuyển.
    if (s.autoPause) {
      if (kmh < s.stopKmh) {
        _slowSince ??= now;
        if (!autoPaused && now.difference(_slowSince!).inSeconds >= 6) {
          _tick();
          autoPaused = true;
          Voice.say('Tạm dừng.');
        }
      } else {
        _slowSince = null;
        if (autoPaused) {
          _tick();
          autoPaused = false;
          Voice.say('Tiếp tục.');
        }
      }
    } else if (autoPaused) {
      autoPaused = false;
    }

    // Cảnh báo vượt tốc độ (nhắc lại sau 30 giây).
    if (s.speedAlert &&
        !s.mode.isWalk &&
        kmh > s.limit &&
        now.difference(_lastSpeedWarn).inSeconds > 30) {
      _lastSpeedWarn = now;
      Voice.say(
        'Chú ý! Bạn đang chạy ${kmh.round()} ki lô mét trên giờ, '
        'vượt mức ${s.limit.round()}.',
      );
    }

    if (s.mode.isWalk) {
      if (s.walkAnnounceM > 0 && distance >= _nextWalkSay) {
        _announce();
        while (_nextWalkSay <= distance) {
          _nextWalkSay += s.walkAnnounceM;
        }
      }
    } else if (s.announceByKm && distance >= _nextAnnounce) {
      _announce();
      _nextAnnounce += s.announceKm * 1000;
    }
    notifyListeners();
  }
}
