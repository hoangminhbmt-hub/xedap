import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../format.dart';
import '../guard.dart';
import '../heart.dart';
import '../heart_map.dart';
import '../models.dart';
import '../places.dart';
import '../settings.dart';
import '../storage.dart';
import '../tracker.dart';
import '../widgets.dart';
import 'heart_screen.dart';
import 'route_map_screen.dart';
import 'summary_screen.dart' show rideMapLabels;

/// Mọi thứ về nhịp tim trong một trang, mở bằng một lần chạm dòng nhịp tim ở màn Chạy.
/// Đang đi: chuyến đang ghi. Chưa đi: chuyến gần nhất có đeo dây, bấm ‹ › xem chuyến khác.
class HeartHomeScreen extends StatefulWidget {
  /// Cách lấy các chuyến đã lưu (thay được khi thử)
  final Future<List<Ride>> Function() load;
  const HeartHomeScreen({this.load = RideStore.all, super.key});
  @override
  State<HeartHomeScreen> createState() => _HeartHomeScreenState();
}

/// Chuyến có nhịp tim, mới nhất trước. Chuyến mẫu chỉ dùng khi chưa có chuyến thật nào.
List<Ride> heartRides(List<Ride> all) {
  final l = [
    for (final r in all)
      if (r.points.length > 1 && (r.heart?.samples.isNotEmpty ?? false)) r,
  ];
  final real = l.where((r) => !isDemo(r)).toList();
  return real.isNotEmpty ? real : l.take(1).toList();
}

bool isDemo(Ride r) => r.id.startsWith('demo-');

class _HeartHomeScreenState extends State<HeartHomeScreen> {
  final t = Tracker.i;
  List<Ride>? _rides; // null = đang đọc
  String? _id; // chuyến đang xem; null = mới nhất
  final _routes = <String, HeartRoute>{};

  @override
  void initState() {
    super.initState();
    _load();
    RideStore.changes.addListener(_load);
  }

  @override
  void dispose() {
    RideStore.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    List<Ride> l;
    try {
      l = heartRides(await widget.load());
    } catch (_) {
      l = const [];
    }
    if (!mounted) return;
    setState(() {
      _rides = l;
      _routes.clear();
    });
  }

  // ---------- Chuyến đang ghi: tính lại 5 giây một lần, theo nhịp lưu nhịp tim ----------
  (DateTime?, int)? _liveKey;
  HrLog? _liveLog;
  HeartRoute? _liveRoute;
  List<LatLng> _livePts = const [];

  void _live() {
    final s = AppSettings.i;
    final key = (t.startTime, t.hr.points.length);
    if (key == _liveKey) return;
    _liveKey = key;
    _livePts = [for (final p in t.points) p.latLng];
    _liveLog = t.hr.log(
      limit: s.hrLimit,
      maxHr: s.birthYear == 0 ? 0 : maxHrOf(s.birthYear),
    );
    final log = _liveLog;
    _liveRoute = log == null || log.samples.isEmpty
        ? null
        : HeartRoute(_livePts, log);
  }

