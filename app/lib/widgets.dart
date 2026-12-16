import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'format.dart';
import 'models.dart';

const kAccent = Color(0xFFFFD400); // vàng tín hiệu
const kBg = Color(0xFF0E1013); // nhựa đường
const kPanel = Color(0xFF1A1D22);
const kStart = Color(0xFF2ED573);
const kDanger = Color(0xFFFF4757);

TileLayer osmTiles() => TileLayer(
      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      userAgentPackageName: 'com.hanhtrinh.hanh_trinh',
    );

Widget osmAttribution() => const SimpleAttributionWidget(
      source: Text('© OpenStreetMap'),
      backgroundColor: Colors.black54,
    );

class Stat extends StatelessWidget {
  final String label, value, unit;
  const Stat(this.label, this.value, [this.unit = '']);

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: const TextStyle(fontSize: 13, color: Colors.white60)),
          const SizedBox(height: 2),
          Text.rich(
            TextSpan(children: [
              TextSpan(text: value),
              if (unit.isNotEmpty)
                TextSpan(
                    text: ' $unit',
                    style: const TextStyle(fontSize: 13, color: Colors.white60)),
            ]),
            style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()]),
            maxLines: 1,
          ),
        ],
      );
}

/// Vẽ đường đi (không cần bản đồ) cho ảnh chia sẻ.
class RoutePainter extends CustomPainter {
  final List<LatLng> pts;
  RoutePainter(this.pts);

  @override
  void paint(Canvas canvas, Size size) {
    if (pts.length < 2) return;
    final lat0 = pts.first.latitude * pi / 180;
    final xs = pts.map((p) => p.longitude * cos(lat0)).toList();
    final ys = pts.map((p) => -p.latitude).toList();
    final minX = xs.reduce(min), maxX = xs.reduce(max);
    final minY = ys.reduce(min), maxY = ys.reduce(max);
    final w = max(maxX - minX, 1e-6), h = max(maxY - minY, 1e-6);
    const pad = 20.0;
    final scale = min((size.width - 2 * pad) / w, (size.height - 2 * pad) / h);
    final ox = (size.width - w * scale) / 2, oy = (size.height - h * scale) / 2;
    Offset at(int i) => Offset(ox + (xs[i] - minX) * scale, oy + (ys[i] - minY) * scale);

    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = kAccent.withValues(alpha: 0.25)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round);
    canvas.drawPath(
        path,
        Paint()
          ..color = kAccent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round);
    canvas.drawCircle(at(0), 8, Paint()..color = kStart);
    canvas.drawCircle(at(pts.length - 1), 8, Paint()..color = kDanger);
  }

  @override
  bool shouldRepaint(RoutePainter old) => old.pts != pts;
}

/// Ảnh tổng kết để chia sẻ lên mạng xã hội.
class ShareCard extends StatelessWidget {
  final Ride ride;
  const ShareCard(this.ride, {super.key});

  @override
  Widget build(BuildContext context) {
    final r = ride;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF15181D), Color(0xFF0A0B0D)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(r.mode == VehicleMode.bike ? Icons.directions_bike : Icons.two_wheeler,
                color: kAccent),
            const SizedBox(width: 8),
            Text('HÀNH TRÌNH • ${r.mode.label}',
                style: const TextStyle(fontWeight: FontWeight.w800, color: kAccent)),
          ]),
          const SizedBox(height: 4),
          Text(fmtDate(r.start), style: const TextStyle(color: Colors.white60, fontSize: 13)),
          AspectRatio(
            aspectRatio: 1.5,
            child: CustomPaint(painter: RoutePainter(r.latLngs)),
          ),
          Text.rich(TextSpan(children: [
            TextSpan(
                text: fmtKm(r.distanceM),
                style: const TextStyle(fontSize: 52, fontWeight: FontWeight.w900, height: 1)),
            const TextSpan(text: ' km', style: TextStyle(fontSize: 20, color: Colors.white60)),
          ])),
          const SizedBox(height: 16),
          Wrap(spacing: 24, runSpacing: 12, children: [
            Stat('Thời gian', fmtDur(r.movingSec)),
            Stat('Trung bình', fmtNum(r.avgKmh), 'km/h'),
            Stat('Tối đa', fmtNum(r.maxKmh), 'km/h'),
            Stat('Leo dốc', '${r.elevGain.round()}', 'm'),
            if (r.mode == VehicleMode.bike) Stat('Calo', '${r.kcal.round()}', 'kcal'),
          ]),
        ],
      ),
    );
  }
}
