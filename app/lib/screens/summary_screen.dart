import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../format.dart';
import '../places.dart';
import '../poi.dart';
import '../guard.dart';
import '../heart_map.dart';
import '../link.dart';
import '../models.dart';
import '../sharing.dart';
import '../storage.dart';
import '../widgets.dart';
import '../segments.dart';
import 'route_map_screen.dart';
import 'heart_screen.dart' show HeartCard;
import 'share_screen.dart';

class SummaryScreen extends StatefulWidget {
  final Ride ride;
  const SummaryScreen(this.ride, {super.key});
  @override
  State<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends State<SummaryScreen> {
  List<SocialApp> _apps = [];
  late Ride _r = widget.ride;
  String? _geoProgress; // đang tra địa danh cho chuyến cũ
  bool _skipped = false; // đã bấm Bỏ qua
  final _map = MapController();

  /// Đường đi tô màu theo nhịp tim; null khi chuyến không có dây đeo
  late final HeartRoute? _heart = _r.heart == null
      ? null
      : HeartRoute(_r.latLngs, _r.heart!);
  int? _seg; // đi bộ: đoạn đang xem trên bản đồ

  /// Đi bộ: chạm một đoạn -> tô đậm trên bản đồ và đưa bản đồ tới đoạn đó (chạm lại để bỏ)
  void _pickSeg(int i, List<LatLng> segPts) {
    setState(() => _seg = _seg == i ? null : i);
    try {
      _map.fitCamera(
        CameraFit.coordinates(
          coordinates: _seg == null ? _r.latLngs : segPts,
          padding: const EdgeInsets.all(40),
        ),
      );
    } catch (_) {}
  }

  /// Đi bộ: danh sách các đoạn, tính bằng mét
  Widget _walkSegments(Ride r) {
    final pts = r.latLngs;
    final segs = routeSegments(pts, r.places, walk: true);
    if (segs.isEmpty) return const SizedBox.shrink();
    final cum = cumulative(pts);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      decoration: BoxDecoration(
        color: kPanel,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Các đoạn trên đường đi',
            style: TextStyle(
              color: kAccent,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          const Text(
            'Chạm một đoạn để xem trên bản đồ',
            style: TextStyle(color: Colors.white60, fontSize: 13),
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < segs.length; i++) ...[
            InkWell(
              onTap: () => _pickSeg(i, segmentPoints(pts, cum, segs[i])),
              child: Container(
                color: _seg == i ? kAccent.withValues(alpha: 0.15) : null,
                padding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 4,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${i + 1} · ${segs[i].name}',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${fmtMeters(segs[i].meters)} m',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: kAccent,
                          ),
                        ),
                      ],
                    ),
                    if (_seg == i)
                      Builder(
                        builder: (_) {
                          final sec = segmentSeconds(r.points, cum, segs[i]);
                          final kmh = sec > 0
                              ? segs[i].meters / sec * 3.6
                              : 0.0;
                          return Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'Đi hết ${sayDur(sec)} · nhịp ${fmtPace(kmh)} /km · '
                              '~${fmtThousands(stepsOf(segs[i].meters))} bước',
                              style: const TextStyle(
                                fontSize: 15,
                                color: Colors.white70,
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
            if (i < segs.length - 1)
              const Divider(height: 1, color: Colors.white12),
          ],
        ],
      ),
    );
  }

  void _skip() {
    _skipped = true;
    Enrich.cancel(_r.id);
    setState(() => _geoProgress = 'Đang dừng…');
  }

  /// Tra địa danh cho chuyến chưa có (đi lúc mất mạng, hoặc chuyến cũ).
  Future<void> _backfill() async {
    _skipped = false;
    final marks = await lookupRoute(
      _r.points,
      alive: () => mounted && !_skipped,
      progress: (n, t) =>
          setState(() => _geoProgress = 'Đang tra địa danh $n/$t…'),
    );
    if (!mounted) return;
    if (marks.isEmpty) {
      setState(() => _geoProgress = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Chưa tra được địa danh – kiểm tra kết nối mạng.'),
        ),
      );
      return;
    }
    final updated = _r.withPlaces(marks);
    await RideStore.save(updated);
    if (mounted) {
      setState(() {
        _r = updated;
        _geoProgress = null;
      });
    }
  }

