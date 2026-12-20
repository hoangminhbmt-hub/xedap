import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../format.dart';
import '../models.dart';
import '../places.dart';
import '../poi.dart';
import '../widgets.dart';

enum _Period { all, d30, year }

/// Bản đồ tổng hợp: mọi cung đường đã đi chồng lên nhau, kèm thống kê nơi đã qua.
class AllRoutesScreen extends StatefulWidget {
  final List<Ride> rides;
  const AllRoutesScreen(this.rides, {super.key});
  @override
  State<AllRoutesScreen> createState() => _AllRoutesScreenState();
}

class _AllRoutesScreenState extends State<AllRoutesScreen> {
  VehicleMode? _mode; // null = cả hai
  _Period _period = _Period.all;
  bool _labels = true;

  List<Ride> get _rides {
    final now = DateTime.now();
    return widget.rides.where((r) {
      if (_mode != null && r.mode != _mode) return false;
      return switch (_period) {
        _Period.all => true,
        _Period.d30 => now.difference(r.start).inDays < 30,
        _Period.year => r.start.year == now.year,
      };
    }).toList();
  }

  /// Bớt điểm cho bản đồ nhẹ (tối đa ~400 điểm mỗi chuyến)
  static List<LatLng> _thin(Ride r) {
    final p = r.latLngs;
    if (p.length <= 400) return p;
    final step = p.length / 400;
    return [for (var k = 0.0; k < p.length; k += step) p[k.floor()], p.last];
  }

  @override
  Widget build(BuildContext context) {
    final rides = _rides;
    final routes = [
      for (final r in rides)
        if (r.points.length > 1) (r.mode, _thin(r)),
    ];
    final all = [for (final x in routes) ...x.$2];

    // Thống kê nơi đã qua (giữ thứ tự lần đầu đến)
    final wards = <String, PlaceMark>{},
        provinces = <String>{},
        streets = <String>{};
    for (final r in rides.reversed) {
      for (final m in r.places) {
        if (m.ward.isNotEmpty) wards.putIfAbsent(shortPlace(m.ward), () => m);
        if (m.province.isNotEmpty) provinces.add(shortPlace(m.province));
        final st = shortStreet(m.street);
        if (st.isNotEmpty) streets.add(st);
      }
    }
    final noPlaces = rides
        .where((r) => r.places.isEmpty && r.points.length > 1)
        .length;
    final km = rides.fold(0.0, (a, r) => a + r.distanceM) / 1000;
    final labels = [
      for (final e in wards.entries)
        MapLabel(LatLng(e.value.lat, e.value.lng), e.key, LabelKind.mid),
      // địa điểm nổi bật (mức 1–2) của mọi chuyến
      ...poiLabels(
        [for (final r in rides) ...?r.pois?.where((p) => p.prio <= 3)]
          ..sort((a, b) => a.prio.compareTo(b.prio)),
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Bản đồ các cung đường'),
        actions: [
          IconButton(
            tooltip: _labels ? 'Ẩn tên' : 'Hiện tên',
            onPressed: () => setState(() => _labels = !_labels),
            icon: Icon(Icons.label_outline, color: _labels ? kAccent : null),
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Row(
              children: [
                for (final (v, t) in [
                  (null, 'Tất cả'),
                  for (final m in modesShown) (m, m.label),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(t),
                      selected: _mode == v,
                      onSelected: (_) => setState(() => _mode = v),
                    ),
                  ),
                const SizedBox(width: 10),
                for (final (v, t) in [
                  (_Period.all, 'Mọi lúc'),
                  (_Period.d30, '30 ngày'),
                  (_Period.year, 'Năm nay'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(t),
                      selected: _period == v,
                      onSelected: (_) => setState(() => _period = v),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: all.length < 2
                ? const Center(
                    child: Text(
                      'Chưa có chuyến nào trong mục đã chọn.',
                      style: TextStyle(color: Colors.white60),
                    ),
                  )
                : FlutterMap(
                    key: ValueKey('${_mode?.name}-${_period.name}'),
                    options: MapOptions(
                      initialCameraFit: CameraFit.coordinates(
                        coordinates: all,
                        padding: const EdgeInsets.all(36),
                        maxZoom: 16,
                      ),
                    ),
                    children: [
                      _labels ? const ZoomTiles() : osmTiles(),
                      PolylineLayer(
                        polylines: [
                          for (final (mode, pts) in routes)
                            Polyline(
                              points: pts,
                              strokeWidth: 4,
                              color: (switch (mode) {
                                VehicleMode.bike => kAccent,
                                VehicleMode.moto => const Color(0xFFFF6B00),
                                VehicleMode.walk => const Color(0xFF3DDC84),
                              }).withValues(alpha: 0.75),
                            ),
                        ],
                      ),
                      if (_labels) MapLabelLayer(labels, byZoom: true),
                      osmAttribution(),
                    ],
                  ),
          ),
          Container(
            width: double.infinity,
            color: kPanel,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 22,
                  runSpacing: 8,
                  children: [
                    Stat('Chuyến', '${rides.length}'),
                    Stat('Tổng', fmtNum(km), 'km'),
                    Stat('Phường/xã', '${wards.length}'),
                    Stat('Tỉnh/thành', '${provinces.length}'),
                    Stat('Con đường', '${streets.length}'),
                  ],
                ),
                if (wards.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Đã đi qua: ${wards.keys.join(', ')}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ],
                if (noPlaces > 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    '$noPlaces chuyến chưa có địa danh – mở chuyến đó, bấm "Tra địa danh" để tính vào thống kê.',
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ],
                const SizedBox(height: 4),
                const Row(
                  children: [
                    Icon(Icons.horizontal_rule, color: kAccent),
                    Text(' Xe đạp   ', style: TextStyle(fontSize: 12)),
                    Icon(Icons.horizontal_rule, color: Color(0xFFFF6B00)),
                    Text(' Xe máy', style: TextStyle(fontSize: 12)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