  void _setup() =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const HeartScreen()));

  /// Nút hiện khi dây chưa nối được: việc cần làm theo từng tình trạng
  Widget? _connect(Heart h) {
    final (String, VoidCallback)? b = switch (h.state) {
      'btoff' => ('Bật Bluetooth', () => Guard.i.enableBt()),
      'perm' => (
        'Cho phép Bluetooth',
        () async {
          if (await Guard.i.askPermissions()) h.retry();
        },
      ),
      'nohr' => ('Chọn dây đeo khác', _setup),
      _ => h.quit ? ('Nối dây đeo', h.retry) : null,
    };
    if (b == null) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        onPressed: b.$2,
        icon: const Icon(Icons.bluetooth),
        label: FittedBox(
          child: Text(
            b.$1,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ),
      ),
    );
  }

  Widget _now() => ListenableBuilder(
    listenable: Heart.i,
    builder: (_, _) {
      final h = Heart.i, s = AppSettings.i;
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
        child: Column(
          children: [
            HeartBar(
              bpm: h.bpm,
              status: h.quit
                  ? 'Chưa nối dây đeo'
                  : h.state == 'off'
                  ? 'Đang tìm dây đeo…'
                  : heartText(h),
              limit: s.hrLimit,
              maxHr: s.birthYear == 0 ? 0 : maxHrOf(s.birthYear),
            ),
            ?_connect(h),
          ],
        ),
      );
    },
  );

  /// Tên chuyến và hai nút xem chuyến cũ hơn / mới hơn
  Widget _title(String big, String small, {VoidCallback? older, newer}) {
    Widget arrow(IconData i, String tip, VoidCallback? f) => IconButton(
      tooltip: tip,
      iconSize: 34,
      color: kAccent,
      disabledColor: Colors.white12,
      onPressed: f,
      icon: Icon(i),
    );
    final one = older == null && newer == null;
    return Padding(
      padding: EdgeInsets.fromLTRB(4, one ? 8 : 2, 4, one ? 8 : 2),
      child: Row(
        children: [
          if (!one) arrow(Icons.chevron_left, 'Chuyến cũ hơn', older),
          Expanded(
            child: Column(
              children: [
                for (final (s, big) in [(big, true), (small, false)])
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      s,
                      maxLines: 1,
                      style: big
                          ? const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            )
                          : const TextStyle(
                              fontSize: 14,
                              color: Colors.white70,
                            ),
                    ),
                  ),
              ],
            ),
          ),
          if (!one) arrow(Icons.chevron_right, 'Chuyến mới hơn', newer),
        ],
      ),
    );
  }

  Widget _stat(String v, String label, [Color? c]) => Expanded(
    child: Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            v,
            maxLines: 1,
            style: TextStyle(
              fontSize: 28,
              height: 1.15,
              fontWeight: FontWeight.w900,
              color: c,
            ),
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: const TextStyle(fontSize: 14, color: Colors.white60),
          ),
        ),
      ],
    ),
  );

  Widget _card(Widget child, {double pad = 16}) => Container(
    width: double.infinity,
    margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
    padding: EdgeInsets.symmetric(horizontal: pad, vertical: 12),
    decoration: BoxDecoration(
      color: kPanel,
      borderRadius: BorderRadius.circular(16),
    ),
    child: child,
  );

  Widget _stats(HrLog? log) {
    Color? color(int v) =>
        log == null || log.maxHr <= 0 ? null : HrZone.of(v, log.maxHr).color;
    final ok = log != null && log.samples.isNotEmpty;
    final hard = ok && log.maxHr > 0 ? log.zones[HrZone.hard]! : null;
    return _card(
      pad: 8,
      Row(
        children: [
          _stat(
            ok ? '${log.avg}' : '–',
            'trung bình',
            ok ? color(log.avg) : null,
          ),
          const SizedBox(width: 8),
          _stat(
            ok ? '${log.peak}' : '–',
            'cao nhất',
            ok ? color(log.peak) : null,
          ),
          const SizedBox(width: 8),
          _stat(
            hard == null
                ? '–'
                : hard > 0 && hard < 60
                ? '<1 phút'
                : '${(hard / 60).round()} phút',
            'ở mức Nặng',
          ),
        ],
      ),
    );
  }

  /// Phần kéo xuống: bảng từng đoạn, rồi biểu đồ và số phút từng mức
  List<Widget> _more(HrLog log, bool walk, {bool live = false}) => [
    _card(HeartStages(log.points, maxHr: log.maxHr, walk: walk, live: live)),
    HeartSummary(
      log,
      numbers: false,
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
    ),
  ];

  List<Widget> _liveView(double mapH) {
    _live();
    final walk = AppSettings.i.mode.isWalk;
    // chưa tới đích: bỏ lá cờ đích, chỗ đang đứng đã có chấm vàng
    final labels = [
      for (final l in mapLabels(t.places, _livePts, max: 10))
        if (l.kind == LabelKind.loop)
          MapLabel(l.pos, l.text.split(' → ').first, LabelKind.start)
        else if (l.kind != LabelKind.end)
          l,
    ];
    final log = _liveLog, route = _liveRoute;
    return [
      _title(
        'Đang đi',
        '${walk ? '${fmtMeters(t.distance)} m' : '${fmtKm(t.distance)} km'}'
            ' · ${fmtDur(t.movingSec)}',
      ),
      if (_livePts.isNotEmpty || t.current != null)
        _HeartMap(
          key: const ValueKey('live'),
          height: mapH,
          pts: _livePts,
          here: t.current,
          route: route,
          labels: labels,
          onOpen: _livePts.length < 2
              ? null
              : () => _open('Đang đi', _livePts, labels, route),
        ),
      if (route?.colored ?? false) _legend(route!),
      _stats(log),
      if (log != null && log.samples.isNotEmpty)
        ..._more(log, walk, live: true)
      else
        _card(
          const Text(
            'Chưa có nhịp tim nào trong chuyến này. Khi dây bắt được nhịp, '
            'đường đi sẽ được tô màu.',
            style: TextStyle(fontSize: 16),
          ),
        ),
    ];
  }

  List<Widget> _savedView(double mapH) {
    final l = _rides;
    if (l == null) {
      return const [
        Padding(
          padding: EdgeInsets.all(40),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (l.isEmpty) {
      return [
        _card(
          const Text(
            'Chưa có chuyến nào đeo dây.\n\n'
            'Đeo dây rồi bấm BẮT ĐẦU ở màn chính. Lúc đang đi và sau khi đi xong, '
            'bản đồ tô màu theo nhịp tim hiện ở đây.',
            style: TextStyle(fontSize: 17),
          ),
        ),
      ];
    }
    var i = l.indexWhere((r) => r.id == _id);
    if (i < 0) i = 0;
    final r = l[i], log = r.heart!;
    final pts = r.latLngs;
    final route = _routes[r.id] ??= HeartRoute(pts, log);
    void go(int k) => setState(() => _id = l[k].id);
    final day = '${two(r.start.day)}/${two(r.start.month)}';
    return [
      _title(
        isDemo(r)
            ? 'Chuyến mẫu (số liệu giả)'
            : i == 0
            ? 'Chuyến gần nhất · $day'
            : 'Chuyến ngày $day/${r.start.year}',
        '${r.mode.label} · ${rideDist(r)} ${rideDistUnit(r)} · ${fmtDur(r.movingSec)}',
        older: i + 1 < l.length ? () => go(i + 1) : null,
        newer: i > 0 ? () => go(i - 1) : null,
      ),
      _HeartMap(
        key: ValueKey(r.id),
        height: mapH,
        pts: pts,
        route: route,
        labels: mapLabels(r.places, pts),
        onOpen: () => _open(
          '${r.mode.label} ${fmtDate(r.start)}',
          pts,
          rideMapLabels(r),
          route,
        ),
      ),
      if (route.colored) _legend(route),
      _stats(log),
      ..._more(log, r.mode.isWalk),
    ];
  }

  void _open(
    String title,
    List<LatLng> pts,
    List<MapLabel> labels,
    HeartRoute? route,
  ) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => RouteMapScreen(title, pts, labels, heart: route),
    ),
  );

  Widget _legend(HeartRoute r) => Container(
    width: double.infinity,
    color: kPanel,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    child: r.legend(),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Nhịp tim'),
      actions: [
        IconButton(
          tooltip: 'Cài đặt dây đeo: năm sinh, mức báo, tìm dây khác',
          iconSize: 28,
          onPressed: _setup,
          icon: const Icon(Icons.settings, color: kAccent),
        ),
        const SizedBox(width: 4),
      ],
    ),
    body: SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, box) => ListenableBuilder(
          listenable: Listenable.merge([t, AppSettings.i]),
          builder: (context, _) {
            // bản đồ to nhất có thể mà vẫn thấy các số chính ngay dưới
            final mapH = (box.maxHeight * 0.44).clamp(180.0, 420.0);
            return ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                _now(),
                if (t.active && AppSettings.i.mode != VehicleMode.moto)
                  ..._liveView(mapH)
                else
                  ..._savedView(mapH),
              ],
            );
          },
        ),
      ),
    ),
  );
}

