import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'heart.dart';
import 'places.dart' show LabelKind, MapLabel;
import 'segments.dart' show Segment, cumulative, pointAt, segmentPoints;

/// Một khúc đường cùng mức gắng sức, tính bằng mét trên đường đã đi.
/// zone null = dây đeo mất tín hiệu.
typedef HeartSpan = ({double from, double to, HrZone? zone});

/// Chia đường đi dài [total] mét thành từng khúc theo mức nhịp tim.
/// Lấy trung bình khoảng 30 giây và gộp khúc quá ngắn để đường không bị vằn vện.
/// Rỗng khi chuyến không có quãng đường (bản 1.17.0) hoặc chưa có năm sinh.
List<HeartSpan> heartSpans(HrLog log, double total) {
  final p = log.points;
  if (p.length < 2 || p.last.m <= 0 || log.maxHr <= 0 || total <= 0) {
    return const [];
  }
  HrZone? zoneAt(int i) {
    var sum = 0, n = 0;
    var near = false; // có nhịp trong khoảng 10 giây quanh đây
    for (var k = max(0, i - 3); k <= min(p.length - 1, i + 3); k++) {
      if (p[k].bpm <= 0) continue;
      sum += p[k].bpm;
      n++;
      near |= (k - i).abs() <= 2;
    }
    return near ? HrZone.of((sum / n).round(), log.maxHr) : null;
  }

  // quãng đường lúc ghi và độ dài đường vẽ lệch nhau chút ít
  final scale = total / p.last.m;
  final raw = <HeartSpan>[];
  for (var i = 0; i < p.length - 1; i++) {
    final z = zoneAt(i), to = p[i + 1].m * scale;
    final from = raw.isEmpty ? 0.0 : raw.last.to;
    if (to <= from) continue;
    if (raw.isNotEmpty && raw.last.zone == z) {
      raw.last = (from: raw.last.from, to: to, zone: z);
    } else {
      raw.add((from: from, to: to, zone: z));
    }
  }
  final least = max(30, total * 0.015);
  final out = <HeartSpan>[];
  for (final s in raw) {
    if (out.isNotEmpty && (s.to - s.from < least || out.last.zone == s.zone)) {
      out.last = (from: out.last.from, to: s.to, zone: out.last.zone);
    } else {
      out.add(s);
    }
  }
  return out;
}

/// Chỗ nhịp tim cao nhất, tính bằng mét trên đường đã đi; null khi không rõ
double? heartPeakAt(HrLog log, double total) {
  final p = log.points;
  if (p.isEmpty || p.last.m <= 0) return null;
  final top = p.reduce((a, b) => b.hi > a.hi ? b : a);
  return top.hi <= 0 ? null : min(total, top.m * total / p.last.m);
}

/// Đường đi tô màu theo nhịp tim, dùng chung cho bản đồ nhỏ và bản đồ phóng to
class HeartRoute {
  static const lostColor = Color(0xFF8A8F98);

  final List<LatLng> pts;
  final List<HeartSpan> spans;
  final int peak;
  final LatLng? peakAt;
  final List<List<LatLng>> _parts;

  HeartRoute._(this.pts, this.spans, this.peak, this.peakAt, this._parts);

  factory HeartRoute(List<LatLng> pts, HrLog log) {
    if (pts.length < 2) return HeartRoute._(pts, const [], 0, null, const []);
    final cum = cumulative(pts), total = cum.last;
    final spans = heartSpans(log, total);
    final at = heartPeakAt(log, total);
    return HeartRoute._(
      pts,
      spans,
      log.peak,
      at == null ? null : pointAt(pts, cum, at),
      [
        for (final s in spans)
          segmentPoints(pts, cum, Segment('', s.from, s.to, pts.first)),
      ],
    );
  }

  bool get colored => spans.isNotEmpty;

  /// Từng khúc đường kèm màu
  List<(List<LatLng>, Color)> get parts => [
    for (var i = 0; i < spans.length; i++)
      (_parts[i], spans[i].zone?.color ?? lostColor),
  ];

  /// Nhãn ♥ cho ảnh chia sẻ (bộ xếp nhãn tự tránh đường đi và chữ khác)
  MapLabel? get peakLabel => peakAt == null || peak <= 0
      ? null
      : MapLabel(peakAt!, '$peak', LabelKind.heart);

  List<Polyline> lines({double width = 6}) => [
    Polyline(points: pts, strokeWidth: width * 1.5, color: Colors.black54),
    for (final (p, c) in parts)
      Polyline(points: p, strokeWidth: width, color: c),
  ];

  /// Dấu ♥ kèm số ở chỗ nhịp cao nhất; ô số quay vào giữa bản đồ cho khỏi bị cắt
  Widget peakLayer() {
    final at = peakAt;
    if (at == null || peak <= 0) return const SizedBox.shrink();
    final lats = pts.map((p) => p.latitude);
    final upper = at.latitude > (lats.reduce(min) + lats.reduce(max)) / 2;
    final dot = Container(
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFFD90429), width: 4),
      ),
    );
    final pill = Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: const Color(0xFFD90429),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.favorite, color: Colors.white, size: 15),
          const SizedBox(width: 4),
          Text(
            '$peak',
            textScaler: TextScaler.noScaling,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 17,
              height: 1,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
    // hộp 120×100, tâm hộp nằm đúng chỗ nhịp cao nhất
    return MarkerLayer(
      markers: [
        Marker(
          point: at,
          width: 120,
          height: 100,
          child: IgnorePointer(
            child: Stack(
              children: [
                Align(child: dot),
                Align(
                  alignment: upper
                      ? Alignment.bottomCenter
                      : Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: pill,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Nghĩa từng màu, đặt dưới bản đồ
  Widget legend() {
    Widget one(String t, Color c) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 20,
          height: 7,
          decoration: BoxDecoration(
            color: c,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 6),
        Text(t, style: const TextStyle(fontSize: 14)),
      ],
    );
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 16,
      runSpacing: 4,
      children: [
        for (final z in HrZone.values) one(z.label, z.color),
        if (spans.any((s) => s.zone == null)) one('Mất tín hiệu', lostColor),
      ],
    );
  }
}
