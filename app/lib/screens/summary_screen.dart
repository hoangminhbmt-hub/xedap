import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../format.dart';
import '../places.dart';
import '../guard.dart';
import '../models.dart';
import '../sharing.dart';
import '../storage.dart';
import '../widgets.dart';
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

  /// Tra địa danh cho chuyến chưa có (đi lúc mất mạng, hoặc chuyến cũ): lấy mẫu mỗi ~500 m.
  Future<void> _backfill() async {
    final pts = _r.points;
    if (pts.isEmpty) return;
    final samples = <(int, double)>[(0, 0)];
    var d = 0.0, lastD = 0.0;
    for (var i = 1; i < pts.length; i++) {
      d += Geolocator.distanceBetween(pts[i - 1].lat, pts[i - 1].lng, pts[i].lat, pts[i].lng);
      if (d - lastD >= 500 || i == pts.length - 1) {
        samples.add((i, d));
        lastD = d;
      }
    }
    final step = samples.length > 60 ? samples.length / 60 : 1.0; // tối đa ~60 lần tra
    final picked = [for (var k = 0.0; k < samples.length; k += step) samples[k.floor()]];
    if (picked.last != samples.last) picked.add(samples.last);
    final marks = <PlaceMark>[];
    for (var n = 0; n < picked.length; n++) {
      if (!mounted) return;
      setState(() => _geoProgress = 'Đang tra địa danh ${n + 1}/${picked.length}…');
      final (i, dist) = picked[n];
      final p = pts[i];
      final r = await Geo.lookup(p.lat, p.lng);
      if (r == null) continue;
      if (marks.isNotEmpty && marks.last.ward == r.ward && marks.last.province == r.province) continue;
      marks.add(PlaceMark(r.ward, r.province, dist / 1000, p.lat, p.lng, p.time));
    }
    if (!mounted) return;
    if (marks.isEmpty) {
      setState(() => _geoProgress = null);
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Chưa tra được địa danh – kiểm tra kết nối mạng.')));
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

  Widget _route(Ride r) => Container(
        margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: kPanel, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Lộ trình', style: TextStyle(color: kAccent, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          if (r.places.isEmpty) ...[
            Text(_geoProgress ?? 'Chuyến này chưa có địa danh (đi lúc mất mạng hoặc chuyến cũ).',
                style: const TextStyle(color: Colors.white70)),
            if (_geoProgress == null)
              TextButton.icon(
                onPressed: _backfill,
                icon: const Icon(Icons.travel_explore),
                label: const Text('Tra địa danh'),
              ),
          ] else ...[
            Text(routeText(r.places, max: 8),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            for (final m in r.places)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(
                    width: 92,
                    child: Text('${two(m.t.hour)}:${two(m.t.minute)} · ${fmtNum(m.km)} km',
                        style: const TextStyle(color: Colors.white60, fontSize: 13)),
                  ),
                  Expanded(
                    child: Text([m.ward, m.province].where((s) => s.isNotEmpty).join(', '),
                        style: const TextStyle(fontSize: 14)),
                  ),
                ]),
              ),
          ],
        ]),
      );

  @override
  void initState() {
    super.initState();
    _loadApps();
  }

  Future<void> _loadApps() async {
    final have = await Guard.installed([for (final a in socialApps) ...a.pkgs]);
    if (!mounted) return;
    setState(() => _apps = socialApps.where((a) => a.pkgs.any(have.contains)).toList());
  }

  void _share([SocialApp? a]) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => ShareScreen(_r, target: a)));

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa chuyến đi này?'),
        content: const Text('Chuyến đi sẽ bị xóa vĩnh viễn khỏi điện thoại.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Xóa')),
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
        title: const Text('Tổng kết chuyến đi'),
        actions: [
          IconButton(
              tooltip: 'Xóa', onPressed: _delete, icon: const Icon(Icons.delete_outline)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          // Hàng nút chia sẻ ở trên cùng
          Container(
            color: kPanel,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Padding(
                padding: EdgeInsets.only(left: 4, bottom: 6),
                child: Text('Chia sẻ lên mạng xã hội',
                    style: TextStyle(color: kAccent, fontWeight: FontWeight.w800)),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final a in _apps)
                    _Quick(a.name, a.icon, a.color, () => _share(a)),
                  _Quick('Tuỳ chọn…', Icons.ios_share, const Color(0xFF3A3F47), _share),
                  _Quick('GPX', Icons.route, const Color(0xFF3A3F47),
                      () => Sharing.shareGpx(r)),
                ]),
              ),
            ]),
          ),
          if (pts.length > 1)
            SizedBox(
              height: 240,
              child: FlutterMap(
                options: MapOptions(
                  initialCameraFit: CameraFit.coordinates(
                      coordinates: pts, padding: const EdgeInsets.all(32)),
                  interactionOptions: const InteractionOptions(
                      flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag),
                ),
                children: [
                  osmTiles(),
                  PolylineLayer(polylines: [
                    Polyline(points: pts, strokeWidth: 5, color: Colors.deepOrange),
                  ]),
                  MarkerLayer(markers: [
                    for (final m in r.places)
                      Marker(
                        point: LatLng(m.lat, m.lng),
                        width: 130,
                        height: 26,
                        alignment: Alignment.topCenter,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.75),
                                borderRadius: BorderRadius.circular(8)),
                            child: Text(shortPlace(m.ward.isNotEmpty ? m.ward : m.province),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                          ),
                        ),
                      ),
                  ]),
                  osmAttribution(),
                ],
              ),
            ),
          _route(r),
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
          child: Column(children: [
            CircleAvatar(radius: 24, backgroundColor: color, child: Icon(icon, color: Colors.white)),
            const SizedBox(height: 4),
            Text(label, style: const TextStyle(fontSize: 12), textAlign: TextAlign.center),
          ]),
        ),
      );
}
