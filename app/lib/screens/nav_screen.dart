import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../nav.dart';
import '../settings.dart';
import '../tracker.dart';
import '../voice.dart';
import '../widgets.dart';

const _dim = TextStyle(fontSize: 14, color: Colors.white60);
const _big = TextStyle(fontSize: 17, fontWeight: FontWeight.w700);

IconData vehicleIcon(Vehicle v) => switch (v) {
  Vehicle.car => Icons.directions_car,
  Vehicle.moto => Icons.two_wheeler,
  Vehicle.bike => Icons.directions_bike,
  Vehicle.walk => Icons.directions_walk,
};

IconData _turnIcon(Turn? t) => switch (t?.cmd) {
  null => Icons.flag,
  2 => Icons.turn_left,
  3 || 8 || 17 => Icons.turn_slight_left,
  4 => Icons.turn_sharp_left,
  5 => Icons.turn_right,
  6 || 9 || 18 => Icons.turn_slight_right,
  7 => Icons.turn_sharp_right,
  10 || 11 || 15 => Icons.u_turn_left,
  13 || 14 => Icons.roundabout_right,
  _ => Icons.straight,
};

/// Mở Google Maps dẫn đường; máy không có app thì mở trang web. false = không mở được.
Future<bool> openGoogle(Vehicle v, LatLng dest) async {
  for (final u in [googleNav(v, dest), googleWeb(v, dest)]) {
    try {
      if (await launchUrl(u, mode: LaunchMode.externalApplication)) return true;
    } catch (_) {}
  }
  return false;
}

/// Vị trí hiện tại, hoặc câu báo lỗi
Future<(LatLng?, String?)> myPosition() async {
  final e = await Tracker.i.ensurePermission();
  if (e != null) return (null, e);
  try {
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    ).timeout(const Duration(seconds: 15));
    return (LatLng(p.latitude, p.longitude), null);
  } catch (_) {
    try {
      final p = await Geolocator.getLastKnownPosition();
      if (p != null) return (LatLng(p.latitude, p.longitude), null);
    } catch (_) {}
  }
  return (null, 'Chưa bắt được GPS. Ra chỗ thoáng rồi bấm lại.');
}

/// Dẫn trong app luôn với loại xe [v], không qua bảng chọn
Future<void> startNav(
  BuildContext context,
  String name,
  LatLng dest,
  Vehicle v,
) async {
  final nav = Navigator.of(context);
  final snack = ScaffoldMessenger.of(context);
  var stopped = false;
  navBusy = true;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      content: const Row(
        children: [
          CircularProgressIndicator(),
          SizedBox(width: 18),
          Expanded(child: Text('Đang tính đường…', style: _big)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => nav.pop(),
          child: const Text('Thôi', style: _big),
        ),
      ],
    ),
  ).then((_) => stopped = true);
  String? err;
  NavRoute? r;
  try {
    final (me, e) = await myPosition();
    err = e;
    if (me != null && !stopped) {
      if (tooFar(v, const Distance()(me, dest))) {
        err = 'Xa quá, hãy chọn ô tô hoặc xe máy.';
      } else {
        r = await fetchNav(v, me, dest);
        if (r == null) {
          err = 'Chưa tính được đường. Bạn thử lại, hoặc bấm Google Maps.';
        }
      }
    }
  } finally {
    navBusy = false;
  }
  if (stopped || !nav.mounted) return;
  nav.pop();
  if (r == null) {
    snack.showSnackBar(SnackBar(content: Text(err ?? 'Chưa tính được đường.')));
    return;
  }
  if (r.banned > 50) {
    snack.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        content: Text(
          'Chú ý: đường này có ${distText(r.banned)} cấm xe máy. Nên dùng Google Maps.',
        ),
      ),
    );
  }
  nav.push(
    MaterialPageRoute<void>(builder: (_) => NavScreen(name, dest, v, r!)),
  );
}