  /// Nhãn bản đồ trong app: đủ mọi địa điểm, phóng to tới đâu hiện thêm tới đó
  List<MapLabel> _mapLabels(Ride r) => r.mode.isWalk
      ? [
          ...shareLabels(r),
          ...poiLabels(r.pois),
        ] // đi bộ: tên đường + số mét từng đoạn
      : [...mapLabels(r.places, r.latLngs, max: 10), ...poiLabels(r.pois)];

  /// Tự bổ sung tên đường (nếu thiếu) và địa điểm dọc đường (nếu chưa tìm)
  Future<void> _enrich() async {
    if (!Enrich.needed(_r)) return;
    final before = _r;
    final r = await Enrich.run(
      _r,
      progress: (m) {
        if (mounted) setState(() => _geoProgress = m);
      },
    );
    if (!mounted) return;
    setState(() {
      _r = r;
      _geoProgress = null;
    });
    _afterEnrich(before);
  }

  void _afterEnrich(Ride before) {}

  Widget _route(Ride r) => Container(
    margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: kPanel,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Lộ trình',
          style: TextStyle(color: kAccent, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        if (r.places.isEmpty) ...[
          Text(
            _geoProgress ??
                'Chuyến này chưa có địa danh (đi lúc mất mạng hoặc chuyến cũ).',
            style: const TextStyle(color: Colors.white70),
          ),
          if (_geoProgress == null)
            TextButton.icon(
              onPressed: _backfill,
              icon: const Icon(Icons.travel_explore),
              label: const Text('Tra địa danh'),
            ),
        ] else ...[
          Text(
            routeText(r.places, max: 8),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          if (streetsOf(r.places).isEmpty)
            _geoProgress == null
                ? TextButton.icon(
                    onPressed: _backfill,
                    icon: const Icon(Icons.travel_explore),
                    label: const Text('Tra lại để có tên đường'),
                  )
                : Text(
                    _geoProgress!,
                    style: const TextStyle(color: Colors.white70),
                  ),
          if (streetsOf(r.places).isNotEmpty && !r.mode.isWalk) ...[
            const SizedBox(height: 6),
            Text(
              'Các đoạn đường: ${routeSegments(r.latLngs, r.places).map((s) => '${s.name} ${fmtNum(s.meters / 1000)} km').join(' → ')}',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
          const SizedBox(height: 8),
          // đi bộ: các đoạn đã có ở thẻ trên, không liệt kê lại từng mốc
          if (!r.mode.isWalk)
            for (final m in r.places)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 92,
                      child: Text(
                        '${two(m.t.hour)}:${two(m.t.minute)} · '
                        '${r.mode.isWalk ? '${fmtMeters(m.km * 1000)} m' : '${fmtNum(m.km)} km'}',
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        [
                          shortStreet(m.street),
                          m.ward,
                          m.province,
                        ].where((s) => s.isNotEmpty).join(', '),
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ],
    ),
  );

  @override
  void initState() {
    super.initState();
    _loadApps();
    _enrich();
  }

  Future<void> _loadApps() async {
    final have = await Guard.installed([for (final a in socialApps) ...a.pkgs]);
    if (!mounted) return;
    setState(
      () => _apps = socialApps.where((a) => a.pkgs.any(have.contains)).toList(),
    );
  }

  void _share([SocialApp? a]) =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => ShareScreen(_r, target: a)));

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa chuyến đi này?'),
        content: Text(
          Link.on
              ? 'Chuyến đi sẽ bị xóa vĩnh viễn trên mọi máy.'
              : 'Chuyến đi sẽ bị xóa vĩnh viễn khỏi điện thoại.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await RideStore.delete(_r.id);
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final pts = r.latLngs;
    return Scaffold(
      appBar: AppBar(
        // chữ to: thu nhỏ cho vừa, không cắt đuôi
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(r.mode.isWalk ? 'Tổng kết đi bộ' : 'Tổng kết chuyến đi'),
        ),
        actions: [
          IconButton(
            tooltip: 'Xóa',
            onPressed: _delete,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          // Hàng nút chia sẻ ở trên cùng
          Container(
            color: kPanel,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(left: 4, bottom: 6),
                  child: Text(
                    'Chia sẻ lên mạng xã hội',
                    style: TextStyle(
                      color: kAccent,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final a in _apps)
                        _Quick(a.name, a.icon, a.color, () => _share(a)),
                      _Quick(
                        'Tuỳ chọn…',
                        Icons.ios_share,
                        const Color(0xFF3A3F47),
                        _share,
                      ),
                      _Quick(
                        'GPX',
                        Icons.route,
                        const Color(0xFF3A3F47),
                        () => Sharing.shareGpx(r),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (pts.length > 1)
            SizedBox(
              height: 260,
              child: Stack(
                children: [
                  FlutterMap(
                    mapController: _map,
                    options: MapOptions(
                      initialCameraFit: CameraFit.coordinates(
                        coordinates: pts,
                        padding: const EdgeInsets.all(32),
                      ),
                      interactionOptions: const InteractionOptions(
                        flags:
                            InteractiveFlag.pinchZoom |
                            InteractiveFlag.drag |
                            InteractiveFlag.doubleTapZoom,
                      ),
                    ),
                    children: [
                      const ZoomTiles(),
                      PolylineLayer(
                        polylines: [
                          if (_heart?.colored ?? false)
                            ..._heart!.lines()
                          else
                            Polyline(
                              points: pts,
                              strokeWidth: 5,
                              color: Colors.deepOrange,
                            ),
                          if (_seg != null && r.mode.isWalk)
                            Polyline(
                              points: segmentPoints(
                                pts,
                                cumulative(pts),
                                routeSegments(pts, r.places, walk: true)[_seg!],
                              ),
                              strokeWidth: 9,
                              color: kAccent,
                              borderStrokeWidth: 2,
                              borderColor: Colors.black,
                            ),
                        ],
                      ),
                      MapLabelLayer(
                        _mapLabels(r),
                        size: LabelSize.compact,
                        byZoom: true,
                        // chừa nút Phóng to
                        keepOut: const EdgeInsets.only(top: 48),
                      ),
                      if (_heart != null) _heart.peakLayer(),
                      osmAttribution(),
                    ],
                  ),
                  Positioned(
                    right: 8,
                    top: 8,
                    child: Material(
                      color: Colors.black87,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => RouteMapScreen(
                              '${r.mode.label} ${fmtDate(r.start)}',
                              pts,
                              _mapLabels(r),
                              heart: _heart,
                            ),
                          ),
                        ),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.fullscreen, color: Colors.white),
                              SizedBox(width: 4),
                              Text(
                                'Phóng to',
                                style: TextStyle(color: Colors.white),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (_heart?.colored ?? false)
            Container(
              color: kPanel,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: _heart!.legend(),
            ),
          if (r.heart != null) HeartCard(r.heart!, walk: r.mode.isWalk),
          if (_geoProgress != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _geoProgress!,
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ),
                  TextButton(
                    onPressed: _skipped ? null : _skip,
                    child: const Text('Bỏ qua'),
                  ),
                ],
              ),
            ),
          if (r.mode.isWalk) _walkSegments(r),
          _route(r),
          if (r.weather != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: kPanel,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Thời tiết lúc đạp',
                    style: TextStyle(
                      color: kAccent,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  WeatherText(r, fontSize: 15, oneLine: false),
                  const SizedBox(height: 4),
                  const Text(
                    'Open-Meteo, số liệu cả khu vực – có thể lệch 1–2° so với trên đường.',
                    style: TextStyle(color: Colors.white38, fontSize: 11),
                  ),
                ],
              ),
            ),
          if ((r.pois ?? const []).isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Text(
                'Địa điểm dọc đường: ${r.pois!.take(12).map((p) => '${p.icon} ${p.name}').join(' · ')}',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ),
          const SizedBox(height: 16),
          ShareCard(r),
        ],
      ),
    );
  }
}

class _Quick extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  const _Quick(this.label, this.icon, this.color, this.onTap);
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: SizedBox(
      width: 76,
      child: Column(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: color,
            child: Icon(icon, color: Colors.white),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    ),
  );
}
