import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../format.dart';
import '../guard.dart';
import '../heart.dart';
import '../maintenance.dart';
import '../models.dart';
import '../places.dart';
import '../segments.dart' show liveSegment;
import '../settings.dart';
import '../sharing.dart';
import '../storage.dart';
import '../tracker.dart';
import '../voice.dart';
import '../widgets.dart';
import 'forecast_screen.dart';
import 'heart_home_screen.dart';
import 'heart_screen.dart' show HeartBar, heartText;
import 'learn_screen.dart';
import 'maintenance_screen.dart';
import 'share_screen.dart';
import 'summary_screen.dart';

class RideScreen extends StatefulWidget {
  const RideScreen({super.key});
  @override
  State<RideScreen> createState() => _RideScreenState();
}

class _RideScreenState extends State<RideScreen> {
  final _map = MapController();
  bool _mapReady = false, _follow = true;
  final t = Tracker.i;

  @override
  void initState() {
    super.initState();
    t.addListener(_followMe);
    t.locateOnce();
    final now = WidgetsBinding.instance.lifecycleState;
    _shown =
        now == null ||
        now == AppLifecycleState.resumed ||
        now == AppLifecycleState.inactive;
    _life = AppLifecycleListener(
      onShow: () => _heartFront(true),
      onHide: () => _heartFront(false),
    );
    AppSettings.i.addListener(_heartFront);
    _heartFront();
  }

  late final AppLifecycleListener _life;
  bool _shown = true;

  /// App đang hiện, chế độ đi bộ / xe đạp: tự nối dây đeo tim, khỏi vào Cài đặt
  void _heartFront([bool? shown]) {
    _shown = shown ?? _shown;
    Heart.i.front(_shown && AppSettings.i.mode != VehicleMode.moto);
  }

