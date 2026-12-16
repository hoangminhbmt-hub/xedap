import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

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
      .push(MaterialPageRoute(builder: (_) => ShareScreen(widget.ride, target: a)));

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
      await RideStore.delete(widget.ride.id);
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.ride;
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
                  osmAttribution(),
                ],
              ),
            ),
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