/// Nút Google Maps, theo loại xe đang chọn. Bấm một lần là dẫn đường.
class MapsButton extends StatelessWidget {
  final LatLng dest;
  final bool showVehicle; // ghi "(ô tô)" khi trên màn không có hàng chọn xe
  const MapsButton(this.dest, {this.showVehicle = true, super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: NavPrefs.current,
    builder: (context, v, _) => FilledButton.icon(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        backgroundColor: kStart,
        foregroundColor: Colors.black,
      ),
      onPressed: () async {
        final snack = ScaffoldMessenger.of(context);
        if (!await openGoogle(v, dest)) {
          snack.showSnackBar(
            const SnackBar(
              content: Text('Không mở được Google Maps trên máy này.'),
            ),
          );
        }
      },
      icon: Icon(vehicleIcon(v)),
      label: FittedBox(
        child: Text(
          showVehicle
              ? 'Google Maps (${v.label.toLowerCase()})'
              : 'Google Maps',
          style: _big,
        ),
      ),
    ),
  );
}

/// Hàng bốn hình: ô tô, xe máy, xe đạp, đi bộ
class VehicleRow extends StatelessWidget {
  const VehicleRow({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: NavPrefs.current,
    builder: (_, cur, _) => Row(
      children: [
        for (final v in Vehicle.values)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(left: v.index == 0 ? 0 : 6),
              child: Semantics(
                selected: v == cur,
                button: true,
                label: v.label,
                child: Material(
                  color: v == cur ? kStart : Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: v == cur ? kStart : Colors.white38),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => NavPrefs.setVehicle(v),
                    child: SizedBox(
                      height: 52,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            vehicleIcon(v),
                            size: 26,
                            color: v == cur ? Colors.black : Colors.white,
                          ),
                          FittedBox(
                            child: Text(
                              v.label,
                              textScaler: TextScaler.noScaling,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: v == cur ? Colors.black : Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Bảng chọn xe rồi chỉ đường đến [dest].
Future<void> showNavSheet(BuildContext context, String name, LatLng dest) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: kBg,
      builder: (_) => NavSheet(name, dest),
    );

class NavSheet extends StatefulWidget {
  final String name;
  final LatLng dest;
  final LatLng? start; // để thử trên máy tính; null = lấy GPS
  const NavSheet(this.name, this.dest, {this.start, super.key});
  @override
  State<NavSheet> createState() => _NavSheetState();
}

class _NavSheetState extends State<NavSheet> {
  Vehicle _v = Vehicle.car;
  LatLng? _me;
  String? _err;
  final _routes = <Vehicle, NavRoute?>{};
  final _busy = <Vehicle>{};

  @override
  void initState() {
    super.initState();
    navBusy = true;
    NavPrefs.vehicle().then((v) {
      if (!mounted) return;
      setState(() => _v = v);
      _start();
    });
  }

  @override
  void dispose() {
    navBusy = false;
    super.dispose();
  }

  Future<void> _start() async {
    setState(() => _err = null);
    var me = widget.start;
    if (me == null) {
      final (p, e) = await myPosition();
      if (!mounted) return;
      if (p == null) {
        setState(() => _err = e);
        return;
      }
      me = p;
    }
    // máy chủ từ chối khi hỏi nhiều đường xa cùng lúc -> hỏi lần lượt, xe đang chọn trước
    final order = [_v, ...Vehicle.values.where((v) => v != _v)];
    setState(() {
      _me = me;
      _busy.addAll(order);
    });
    for (final v in order) {
      if (!mounted) return;
      await _load(v);
    }
  }

  bool _far(Vehicle v) =>
      _me != null && tooFar(v, const Distance()(_me!, widget.dest));

  Future<void> _load(Vehicle v) async {
    if (_far(v)) {
      setState(() => _busy.remove(v));
      return;
    }
    setState(() => _busy.add(v));
    final r = await fetchNav(v, _me!, widget.dest);
    if (!mounted) return;
    setState(() {
      _busy.remove(v);
      _routes[v] = r;
    });
  }

  String _sub(Vehicle v) {
    if (_err != null) return 'Chưa có vị trí của bạn';
    if (_me == null) return 'Đang tìm vị trí của bạn…';
    if (_far(v)) {
      return 'Xa quá, hãy chọn ô tô hoặc xe máy';
    }
    if (_busy.contains(v)) return 'Đang tính đường…';
    final r = _routes[v];
    if (r == null) return 'Chưa tính được đường';
    return '${distText(r.meters)} · ~${durText(r.seconds)}';
  }

  Future<void> _google() async {
    if (await openGoogle(_v, widget.dest)) return;
    if (mounted) {
      setState(() => _err = 'Không mở được Google Maps trên máy này.');
    }
  }

  Widget _row(Vehicle v) {
    final on = _v == v;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: kPanel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: on ? kStart : Colors.white24,
            width: on ? 3 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            setState(() => _v = v);
            NavPrefs.setVehicle(v);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                Icon(
                  vehicleIcon(v),
                  size: 32,
                  color: on ? kStart : Colors.white,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        v.label,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(_sub(v), style: _dim),
                    ],
                  ),
                ),
                if (on) const Icon(Icons.check_circle, color: kStart),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = _routes[_v];
    final failed =
        _err != null ||
        (_routes.containsKey(_v) && r == null && !_busy.contains(_v));
    final far = r != null && r.meters > 50000;
    // đường xa: Google Maps là nút chính vì có báo kẹt xe
    final inApp = r == null
        ? null
        : () {
            final nav = Navigator.of(context);
            nav.pop();
            nav.push(
              MaterialPageRoute(
                builder: (_) => NavScreen(widget.name, widget.dest, _v, r),
              ),
            );
          };
    const shape = Size.fromHeight(56);
    const inText = Text('Dẫn trong app', style: _big);
    const ggText = Text('Mở Google Maps', style: _big);
    const inIcon = Icon(Icons.navigation), ggIcon = Icon(Icons.map_outlined);
    final buttons = [
      far
          ? OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: shape),
              onPressed: inApp,
              icon: inIcon,
              label: inText,
            )
          : FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: shape),
              onPressed: inApp,
              icon: inIcon,
              label: inText,
            ),
      far
          ? FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: shape),
              onPressed: _google,
              icon: ggIcon,
              label: ggText,
            )
          : OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: shape),
              onPressed: _google,
              icon: ggIcon,
              label: ggText,
            ),
    ];
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Đến ${widget.name}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
            ),
            const Text('Từ chỗ bạn đứng, đi bằng:', style: _dim),
            const SizedBox(height: 10),
            for (final v in Vehicle.values) _row(v),
            if (_err != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(_err!, style: _big.copyWith(color: kDanger)),
              ),
            if (failed)
              TextButton.icon(
                onPressed: _me == null ? _start : () => _load(_v),
                icon: const Icon(Icons.refresh),
                label: const Text('Thử lại', style: _big),
              ),
            if (r != null && r.banned > 50)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Chú ý: đường này có ${distText(r.banned)} cấm xe máy. '
                  'Nên dùng Google Maps.',
                  style: _big.copyWith(color: kAccent),
                ),
              ),
            if (far)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'Đường xa nên dùng Google Maps, có báo kẹt xe.',
                  style: _dim,
                ),
              ),
            const SizedBox(height: 4),
            if (far) ...[
              buttons[1],
              const SizedBox(height: 8),
              buttons[0],
            ] else ...[
              buttons[0],
              const SizedBox(height: 8),
              buttons[1],
            ],
          ],
        ),
      ),
    );
  }
}