  /// Một chạm: mở trang có đủ bản đồ và số liệu nhịp tim; đã ngừng tìm dây thì tìm lại luôn
  void _tapHeart() {
    if (Heart.i.quit) Heart.i.retry();
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const HeartHomeScreen()));
  }

  /// Dòng nhịp tim: tự vẽ lại theo dây đeo, không kéo cả bản đồ vẽ theo
  Widget _heartBar(AppSettings s) => ListenableBuilder(
    listenable: Heart.i,
    builder: (_, _) {
      final h = Heart.i;
      return HeartBar(
        bpm: h.bpm,
        status: h.quit
            ? 'Chạm để nối dây đeo'
            : h.state == 'off'
            ? 'Đang tìm dây đeo…'
            : heartText(h),
        limit: s.hrLimit,
        maxHr: s.birthYear == 0 ? 0 : maxHrOf(s.birthYear),
        onTap: _tapHeart,
      );
    },
  );

  @override
  void dispose() {
    _life.dispose();
    AppSettings.i.removeListener(_heartFront);
    Heart.i.front(false);
    t.removeListener(_followMe);
    super.dispose();
  }

  void _followMe() {
    final c = t.current;
    if (_mapReady && _follow && c != null) {
      _map.move(c, _map.camera.zoom < 14 ? 16 : _map.camera.zoom);
    }
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _start() async {
    final err = await t.start();
    if (err != null && mounted) _snack(err);
    setState(() => _follow = true);
    _followMe();
  }

  Future<void> _stop() async {
    final ride = t.stop();
    if (ride == null) return;
    if (ride.points.length < 2) {
      _snack('Chuyến đi quá ngắn nên không được lưu.');
      return;
    }
    await RideStore.save(ride);
    if (!mounted) return;
    final g = Guard.i;
    if (g.running && g.hasBike) await _askGuard(ride);
    if (!mounted) return;
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => SummaryScreen(ride)));
  }

  /// Kết thúc chuyến: hỏi có bật canh xe không. Lưu điểm cuối chuyến làm vị trí đỗ.
  Future<void> _askGuard(Ride ride) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: kPanel,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text(
                'Bật canh xe?',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
              ),
              subtitle: Text('Vị trí cuối chuyến được lưu làm chỗ đỗ xe.'),
            ),
            ListTile(
              leading: const Icon(Icons.lock, color: Color(0xFF2ECC71)),
              title: const Text('Bật canh ngay'),
              onTap: () => Navigator.pop(c, 'now'),
            ),
            ListTile(
              leading: const Icon(Icons.directions_walk, color: kAccent),
              title: const Text('Tự bật khi tôi đi xa xe'),
              subtitle: const Text(
                'Ra khỏi vùng an toàn (~5 m) là tự bật, kể cả khi tắt màn hình',
              ),
              onTap: () => Navigator.pop(c, 'away'),
            ),
            ListTile(
              leading: const Icon(Icons.close),
              title: const Text('Không'),
              onTap: () => Navigator.pop(c, 'no'),
            ),
          ],
        ),
      ),
    );
    final g = Guard.i;
    if (choice == 'now' || choice == 'away') {
      final p = ride.points.last;
      await g.setPark(p.lat, p.lng);
    }
    if (choice == 'now') {
      if (await g.setGuard(true, quiet: true, savePark: false)) {
        Voice.say('Đã bật canh xe.');
      } else {
        _snack(
          'Chưa kết nối với xe – bật công tắc xe rồi bật canh ở tab Canh xe.',
        );
      }
    } else if (choice == 'away') {
      await g.armAway(true);
      Voice.say('Khi bạn rời xa xe, ứng dụng sẽ tự bật canh.');
    }
  }

  Future<void> _shareLast() async {
    final rides = await RideStore.all();
    if (!mounted) return;
    if (rides.isEmpty) {
      _snack(
        'Chưa có chuyến đi nào. Chạy một chuyến, hoặc vào Cài đặt > Tạo chuyến mẫu để thử.',
      );
      return;
    }
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => ShareScreen(rides.first)));
  }

  void _sosSheet() => showSosSheet(context);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([t, AppSettings.i, Guard.i, Maintenance.i]),
      builder: (context, _) {
        final s = AppSettings.i;
        final route = t.points.map((p) => p.latLng).toList();
        return SafeArea(
          bottom: false,
          child: Column(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    // chữ to + dòng nhịp tim: bản đồ thấp, địa chỉ gọn một dòng, chừa nút SOS
                    final low = box.maxHeight < 170;
                    // rất thấp: chỉ đủ một ô chữ – ưu tiên tạm dừng, pin, canh xe, bảo dưỡng; không có thì địa chỉ
                    final tight = box.maxHeight < 125;
                    final recording =
                        t.state == TrackState.running && !t.autoPaused;
                    final notes =
                        (t.active && !recording) ||
                        Guard.i.bikePower != null ||
                        Guard.i.guard ||
                        (!t.active &&
                            !s.mode.isWalk &&
                            Maintenance.i.dueItems(s.mode).isNotEmpty);
                    return Stack(
                      children: [
                        FlutterMap(
                          mapController: _map,
                          options: MapOptions(
                            initialCenter:
                                t.current ?? const LatLng(10.7769, 106.7009),
                            initialZoom: 15,
                            onMapReady: () {
                              _mapReady = true;
                              _followMe();
                            },
                            onPositionChanged: (_, gesture) {
                              if (gesture && _follow)
                                setState(() => _follow = false);
                            },
                          ),
                          children: [
                            osmTiles(),
                            if (route.length > 1)
                              PolylineLayer(
                                polylines: [
                                  Polyline(
                                    points: route,
                                    strokeWidth: 6,
                                    color: kAccent,
                                  ),
                                ],
                              ),
                            if (_labels && route.length > 1)
                              MapLabelLayer(
                                _liveLabels(route),
                                keepOut: const EdgeInsets.fromLTRB(0, 0, 0, 64),
                              ),
                            if (t.current != null)
                              MarkerLayer(
                                markers: [
                                  Marker(
                                    point: t.current!,
                                    width: 26,
                                    height: 26,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: kAccent,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.black,
                                          width: 4,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            osmAttribution(),
                          ],
                        ),
                        Positioned(
                          top: 12,
                          left: 12,
                          right: 72, // chừa nút SOS
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // chưa đi thì hàng nút bên dưới đã cho biết chế độ
                              if (t.active ? !(tight && recording) : !low)
                                _Badge(
                                  t.active
                                      ? (t.state == TrackState.paused
                                            ? 'Đã tạm dừng'
                                            : t.autoPaused
                                            ? 'Tự tạm dừng'
                                            : '● Đang ghi')
                                      : s.mode.label,
                                ),
                              if (Guard.i.bikePower != null) ...[
                                const SizedBox(height: 6),
                                _Badge('🔋 ${Guard.i.bikePower}'),
                              ],
                              if (Guard.i.guard) ...[
                                const SizedBox(height: 6),
                                const _Badge('🔒 Đang canh xe'),
                              ],
                              if (!t.active &&
                                  !s.mode.isWalk &&
                                  Maintenance.i
                                      .dueItems(s.mode)
                                      .isNotEmpty) ...[
                                const SizedBox(height: 6),
                                GestureDetector(
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => const MaintenanceScreen(),
                                    ),
                                  ),
                                  child: _Badge(
                                    '🔧 Đến hạn: ${shortName(Maintenance.i.dueItems(s.mode).first.name).toLowerCase()}'
                                    '${Maintenance.i.dueItems(s.mode).length > 1 ? ' +${Maintenance.i.dueItems(s.mode).length - 1}' : ''}',
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (t.place != null && !(tight && notes))
                          Positioned(
                            left: 12,
                            right: low ? 72 : 12,
                            top: tight ? 12 : null,
                            bottom: tight ? null : 26,
                            child: Align(
                              alignment: Alignment.bottomLeft,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.8),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  '📍 ${t.place!.line}',
                                  maxLines: low ? 1 : 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Positioned(
                          top: 12,
                          right: 12,
                          child: Column(
                            children: [
                              FloatingActionButton.small(
                                heroTag: 'sos',
                                backgroundColor: kDanger,
                                foregroundColor: Colors.white,
                                onPressed: _sosSheet,
                                child: const Text(
                                  'SOS',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              if (t.places.isNotEmpty && !tight) ...[
                                FloatingActionButton.small(
                                  heroTag: 'labels',
                                  tooltip: _labels
                                      ? 'Ẩn tên trên bản đồ'
                                      : 'Hiện tên trên bản đồ',
                                  backgroundColor: _labels ? kAccent : kPanel,
                                  foregroundColor: _labels
                                      ? Colors.black
                                      : Colors.white,
                                  onPressed: () =>
                                      setState(() => _labels = !_labels),
                                  child: const Icon(Icons.label_outline),
                                ),
                                const SizedBox(height: 8),
                              ],
                              if (!_follow)
                                FloatingActionButton.small(
                                  heroTag: 'me',
                                  onPressed: () {
                                    setState(() => _follow = true);
                                    _followMe();
                                  },
                                  child: const Icon(Icons.my_location),
                                ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              _panel(s),
            ],
          ),
        );
      },
    );
  }

  bool _labels = true;

  /// Nhãn trên cung đường đã đi: bỏ nhãn "đích" (chỗ đang đứng đã có dải 📍 ở dưới).
  List<MapLabel> _liveLabels(List<LatLng> route) => [
    for (final l in mapLabels(t.places, route, max: 10))
      if (l.kind == LabelKind.loop)
        MapLabel(l.pos, l.text.split(' → ').first, LabelKind.start)
      else if (l.kind != LabelKind.end)
        l,
  ];

  /// Đi bộ: số mét to, đoạn đường đang đi, nhịp đi, số bước
  Widget _walkPanel(AppSettings s) {
    final seg = t.active ? liveSegment(t.places, t.distance) : null;
    return Container(
      color: kBg,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                flex: 3,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.bottomLeft,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: fmtMeters(t.distance)),
                        const TextSpan(
                          text: ' m',
                          style: TextStyle(fontSize: 22, color: Colors.white60),
                        ),
                      ],
                    ),
                    style: const TextStyle(
                      fontSize: 80,
                      height: 0.95,
                      fontWeight: FontWeight.w900,
                      color: kAccent,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.bottomRight,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        fmtDur(t.movingSec),
                        style: const TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Text(
                        'thời gian',
                        style: TextStyle(color: Colors.white60),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (t.showHeart) ...[_heartBar(s), const SizedBox(height: 8)],
          if (t.active)
            Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(
                        text: 'Đoạn đang đi: ',
                        style: TextStyle(color: Colors.white60),
                      ),
                      if (seg == null)
                        TextSpan(
                          text: t.active ? 'đang tìm tên đường…' : '–',
                          style: const TextStyle(color: Colors.white60),
                        )
                      else ...[
                        TextSpan(text: seg.$1),
                        TextSpan(
                          text: ' · ${fmtMeters(seg.$2)} m',
                          style: const TextStyle(color: kAccent),
                        ),
                      ],
                    ],
                  ),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Stat('Nhịp đi', fmtPace(t.avgKmh), '/km'),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Stat(
                    'Số bước',
                    '~${fmtThousands(stepsOf(t.distance))}',
                  ),
                ),
              ),
              Expanded(child: Stat('Calo', '${t.kcal.round()}', 'kcal')),
            ],
          ),
          const SizedBox(height: 8),
          _controls(s),
        ],
      ),
    );
  }

  Widget _panel(AppSettings s) {
    if (s.mode.isWalk) return _walkPanel(s);
    final speedColor = t.overLimit ? kDanger : kAccent;
    return Container(
      color: kBg,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                t.curKmh.round().toString(),
                style: TextStyle(
                  fontSize: 88,
                  height: 0.95,
                  fontWeight: FontWeight.w900,
                  color: speedColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 8),
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: Text(
                  'km/h',
                  style: TextStyle(fontSize: 18, color: Colors.white60),
                ),
              ),
              const SizedBox(width: 8),
              // chữ rất to: số km tự thu nhỏ, không tràn
              Expanded(
                child: Align(
                  alignment: Alignment.bottomRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.bottomRight,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          fmtKm(t.distance),
                          style: const TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const Text(
                          'km',
                          style: TextStyle(color: Colors.white60),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: t.showHeart ? 8 : 12),
          if (t.showHeart) ...[_heartBar(s), const SizedBox(height: 8)],
          // 2 hàng × 3 ô, cao theo cỡ chữ (lưới cố định tỉ lệ làm chữ to đè lên nhau)
          // chưa đạp thì hàng số này toàn 0: nhường chỗ cho nút Học đường trước
          if (!t.active && s.mode == VehicleMode.bike)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: () => openLearn(context),
              icon: const Icon(Icons.explore_outlined),
              label: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Học đường trước (đạp thử)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Stat('Thời gian', fmtDur(t.movingSec))),
                Expanded(child: Stat('Trung bình', fmtNum(t.avgKmh), 'km/h')),
                Expanded(child: Stat('Tối đa', fmtNum(t.maxKmh), 'km/h')),
              ],
            ),
          // chưa đi mà có dòng nhịp tim: ẩn hàng này (chưa có số liệu) để còn chỗ cho bản đồ và SOS
          if (t.active || !t.showHeart) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Stat('Leo dốc', '${t.elevGain.round()}', 'm')),
                Expanded(
                  child: s.mode == VehicleMode.bike
                      ? Stat('Calo', '${t.kcal.round()}', 'kcal')
                      : Stat('Tổng thời gian', fmtDur(t.elapsedSec)),
                ),
                Expanded(
                  child: Stat(
                    'Giới hạn',
                    s.speedAlert ? '${s.limit.round()}' : 'Tắt',
                    s.speedAlert ? 'km/h' : '',
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          _controls(s),
        ],
      ),
    );
  }

  Widget _controls(AppSettings s) {
    const big = Size.fromHeight(60);
    const txt = TextStyle(fontSize: 18, fontWeight: FontWeight.w800);
    if (!t.active) {
      return Column(
        children: [
          SegmentedButton<VehicleMode>(
            showSelectedIcon: false,
            segments: [
              for (final m in modesShown)
                ButtonSegment(
                  value: m,
                  icon: Icon(modeIcon(m)),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(m.label, maxLines: 1, softWrap: false),
                  ),
                ),
            ],
            selected: {s.mode},
            onSelectionChanged: (v) => s.update((x) => x.mode = v.first),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: big),
                  onPressed: _start,
                  icon: const Icon(Icons.play_arrow_rounded, size: 32),
                  // luôn một dòng: chữ to quá thì tự thu nhỏ cho vừa nút
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'BẮT ĐẦU',
                      style: txt,
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              IconButton.filledTonal(
                tooltip: 'Dự báo thời tiết',
                style: IconButton.styleFrom(minimumSize: const Size(60, 60)),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ForecastScreen()),
                ),
                icon: const Icon(Icons.wb_sunny_outlined),
              ),
              const SizedBox(width: 10),
              IconButton.filledTonal(
                tooltip: 'Chia sẻ chuyến gần nhất',
                style: IconButton.styleFrom(minimumSize: const Size(60, 60)),
                onPressed: _shareLast,
                icon: const Icon(Icons.ios_share),
              ),
            ],
          ),
        ],
      );
    }
    final paused = t.state == TrackState.paused;
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: big),
            onPressed: paused ? t.resume : t.pause,
            icon: Icon(
              paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
              size: 30,
            ),
            label: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                paused ? 'TIẾP TỤC' : 'TẠM DỪNG',
                style: txt,
                maxLines: 1,
                softWrap: false,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: big,
              backgroundColor: kDanger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => _snack('Nhấn giữ nút để kết thúc hành trình.'),
            onLongPress: _stop,
            icon: const Icon(Icons.stop_rounded, size: 30),
            label: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'GIỮ ĐỂ DỪNG',
                style: txt,
                maxLines: 1,
                softWrap: false,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  const _Badge(this.text);
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.75),
      borderRadius: BorderRadius.circular(20),
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
    ),
  );
}

