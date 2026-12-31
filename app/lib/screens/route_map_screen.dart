import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../heart_map.dart';
import '../places.dart';
import '../widgets.dart';

/// Bản đồ toàn màn hình, dùng như Google Maps: nhìn rộng chỉ có đường đi và địa danh chính;
/// phóng to dần thì hiện tên đường, rồi trường, chùa, cây xăng, rồi quán xá.
class RouteMapScreen extends StatefulWidget {
  final String title;
  final List<LatLng> pts;
  final List<MapLabel> labels;
  /// Có thì tô màu đường theo nhịp tim
  final HeartRoute? heart;
  const RouteMapScreen(this.title, this.pts, this.labels, {this.heart, super.key});
  @override
  State<RouteMapScreen> createState() => _RouteMapScreenState();
}

class _RouteMapScreenState extends State<RouteMapScreen> {
  final _map = MapController();
  bool _labelsOn = true;

  CameraFit get _fit =>
      CameraFit.coordinates(coordinates: widget.pts, padding: const EdgeInsets.all(40), maxZoom: 17);

  HeartRoute? get heart => widget.heart;

  void _zoom(double by) {
    final c = _map.camera;
    _map.move(c.center, (c.zoom + by).clamp(3, 19).toDouble());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              tooltip: _labelsOn ? 'Ẩn tên' : 'Hiện tên',
              onPressed: () => setState(() => _labelsOn = !_labelsOn),
              icon: Icon(Icons.label_outline, color: _labelsOn ? kAccent : null),
            ),
          ],
        ),
        body: Stack(children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCameraFit: _fit,
              minZoom: 3,
              maxZoom: 19,
              interactionOptions:
                  const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
            ),
            children: [
              _labelsOn ? const ZoomTiles() : osmTiles(),
              PolylineLayer(polylines: [
                if (heart?.colored ?? false)
                  ...heart!.lines(width: 7)
                else ...[
                  Polyline(points: widget.pts, strokeWidth: 8, color: Colors.black45),
                  Polyline(points: widget.pts, strokeWidth: 5, color: const Color(0xFFFF6B00)),
                ],
              ]),
              if (_labelsOn) MapLabelLayer(widget.labels, byZoom: true),
              if (heart != null) heart!.peakLayer(),
              if (_labelsOn) const _ZoomHint(),
              osmAttribution(),
            ],
          ),
          Positioned(
            right: 12,
            bottom: 48,
            child: Column(children: [
              _RoundButton(Icons.add, 'Phóng to', () => _zoom(1)),
              const SizedBox(height: 10),
              _RoundButton(Icons.remove, 'Thu nhỏ', () => _zoom(-1)),
              const SizedBox(height: 10),
              _RoundButton(Icons.fit_screen, 'Xem cả cung đường', () => _map.fitCamera(_fit)),
            ]),
          ),
        ]),
      );
}

/// Gợi ý nhỏ ở đầu bản đồ khi còn đang nhìn rộng
class _ZoomHint extends StatelessWidget {
  const _ZoomHint();
  @override
  Widget build(BuildContext context) {
    if (MapCamera.of(context).zoom >= kStreetZoom) return const SizedBox.shrink();
    return const IgnorePointer(
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.only(top: 10),
          child: DecoratedBox(
            decoration: BoxDecoration(
                color: Color(0xCC000000), borderRadius: BorderRadius.all(Radius.circular(16))),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text('Phóng to để xem tên đường, địa điểm',
                  style: TextStyle(color: Colors.white, fontSize: 13)),
            ),
          ),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  const _RoundButton(this.icon, this.tip, this.onTap);
  @override
  Widget build(BuildContext context) => Material(
        color: kPanel,
        shape: const CircleBorder(),
        elevation: 4,
        child: IconButton(
          tooltip: tip,
          iconSize: 28,
          padding: const EdgeInsets.all(12),
          onPressed: onTap,
          icon: Icon(icon, color: Colors.white),
        ),
      );
}