/// Bản đồ nhịp tim trong trang: đứng yên để kéo trang không bị vướng, chạm là mở bản đồ lớn
class _HeartMap extends StatefulWidget {
  final double height;
  final List<LatLng> pts;
  final LatLng? here; // vị trí đang đứng (đang đi)
  final HeartRoute? route;
  final List<MapLabel> labels;
  final VoidCallback? onOpen;
  const _HeartMap({
    required this.height,
    required this.pts,
    required this.route,
    required this.labels,
    this.here,
    this.onOpen,
    super.key,
  });
  @override
  State<_HeartMap> createState() => _HeartMapState();
}

class _HeartMapState extends State<_HeartMap> {
  final _map = MapController();
  bool _ready = false;

  CameraFit get _fit => CameraFit.coordinates(
    coordinates: widget.pts,
    padding: const EdgeInsets.fromLTRB(40, 44, 40, 40),
    maxZoom: 17,
  );

  /// Đang đi: tới sát mép thì thu bản đồ lại cho thấy cả đường
  @override
  void didUpdateWidget(_HeartMap old) {
    super.didUpdateWidget(old);
    final here = widget.here;
    if (!_ready || here == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final cam = _map.camera;
      final safe = (Offset.zero & cam.size).deflate(28);
      if (safe.contains(cam.latLngToScreenOffset(here))) return;
      widget.pts.length > 1 ? _map.fitCamera(_fit) : _map.move(here, 16);
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.route, pts = widget.pts, here = widget.here;
    return SizedBox(
      height: widget.height,
      child: Stack(
        children: [
          IgnorePointer(
            child: FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: here ?? pts.first,
                initialZoom: 16,
                initialCameraFit: pts.length > 1 ? _fit : null,
                onMapReady: () => _ready = true,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.none,
                ),
              ),
              children: [
                const ZoomTiles(),
                if (pts.length > 1)
                  PolylineLayer(
                    polylines: r?.colored ?? false
                        ? r!.lines()
                        : [
                            Polyline(
                              points: pts,
                              strokeWidth: 6,
                              color: Colors.deepOrange,
                            ),
                          ],
                  ),
                MapLabelLayer(
                  widget.labels,
                  size: LabelSize.compact,
                  avoid: pts,
                  keepOut: const EdgeInsets.only(top: 44),
                ),
                if (r != null) r.peakLayer(),
                if (here != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: here,
                        width: 26,
                        height: 26,
                        child: Container(
                          decoration: BoxDecoration(
                            color: kAccent,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.black, width: 4),
                          ),
                        ),
                      ),
                    ],
                  ),
                osmAttribution(),
              ],
            ),
          ),
          if (widget.onOpen != null) ...[
            const Positioned(
              right: 8,
              top: 8,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black87,
                  borderRadius: BorderRadius.all(Radius.circular(10)),
                ),
                child: Padding(
                  padding: EdgeInsets.all(6),
                  child: Icon(Icons.fullscreen, color: Colors.white, size: 26),
                ),
              ),
            ),
            Positioned.fill(
              child: Semantics(
                button: true,
                label: 'Phóng to bản đồ nhịp tim',
                child: GestureDetector(
                  key: const ValueKey('openHeartMap'),
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onOpen,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