/// Bảng khẩn cấp: gửi vị trí, gọi 115 / 113 / 114 (màn Chạy và màn khoá dùng chung)
void showSosSheet(BuildContext context) {
  Future<void> call(String n) => launchUrl(Uri(scheme: 'tel', path: n));
  showModalBottomSheet(
    context: context,
    backgroundColor: kPanel,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(
            title: Text(
              'Khẩn cấp',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.share_location, color: kAccent),
            title: const Text('Gửi vị trí của tôi cho người thân'),
            subtitle: const Text('Qua Zalo, Messenger, SMS...'),
            onTap: () {
              Navigator.pop(ctx);
              Sharing.sos().catchError(
                (_) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                  const SnackBar(content: Text('Chưa lấy được vị trí.')),
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.local_hospital, color: kDanger),
            title: const Text('Gọi 115 – Cấp cứu'),
            onTap: () => call('115'),
          ),
          ListTile(
            leading: const Icon(
              Icons.local_police,
              color: Colors.lightBlueAccent,
            ),
            title: const Text('Gọi 113 – Công an'),
            onTap: () => call('113'),
          ),
          ListTile(
            leading: const Icon(
              Icons.local_fire_department,
              color: Colors.orange,
            ),
            title: const Text('Gọi 114 – Cứu hỏa, cứu nạn'),
            onTap: () => call('114'),
          ),
        ],
      ),
    ),
  );
}