/// Màn dẫn đường: chỗ rẽ sắp tới, bản đồ xoay theo hướng đi, còn bao xa.
class NavScreen extends StatefulWidget {
  final String name;
  final LatLng dest;
  final Vehicle v;
  final NavRoute route;

  /// Để thử trên máy tính; null = GPS, giọng đọc, máy chủ thật
  final Stream<Fix>? fixes;
  final void Function(String)? say;
  final Future<NavRoute?> Function(LatLng from)? reroute;
  const NavScreen(
    this.name,
    this.dest,
    this.v,
    this.route, {
    this.fixes,
    this.say,
    this.reroute,
    super.key,
  });
  @override
  State<NavScreen> createState() => _NavScreenState();
}

class _NavScreenState extends State<NavScreen> {
  late final _g = NavGuide(widget.v, widget.route);
  final _map = MapController();
  StreamSubscription<Fix>? _sub;
  Timer? _timer;
  Fix? _last;
  DateTime _lastAt = DateTime.now(); // lúc nhận vị trí gần nhất
  DateTime? _askedAt; // lần tính lại đường gần nhất
  bool _sound = true, _follow = true, _ready = false;
  bool _rerouting = false, _rerouteFailed = false, _noGps = false;

  bool get _test => widget.fixes != null;

  @override
  void initState() {
    super.initState();
    NavPrefs.sound().then((x) {
      if (mounted) setState(() => _sound = x);
    });
    if (!_test) {
      WakelockPlus.enable().catchError((_) {});
      _timer = Timer.periodic(const Duration(seconds: 2), (_) {
        final lost = DateTime.now().difference(_lastAt).inSeconds > 12;
        if (lost != _noGps && mounted) setState(() => _noGps = lost);
      });
    }
    _sub = (widget.fixes ?? _gps()).listen(_onFix, onError: (_) {});
  }

