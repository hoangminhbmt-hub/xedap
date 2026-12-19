import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../forecast.dart' show hm;
import '../weather.dart' show getJson;
import '../widgets.dart';

/// Ra-đa mưa RainViewer (miễn phí): mây mưa 2 giờ qua, mỗi 10 phút một ảnh, chạy lặp lại để
/// thấy mưa đang kéo về hướng nào. RainViewer chỉ có tới mức phóng 7 (nhìn cả vùng, cỡ một tỉnh).
class RadarScreen extends StatefulWidget {
  final double lat, lng;
  const RadarScreen({super.key, required this.lat, required this.lng});
  @override
  State<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends State<RadarScreen> {
  String? _host, _error;
  List<(DateTime, String)> _frames = const [];
  int _i = 0, _tick = 0;
  bool _play = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final j = await getJson(
      Uri.https('api.rainviewer.com', '/public/weather-maps.json'),
    );
    if (!mounted) return;
    final past = (j?['radar']?['past'] as List?) ?? const [];
    if (j == null || past.isEmpty) {
      setState(() => _error = 'Không tải được ra-đa (mất mạng?).');
      return;
    }
    setState(() {
      _host = j['host'] as String;
      _frames = [
        for (final f in past)
          (
            DateTime.fromMillisecondsSinceEpoch((f['time'] as int) * 1000),
            f['path'] as String,
          ),
      ];
      _i = _frames.length - 1;
      _tick = _i;
    });
    _timer = Timer.periodic(const Duration(milliseconds: 700), (_) {
      if (!_play || _frames.isEmpty || !mounted) return;
      // dừng thêm 3 nhịp ở ảnh mới nhất rồi chạy lại từ đầu
      _tick = (_tick + 1) % (_frames.length + 3);
      setState(() => _i = min(_tick, _frames.length - 1));
    });
  }

  @override
  Widget build(BuildContext context) {
    final here = LatLng(widget.lat, widget.lng);
    final frames = _frames;
    final cur = frames.isEmpty ? null : frames[_i];
    final ago = cur == null ? 0 : DateTime.now().difference(cur.$1).inMinutes;
    return Scaffold(
      appBar: AppBar(title: const Text('Ra-đa mưa')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  FlutterMap(
                    options: MapOptions(
                      initialCenter: here,
                      initialZoom: 7,
                      minZoom: 4,
                      maxZoom: 9,
                      interactionOptions: const InteractionOptions(
                        flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag,
                      ),
                    ),
                    children: [
                      osmTiles(),
                      // mọi khung ảnh đều nạp sẵn, chỉ hiện khung đang chọn – chạy mượt, không chớp
                      if (_host != null)
                        for (var k = 0; k < frames.length; k++)
                          Opacity(
                            key: ValueKey(frames[k].$2),
                            opacity: k == _i ? 0.75 : 0,
                            child: TileLayer(
                              urlTemplate:
                                  '$_host${frames[k].$2}/256/{z}/{x}/{y}/2/1_1.png',
                              maxNativeZoom: 7,
                              userAgentPackageName: 'com.hanhtrinh.hanh_trinh',
                            ),
                          ),
                      CircleLayer(
                        circles: [
                          CircleMarker(
                            point: here,
                            radius: 9,
                            color: kAccent,
                            borderColor: Colors.black,
                            borderStrokeWidth: 2,
                          ),
                        ],
                      ),
                      const SimpleAttributionWidget(
                        source: Text('Ra-đa © RainViewer · Bản đồ © Esri, OSM'),
                        backgroundColor: Colors.black54,
                      ),
                    ],
                  ),
                  if (_error != null)
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        color: Colors.black87,
                        child: Text(
                          _error!,
                          style: const TextStyle(fontSize: 16),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    cur == null
                        ? 'Đang tải ra-đa…'
                        : 'Lúc ${hm(cur.$1)}${ago <= 15 ? ' (mới nhất)' : ' – cách đây $ago phút'}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Text(
                    'Chấm vàng là chỗ bạn. Xanh nhạt: mưa nhỏ · vàng, đỏ: mưa to. '
                    'Xem mưa 2 giờ qua kéo về hướng nào để đoán mưa sắp tới.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: Colors.white70),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 54,
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: frames.isEmpty
                          ? null
                          : () => setState(() => _play = !_play),
                      icon: Icon(_play ? Icons.pause : Icons.play_arrow),
                      label: Text(
                        _play ? 'Dừng' : 'Chạy lại',
                        style: const TextStyle(fontSize: 18),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
