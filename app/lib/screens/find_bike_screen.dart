import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../format.dart';
import '../guard.dart';
import '../places.dart';
import '../tracker.dart';
import '../widgets.dart';

/// Bản đồ chỉ chỗ đỗ xe, vị trí của bạn, khoảng cách; gần thì thêm tín hiệu Bluetooth.
class FindBikeScreen extends StatefulWidget {
  const FindBikeScreen({super.key});
  @override
  State<FindBikeScreen> createState() => _FindBikeScreenState();
}

class _FindBikeScreenState extends State<FindBikeScreen> {
  final g = Guard.i;
  final _map = MapController();
  LatLng? _me = Tracker.i.current;
  StreamSubscription<Position>? _sub;
  Place? _parkPlace; // địa danh chỗ đỗ
  String _parkKey = '';

  void _lookupPark(double lat, double lng) {
    final key = '$lat,$lng';
    if (key == _parkKey) return;
    _parkKey = key;
    _parkPlace = null;
    Geo.lookup(lat, lng).then((p) {
      if (mounted && _parkKey == key) setState(() => _parkPlace = p);
    });
  }

  @override
  void initState() {
    super.initState();
    _sub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 2),
    ).listen((p) {
      if (mounted) setState(() => _me = LatLng(p.latitude, p.longitude));
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _here() async {
    final me = _me;
    if (me == null) return;
    await g.setPark(me.latitude, me.longitude);
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Đã lưu vị trí hiện tại làm chỗ đỗ xe.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: g,
      builder: (context, _) {
        final lat = g.parkLat, lng = g.parkLng, at = g.parkTime;
        final bike = lat == null || lng == null ? null : LatLng(lat, lng);
        if (lat != null && lng != null) _lookupPark(lat, lng);
        final pp = _parkPlace;
        final me = _me;
        final dist = bike != null && me != null
            ? Geolocator.distanceBetween(me.latitude, me.longitude, bike.latitude, bike.longitude)
            : null;
        final r = g.rssi;
        return Scaffold(
          appBar: AppBar(title: const Text('Tìm xe')),
          body: Column(children: [
            Expanded(
              child: bike == null
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Text(
                            'Chưa có vị trí đỗ xe.\nVị trí được lưu khi bạn bật canh xe, '
                            'hoặc bấm "Lưu chỗ này" bên dưới khi đang đứng cạnh xe.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white60)),
                      ),
                    )
                  : FlutterMap(
                      mapController: _map,
                      options: MapOptions(
                        initialCameraFit: me == null
                            ? null
                            : CameraFit.coordinates(
                                coordinates: [bike, me],
                                padding: const EdgeInsets.all(60),
                                maxZoom: 18),
                        initialCenter: bike,
                        initialZoom: 17,
                      ),
                      children: [
                        osmTiles(),
                        if (me != null)
                          PolylineLayer(polylines: [
                            Polyline(points: [me, bike], strokeWidth: 3, color: Colors.white54),
                          ]),
                        MarkerLayer(markers: [
                          Marker(
                            point: bike,
                            width: 44,
                            height: 44,
                            child: Container(
                              decoration: BoxDecoration(
                                  color: kDanger,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 3)),
                              child: const Icon(Icons.pedal_bike, color: Colors.white, size: 22),
                            ),
                          ),
                          if (me != null)
                            Marker(
                              point: me,
                              width: 24,
                              height: 24,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: kAccent,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.black, width: 4),
                                ),
                              ),
                            ),
                        ]),
                        osmAttribution(),
                      ],
                    ),
            ),
            Container(
              color: kBg,
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (dist != null)
                  Text(
                      dist < 1000
                          ? 'Cách xe ${dist.round()} m'
                          : 'Cách xe ${fmtNum(dist / 1000)} km',
                      style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
                if (pp != null)
                  Text('Xe đỗ ở: ${[shortStreet(pp.street), pp.ward].where((x) => x.isNotEmpty).join(', ')}',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                if (at != null)
                  Text('Đỗ lúc ${two(at.hour)}:${two(at.minute)}, ${two(at.day)}/${two(at.month)}',
                      style: const TextStyle(color: Colors.white60)),
                if (g.linked && r != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('Bluetooth: ${distWord(r)} ${distText(r)}',
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w700, color: kAccent)),
                  ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                      onPressed: bike == null
                          ? null
                          : () => launchUrl(
                              Uri.parse('https://www.google.com/maps/dir/?api=1'
                                  '&destination=${bike.latitude},${bike.longitude}&travelmode=walking'),
                              mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.directions_walk),
                      label: const Text('Chỉ đường'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                      onPressed: me == null ? null : _here,
                      icon: const Icon(Icons.push_pin_outlined),
                      label: const Text('Lưu chỗ này'),
                    ),
                  ),
                ]),
              ]),
            ),
          ]),
        );
      },
    );
  }
}