  /// Dịch vụ chạy nền: tắt màn hình hoặc sang app khác vẫn đọc chỗ rẽ
  Stream<Fix> _gps() =>
      Geolocator.getPositionStream(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          distanceFilter: 0,
          intervalDuration: const Duration(seconds: 1),
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'Hành Trình đang chỉ đường',
            notificationText: 'Mở app và bấm Dừng để tắt',
            enableWakeLock: true,
            setOngoing: true,
          ),
        ),
      ).map(
        (p) => Fix(
          LatLng(p.latitude, p.longitude),
          DateTime.now(),
          speed: p.speed < 0 ? 0 : p.speed,
          acc: p.accuracy,
          heading: p.heading,
        ),
      );

  @override
  void dispose() {
    _sub?.cancel();
    _timer?.cancel();
    // đang ghi chuyến đi mà có bật "giữ màn hình sáng" thì để nguyên
    if (!_test && !(Tracker.i.active && AppSettings.i.keepScreenOn)) {
      WakelockPlus.disable().catchError((_) {});
    }
    super.dispose();
  }

  void _say(String s) {
    if (!_sound) return;
    final f = widget.say;
    f != null ? f(s) : Voice.say(s, force: true);
  }

  void _onFix(Fix f) {
    if (!mounted || _g.arrived) return;
    _last = f;
    _lastAt = DateTime.now();
    final s = _g.update(f);
    if (s != null) _say(s);
    setState(() => _noGps = false);
    if (_g.arrived) {
      _sub?.cancel(); // tới nơi: tắt GPS và thông báo chạy nền
      _sub = null;
      _timer?.cancel();
    } else if (_g.off) {
      _rerouteNow(f);
    }
    _center();
  }

  Future<void> _rerouteNow(Fix f) async {
    if (_rerouting) return;
    final a = _askedAt;
    if (a != null && f.time.difference(a).inSeconds < 15) return;
    _askedAt = f.time;
    setState(() => _rerouting = true);
    _say('Đi lệch đường, đang tính lại');
    final get = widget.reroute ?? (p) => fetchNav(widget.v, p, widget.dest);
    final r = await get(f.pos);
    if (!mounted) return;
    setState(() {
      _rerouting = false;
      _rerouteFailed = r == null;
      // vừa tự quay lại đường cũ thì không cần đổi
      if (r != null && _g.off) _g.replace(r);
    });
    _center();
  }

  void _center() {
    final f = _last;
    if (!_follow || !_ready || f == null) return;
    // chạy chậm / đứng yên thì hướng GPS nhảy lung tung -> theo hướng con đường
    final h = _g.off && f.speed > 1.5 && f.heading != null
        ? f.heading!
        : _g.roadBearing;
    _map.moveAndRotate(_g.off ? f.pos : _g.snapped, switch (widget.v) {
      Vehicle.car => 16.5,
      Vehicle.walk => 17.5,
      _ => 17,
    }, -h);
  }

  Widget _top() {
    final t = _g.next;
    final (icon, title, sub) = _g.arrived
        ? (Icons.flag, 'Đã đến nơi', widget.name)
        : _noGps
        ? (Icons.gps_off, 'Mất tín hiệu GPS', 'Đang chờ bắt lại…')
        : _last == null
        ? (Icons.gps_not_fixed, 'Đang bắt GPS…', 'Ra chỗ thoáng sẽ nhanh hơn')
        : _g.off
        ? (
            Icons.sync,
            _rerouteFailed && !_rerouting
                ? 'Chưa tính lại được'
                : 'Đang tính lại đường',
            _rerouteFailed && !_rerouting
                ? 'Kiểm tra mạng, hoặc quay lại đường màu cam'
                : 'Bạn đang đi lệch đường',
          )
        : t == null
        ? (Icons.straight, 'Đi thẳng', 'đến nơi sau ${distText(_g.left)}')
        : (_turnIcon(t), t.text, 'sau ${distText(t.at - _g.along)}');
    return Container(
      width: double.infinity,
      color: kPanel,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: Row(
            children: [
              Icon(icon, size: 56, color: kAccent),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 24,
                        height: 1.15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      sub,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: kAccent,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _num(String v, String name) => Expanded(
    child: Column(
      children: [
        FittedBox(
          child: Text(
            v,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: kAccent,
            ),
          ),
        ),
        FittedBox(child: Text(name, style: _dim)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final f = _last;
    final me = f == null
        ? widget.route.points.first
        : _g.off
        ? f.pos
        : _g.snapped;
    return Scaffold(
      body: Column(
        children: [
          _top(),
          Expanded(
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _map,
                  options: MapOptions(
                    initialCenter: widget.route.points.first,
                    initialZoom: 16.5,
                    onMapReady: () {
                      _ready = true;
                      _center();
                    },
                    onPositionChanged: (_, gesture) {
                      if (gesture && _follow) setState(() => _follow = false);
                    },
                  ),
                  children: [
                    osmTiles(),
                    PolylineLayer(
                      polylines: [
                        Polyline(
                          points: _g.route.points,
                          strokeWidth: 8,
                          color: Colors.deepOrange,
                        ),
                      ],
                    ),
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: widget.dest,
                          width: 40,
                          height: 40,
                          rotate: true, // giữ hình đứng khi bản đồ xoay
                          child: const DecoratedBox(
                            decoration: BoxDecoration(
                              color: kAccent,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(Icons.hotel, color: Colors.black),
                          ),
                        ),
                        Marker(
                          point: me,
                          width: 46,
                          height: 46,
                          child: Transform.rotate(
                            angle: _g.roadBearing * 3.14159265 / 180,
                            child: const DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.navigation,
                                size: 36,
                                color: Color(0xFF1565C0),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    osmAttribution(),
                  ],
                ),
                if (!_follow)
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 34,
                    child: Center(
                      child: FilledButton.icon(
                        onPressed: () {
                          setState(() => _follow = true);
                          _center();
                        },
                        icon: const Icon(Icons.my_location),
                        label: const Text('Về chỗ tôi', style: _big),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                children: [
                  if (!_g.arrived)
                    Row(
                      children: [
                        _num(distText(_g.left), 'còn lại'),
                        const SizedBox(width: 10),
                        _num(durText(_g.secondsLeft), 'nữa tới'),
                        const SizedBox(width: 6),
                        IconButton.filledTonal(
                          tooltip: _sound ? 'Tắt tiếng' : 'Bật tiếng',
                          iconSize: 30,
                          onPressed: () {
                            setState(() => _sound = !_sound);
                            NavPrefs.setSound(_sound);
                          },
                          icon: Icon(
                            _sound ? Icons.volume_up : Icons.volume_off,
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: 10),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(54),
                      backgroundColor: _g.arrived ? kStart : kDanger,
                      foregroundColor: Colors.black,
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: Text(
                      _g.arrived ? 'Xong' : 'Dừng chỉ đường',
                      style: _big,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
