import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show Distance, LatLng, LengthUnit;

import 'places.dart' show MapLabel, LabelKind;

import 'format.dart';
import 'models.dart';

const kAccent = Color(0xFFFFD400); // vàng tín hiệu
const kBg = Color(0xFF0E1013); // nhựa đường
const kPanel = Color(0xFF1A1D22);
const kStart = Color(0xFF2ED573);
const kDanger = Color(0xFFFF4757);

/// Bản đồ nền CARTO Voyager (dữ liệu OpenStreetMap). Không dùng thẳng tile.openstreetmap.org
/// vì một số nhà mạng (VNPT) chặn tên miền openstreetmap.org.
/// [retina]: ô ảnh 512 px cho ảnh chia sẻ nét; [provider]: để biết khi nào tải xong.
/// Bản đồ nền: Esri World Street Map (tên đường tiếng Việt, nhanh); ô nào lỗi thì lấy từ
/// máy chủ OpenStreetMap Đức. (CARTO đã đòi khoá API từ 12/2026; openstreetmap.org bị VNPT chặn.)
/// [retina] giữ để tương thích – hai nguồn này không có ô @2x.
/// [noText]: nền xám nhạt KHÔNG in chữ (Esri Light Gray Base) – dùng khi app tự đặt nhãn địa
/// danh, để chữ của bản đồ không chồng lên nhãn. Nền này chỉ có tới mức phóng 16.
/// [panBuffer]: số vòng ô tải dư quanh khung (để kéo bản đồ); ảnh chia sẻ không kéo nên 0.
TileLayer osmTiles({
  bool retina = false,
  TileProvider? provider,
  bool noText = false,
  int panBuffer = 1,
}) => TileLayer(
  panBuffer: panBuffer,
  key: ValueKey(noText),
  urlTemplate: noText
      ? 'https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Light_Gray_Base/MapServer/tile/{z}/{y}/{x}'
      : 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}',
  fallbackUrl: 'https://tile.openstreetmap.de/{z}/{x}/{y}.png',
  userAgentPackageName: 'com.hanhtrinh.hanh_trinh',
  maxNativeZoom: noText ? 16 : 19,
  tileProvider: provider,
);

const kMapCredit = 'Bản đồ © Esri · © OpenStreetMap';

/// Từ mức phóng này bản đồ nền hiện tên đường (như Google Maps): nhìn rộng thì nền trơn để
/// nhãn của app dễ đọc, phóng gần thì hiện đủ tên đường, hẻm.
const kStreetZoom = 15.0;

/// Nền bản đồ đổi theo mức phóng: xa – không chữ, gần – có tên đường.
class ZoomTiles extends StatelessWidget {
  const ZoomTiles({super.key});
  @override
  Widget build(BuildContext context) =>
      osmTiles(noText: MapCamera.of(context).zoom < kStreetZoom);
}

/// Mức phóng tối thiểu để hiện một nhãn: nhãn lộ trình và địa điểm nổi bật luôn hiện;
/// trường, chùa, cây xăng từ mức 14; khách sạn, ngân hàng 15,5; quán xá 16,5.
double minZoomFor(MapLabel l) => switch (l.prio) {
  0 || 1 => 0,
  2 => 14,
  3 => 15.5,
  _ => 16.5,
};

/// Ghi nguồn bản đồ (bắt buộc): một dòng nhỏ ở góc, cỡ cố định để không che bản đồ khi máy để chữ to
Widget osmAttribution() => const Align(
  alignment: Alignment.bottomRight,
  child: IgnorePointer(
    child: ColoredBox(
      color: Colors.black54,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        child: Text(
          kMapCredit,
          textScaler: TextScaler.noScaling,
          style: TextStyle(fontSize: 10, color: Colors.white),
        ),
      ),
    ),
  ),
);

/// Mỗi ô bản đồ chỉ chờ tối đa [limit]: quá hạn coi như lỗi -> flutter_map tự lấy ô đó
/// từ máy chủ dự phòng, khỏi treo cả ảnh vì một ô (sóng chập chờn).
class TimeoutClient extends http.BaseClient {
  final http.Client _inner;
  final Duration limit;
  TimeoutClient(this._inner, {this.limit = const Duration(seconds: 4)});

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final end = DateTime.now().add(limit);
    Duration left() {
      final d = end.difference(DateTime.now());
      return d.isNegative ? Duration.zero : d;
    }

    final res = await _inner.send(request).timeout(left());
    final bytes = await res.stream.toBytes().timeout(left());
    return http.StreamedResponse(
      Stream.value(bytes),
      res.statusCode,
      contentLength: bytes.length,
      request: res.request,
      headers: res.headers,
      reasonPhrase: res.reasonPhrase,
    );
  }

  @override
  void close() => _inner.close();
}

/// Theo dõi các ô bản đồ đang tải, để chụp ảnh chia sẻ khi bản đồ đã hiện đủ.
class TrackedTileProvider extends NetworkTileProvider {
  TrackedTileProvider() : super(httpClient: TimeoutClient(http.Client()));
  final pending = ValueNotifier<int>(0);
  int requested = 0, failed = 0;
  final _waiting = <TileCoordinates>{};

  /// Lộ trình: để biết ô còn thiếu có nằm trên cung đường không
  List<LatLng> route = const [];

  /// Đã tải xong (kể cả ô lỗi)
  int get done => requested - pending.value;

  /// Các ô còn thiếu đều ở chỗ không có cung đường (mép ảnh, nền trống)
  bool get missingOffRoute => _waiting.every((c) {
    final n = pow(2, c.z).toDouble();
    double lat(int y) => atan(_sinh(pi * (1 - 2 * y / n))) * 180 / pi;
    final w = c.x / n * 360 - 180, e = (c.x + 1) / n * 360 - 180;
    final north = lat(c.y), south = lat(c.y + 1);
    return !route.any(
      (p) =>
          p.longitude >= w &&
          p.longitude <= e &&
          p.latitude <= north &&
          p.latitude >= south,
    );
  });

  static double _sinh(double x) => (exp(x) - exp(-x)) / 2;

  // flutter_map 8 gọi hàm này (không gọi getImage) – trước đây đếm sai nên lần nào cũng
  // chờ hết 8 giây rồi hỏi "Bản đồ chưa tải xong"
  @override
  ImageProvider getImageWithCancelLoadingSupport(
    TileCoordinates coordinates,
    TileLayer options,
    Future<void> cancelLoading,
  ) => _track(
    coordinates,
    super.getImageWithCancelLoadingSupport(coordinates, options, cancelLoading),
  );

  ImageProvider _track(TileCoordinates coordinates, ImageProvider img) {
    requested++;
    pending.value++;
    _waiting.add(coordinates);
    final stream = img.resolve(ImageConfiguration.empty);
    late final ImageStreamListener l;
    var done = false;
    void finish(bool ok) {
      if (done) return;
      done = true;
      if (!ok) failed++;
      _waiting.remove(coordinates);
      pending.value--;
      Future.microtask(() => stream.removeListener(l));
    }

    l = ImageStreamListener(
      (_, _) => finish(true),
      onError: (_, _) => finish(false),
    );
    stream.addListener(l);
    return img;
  }

  /// Chờ tới khi không còn ô nào đang tải (true), hoặc hết [timeout] (false).
  Future<bool> waitIdle(Duration timeout) async {
    final end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      if (requested > 0 && pending.value == 0) {
        await Future.delayed(
          const Duration(milliseconds: 350),
        ); // cho khung hình vẽ xong
        if (pending.value == 0) return true;
      }
      await Future.delayed(const Duration(milliseconds: 150));
    }
    return false;
  }
}

/// Quãng đường: đi bộ bằng mét ("1.840" m), xe bằng km ("12,35" km)
String rideDist(Ride r) =>
    r.mode.isWalk ? fmtMeters(r.distanceM) : fmtKm(r.distanceM);
String rideDistUnit(Ride r) => r.mode.isWalk ? 'm' : 'km';

IconData modeIcon(VehicleMode m) => switch (m) {
  VehicleMode.bike => Icons.directions_bike,
  VehicleMode.moto => Icons.two_wheeler,
  VehicleMode.walk => Icons.directions_walk,
};

class Stat extends StatelessWidget {
  final String label, value, unit;
  const Stat(this.label, this.value, [this.unit = '']);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 13, color: Colors.white60),
      ),
      const SizedBox(height: 2),
      // số dài / chữ to: thu nhỏ cho vừa ô, không tràn sang ô bên
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(text: value),
              if (unit.isNotEmpty)
                TextSpan(
                  text: ' $unit',
                  style: const TextStyle(fontSize: 13, color: Colors.white60),
                ),
            ],
          ),
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
          maxLines: 1,
        ),
      ),
    ],
  );
}

/// Vẽ đường đi (không cần bản đồ) cho ảnh chia sẻ.
/// Số mũi tên chiều đi: khoảng mỗi 2 km một cái, 1..6
int arrowCount(double meters) => (meters / 2000).round().clamp(1, 6);

/// Vẽ mũi tên nhỏ chỉ chiều đi trên đường (toạ độ màn hình), cách đều theo chiều dài
/// [avoid]: chấm km / đầu / cuối – mũi tên không đè lên
void paintArrows(
  Canvas canvas,
  List<Offset> pts,
  int n,
  double size, {
  List<Offset> avoid = const [],
}) {
  if (pts.length < 2 || n < 1) return;
  final cum = <double>[0];
  for (var i = 1; i < pts.length; i++) {
    cum.add(cum.last + (pts[i] - pts[i - 1]).distance);
  }
  final total = cum.last;
  if (total < size * 6) return;
  Offset at(double d) {
    var j = 1;
    while (j < cum.length - 1 && cum[j] < d) {
      j++;
    }
    final span = cum[j] - cum[j - 1];
    final t = span <= 0 ? 0.0 : ((d - cum[j - 1]) / span).clamp(0.0, 1.0);
    return Offset.lerp(pts[j - 1], pts[j], t)!;
  }

  final fill = Paint()..color = Colors.white;
  final edge = Paint()
    ..color = const Color(0xCC000000)
    ..style = PaintingStyle.stroke
    ..strokeWidth = size * 0.18
    ..strokeJoin = StrokeJoin.round;
  // độ đổi hướng quanh vị trí d (độ): mũi tên tránh góc rẽ
  double turnAt(double d) {
    final a = at(max(0, d - size * 7)),
        m = at(d),
        b = at(min(total, d + size * 7));
    final u = m - a, w = b - m;
    if (u.distance == 0 || w.distance == 0) return 180;
    var t = (atan2(w.dy, w.dx) - atan2(u.dy, u.dx)).abs() * 180 / pi;
    return t > 180 ? 360 - t : t;
  }

  final bin = total / n;
  for (var i = 0; i < n; i++) {
    final c = (i + 0.5) * bin;
    // dời ra khúc thẳng gần nhất trong ô của mình, không đè chấm
    bool clear(double x) => avoid.every((q) => (q - at(x)).distance > size * 3);
    double? d;
    var best = double.infinity;
    for (final f in const [0.0, 0.1, -0.1, 0.2, -0.2, 0.3, -0.3]) {
      final x = c + f * bin;
      if (x <= 0 || x >= total || !clear(x)) continue;
      final t = turnAt(x);
      if (t < best) (d, best) = (x, t);
      if (best < 15) break;
    }
    if (d == null) continue;
    final p = at(d),
        a = at(max(0, d - size * 1.5)),
        b = at(min(total, d + size * 1.5));
    final dir = b - a;
    if (dir.distance == 0) continue;
    final u = dir / dir.distance, v = Offset(-u.dy, u.dx);
    // mũi tên hình chữ V đặc ">": đầu nhọn theo chiều đi
    final tip = p + u * size * 0.8;
    final path = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(
        (p - u * size * 0.6 + v * size * 0.75).dx,
        (p - u * size * 0.6 + v * size * 0.75).dy,
      )
      ..lineTo((p - u * size * 0.25).dx, (p - u * size * 0.25).dy)
      ..lineTo(
        (p - u * size * 0.6 - v * size * 0.75).dx,
        (p - u * size * 0.6 - v * size * 0.75).dy,
      )
      ..close();
    canvas.drawPath(path, edge);
    canvas.drawPath(path, fill);
  }
}

/// Lớp mũi tên chiều đi trong FlutterMap
class RouteArrowLayer extends StatelessWidget {
  final List<LatLng> pts;
  final double meters, size;
  final List<LatLng> avoid;
  const RouteArrowLayer(
    this.pts, {
    required this.meters,
    required this.size,
    this.avoid = const [],
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final cam = MapCamera.of(context);
    final step = pts.length > 1500 ? pts.length / 1500 : 1.0;
    final scr = [
      for (var k = 0.0; k < pts.length; k += step)
        cam.latLngToScreenOffset(pts[k.floor()]),
      if (pts.isNotEmpty) cam.latLngToScreenOffset(pts.last),
    ];
    return IgnorePointer(
      child: CustomPaint(
        painter: _ArrowPainter(scr, arrowCount(meters), size, [
          for (final a in avoid) cam.latLngToScreenOffset(a),
        ]),
        size: Size.infinite,
      ),
    );
  }
}

class _ArrowPainter extends CustomPainter {
  final List<Offset> pts;
  final int n;
  final double size;
  final List<Offset> avoid;
  _ArrowPainter(this.pts, this.n, this.size, this.avoid);
  @override
  void paint(Canvas canvas, Size s) =>
      paintArrows(canvas, pts, n, size, avoid: avoid);
  @override
  bool shouldRepaint(covariant _ArrowPainter o) => o.pts != pts;
}

class RoutePainter extends CustomPainter {
  final List<LatLng> pts;
  final List<MapLabel> labels;

  /// Từng khúc đường tô màu theo nhịp tim; rỗng thì một màu
  final List<(List<LatLng>, Color)> parts;
  final bool arrows;
  RoutePainter(
    this.pts, [
    this.labels = const [],
    this.parts = const [],
    this.arrows = true,
  ]);

  @override
  void paint(Canvas canvas, Size size) {
    if (pts.length < 2) return;
    final lat0 = pts.first.latitude * pi / 180;
    final xs = pts.map((p) => p.longitude * cos(lat0)).toList();
    final ys = pts.map((p) => -p.latitude).toList();
    final minX = xs.reduce(min), maxX = xs.reduce(max);
    final minY = ys.reduce(min), maxY = ys.reduce(max);
    final w = max(maxX - minX, 1e-6), h = max(maxY - minY, 1e-6);
    const pad = 26.0;
    final scale = min((size.width - 2 * pad) / w, (size.height - 2 * pad) / h);
    final ox = (size.width - w * scale) / 2, oy = (size.height - h * scale) / 2;
    Offset at(int i) =>
        Offset(ox + (xs[i] - minX) * scale, oy + (ys[i] - minY) * scale);

    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = (parts.isEmpty ? kAccent : Colors.white).withValues(
          alpha: parts.isEmpty ? 0.25 : 0.12,
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    void line(Path p, Color c) => canvas.drawPath(
      p,
      Paint()
        ..color = c
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    if (parts.isEmpty) line(path, kAccent);
    for (final (ll, c) in parts) {
      line(
        Path()..addPolygon([
          for (final p in ll)
            Offset(
              ox + (p.longitude * cos(lat0) - minX) * scale,
              oy + (-p.latitude - minY) * scale,
            ),
        ], false),
        c,
      );
    }
    var meters = 0.0;
    for (var i = 1; i < pts.length; i++) {
      meters += const Distance().as(LengthUnit.Meter, pts[i - 1], pts[i]);
    }
    final proj = [for (var i = 0; i < pts.length; i++) at(i)];
    if (arrows)
      paintArrows(
        canvas,
        proj,
        arrowCount(meters),
        5.8,
        avoid: [
          proj.first,
          proj.last,
          for (final l in labels)
            Offset(
              ox + (l.pos.longitude * cos(lat0) - minX) * scale,
              oy + (-l.pos.latitude - minY) * scale,
            ),
        ],
      );
    canvas.drawCircle(at(0), 8, Paint()..color = kStart);
    canvas.drawCircle(at(pts.length - 1), 8, Paint()..color = kDanger);

    // Nhãn địa danh: chiếu toạ độ như đường đi, xếp chống đè
    final placed = placeLabels(
      labels,
      (ll) => Offset(
        ox + (ll.longitude * cos(lat0) - minX) * scale,
        oy + (-ll.latitude - minY) * scale,
      ),
      Offset.zero & size,
      size: LabelSize.tiny,
      route: [
        for (
          var i = 0;
          i < pts.length;
          i += pts.length > 800 ? pts.length ~/ 800 : 1
        )
          at(i),
        at(pts.length - 1),
      ],
    );
    paintLabels(canvas, placed, LabelSize.tiny);
  }

  @override
  bool shouldRepaint(RoutePainter old) =>
      old.pts != pts ||
      old.labels != labels ||
      old.parts.length != parts.length ||
      old.arrows != arrows;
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
          Row(
            children: [
              Icon(modeIcon(r.mode), color: kAccent),
              const SizedBox(width: 8),
              Text(
                'HÀNH TRÌNH • ${r.mode.label}',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: kAccent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            fmtDate(r.start),
            style: const TextStyle(color: Colors.white60, fontSize: 13),
          ),
          AspectRatio(
            aspectRatio: 1.5,
            child: CustomPaint(painter: RoutePainter(r.latLngs)),
          ),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: rideDist(r),
                  style: const TextStyle(
                    fontSize: 52,
                    fontWeight: FontWeight.w900,
                    height: 1,
                  ),
                ),
                TextSpan(
                  text: ' ${rideDistUnit(r)}',
                  style: TextStyle(fontSize: 20, color: Colors.white60),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 24,
            runSpacing: 12,
            children: [
              Stat('Thời gian', fmtDur(r.movingSec)),
              if (r.mode.isWalk) ...[
                Stat('Nhịp đi', fmtPace(r.avgKmh), '/km'),
                Stat('Số bước', '~${fmtThousands(stepsOf(r.distanceM))}'),
              ] else ...[
                Stat('Trung bình', fmtNum(r.avgKmh), 'km/h'),
                Stat('Tối đa', fmtNum(r.maxKmh), 'km/h'),
                Stat('Leo dốc', '${r.elevGain.round()}', 'm'),
              ],
              if (r.mode != VehicleMode.moto)
                Stat('Calo', '${r.kcal.round()}', 'kcal'),
            ],
          ),
        ],
      ),
    );
  }
}

String labelText(MapLabel l) => switch (l.kind) {
  LabelKind.start => '● ${l.text}',
  LabelKind.end => l.text.isEmpty ? '🏁' : '🏁 ${l.text}',
  LabelKind.mid => l.text,
  LabelKind.loop => '● ${l.text} 🏁',
  LabelKind.poi || LabelKind.seg || LabelKind.heart => l.text,
};

Color labelColor(LabelKind k) => switch (k) {
  LabelKind.start || LabelKind.loop => const Color(0xE62E7D32),
  LabelKind.end => const Color(0xE6C62828),
  LabelKind.mid => const Color(0xD9000000),
  LabelKind.poi => const Color(0xE61A3A8F),
  LabelKind.seg => const Color(0xE6101215),
  LabelKind.heart => const Color(0xF0D90429),
};

// Phông cố định để ảnh chia sẻ giống nhau trên mọi máy (máy đổi phông hệ thống cũng vậy)
const _labelStyle = TextStyle(
  color: Colors.white,
  fontSize: 11,
  fontWeight: FontWeight.w800,
  fontFamily: 'Roboto',
);

/// Cỡ nhãn: thường (trong app) và gọn (ảnh chia sẻ, bản đồ tổng kết – nhường chỗ cho bản đồ)
class LabelSize {
  final double font, maxWidth, padX, padY, dot, radius;

  /// false: chữ có viền tối, không hộp nền (kiểu nhãn bản đồ) – dùng cho ảnh chia sẻ
  final bool boxed;
  const LabelSize(
    this.font,
    this.maxWidth,
    this.padX,
    this.padY,
    this.dot,
    this.radius, {
    this.boxed = true,
  });
  static const normal = LabelSize(11, 140, 6, 3, 8, 7);
  static const compact = LabelSize(9, 170, 4, 2, 6, 5);

  /// Ảnh chia sẻ: chữ nhỏ (phóng ảnh lên mới đọc), đủ tên, không che bản đồ
  static const tiny = LabelSize(6.5, 600, 1.5, 1, 5, 0, boxed: false);

  /// Ảnh chia sẻ độ phân giải cao (bản đồ dựng to gấp 3 rồi thu lại): cỡ gần bằng tên đường
  static const hd = LabelSize(13, 900, 3, 2, 10, 0, boxed: false);
  TextStyle get style => _labelStyle.copyWith(fontSize: font);
  TextStyle get halo => style.copyWith(
    color: null,
    foreground: Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(2.0, font * 0.3)
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xE6000000),
  );
  double get gap => boxed ? 9 : dot / 2 + 2;

  /// Hệ số cỡ chữ km đoạn: ảnh bản đồ (dựng to gấp 3) gấp đôi; ảnh nền tối nhỏ hơn
  double get segScale => font >= 12 ? 2.0 : 1.4;
}

/// Chữ nhãn theo cỡ: kiểu không hộp thì bỏ dấu ● (đã có chấm màu ở điểm)
String labelTextFor(MapLabel l, LabelSize s) => s.boxed
    ? labelText(l)
    : switch (l.kind) {
        LabelKind.start => l.text,
        LabelKind.loop => '${l.text} 🏁',
        _ => labelText(l),
      };

/// Màu chấm tại điểm của nhãn
Color dotColor(LabelKind k) => switch (k) {
  LabelKind.start || LabelKind.loop => const Color(0xFF2E7D32),
  LabelKind.end => const Color(0xFFC62828),
  LabelKind.heart => const Color(0xFFD90429),
  _ => Colors.white,
};

/// Vẽ đường kẻ mảnh nối chấm với nhãn khi nhãn bị đẩy ra xa (để tránh đường đi)
void paintLeaders(Canvas canvas, List<PlacedLabel> placed, LabelSize size) {
  final dark = Paint()
    ..color = const Color(0xB3000000)
    ..strokeWidth = max(1.6, size.font * 0.3)
    ..strokeCap = StrokeCap.round;
  final light = Paint()
    ..color = Colors.white
    ..strokeWidth = max(0.7, size.font * 0.14)
    ..strokeCap = StrokeCap.round;
  for (final p in placed) {
    final b = p.box;
    if (b.isEmpty) continue;
    final near = Offset(
      p.point.dx.clamp(b.left, b.right).toDouble(),
      p.point.dy.clamp(b.top, b.bottom).toDouble(),
    );
    if ((near - p.point).distance <= size.gap * 1.6) continue;
    canvas.drawLine(p.point, near, dark);
    canvas.drawLine(p.point, near, light);
  }
}

/// Vẽ chấm, đường kẻ nối, nền nhãn (kiểu hộp) hoặc viền chữ (kiểu nhỏ), rồi chữ.
void paintLabels(Canvas canvas, List<PlacedLabel> placed, LabelSize size) {
  if (!size.boxed) paintLeaders(canvas, placed, size);
  for (final p in placed) {
    if (size.boxed &&
        p.label.kind != LabelKind.mid &&
        p.label.kind != LabelKind.poi)
      continue;
    final ends = const [
      LabelKind.start,
      LabelKind.end,
      LabelKind.loop,
    ].contains(p.label.kind);
    final r = size.dot / 2 * (!size.boxed && ends ? 1.5 : 1);
    canvas.drawCircle(
      p.point,
      r + (size.boxed ? 1 : size.dot * 0.12),
      Paint()..color = size.boxed ? Colors.black54 : Colors.white,
    );
    canvas.drawCircle(
      p.point,
      r,
      Paint()..color = size.boxed ? Colors.white : dotColor(p.label.kind),
    );
  }
  for (final p in placed) {
    if (p.box.isEmpty) continue; // chỉ có chấm (không còn chỗ cho chữ)
    final (px, py) = padFor(p.label, size);
    final at = p.box.topLeft + Offset(px, py);
    if (isPill(p.label.kind)) {
      final rr = RRect.fromRectAndRadius(
        p.box,
        Radius.circular(p.box.height / 2),
      );
      canvas.drawRRect(rr, Paint()..color = labelColor(p.label.kind));
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(1.0, size.font * 0.08)
          ..color = const Color(0x99FFFFFF),
      );
    } else if (size.boxed) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(p.box, Radius.circular(size.radius)),
        Paint()..color = labelColor(p.label.kind),
      );
    } else {
      (TextPainter(
        text: TextSpan(
          text: labelTextFor(p.label, size),
          style: size.halo.copyWith(fontSize: fontFor(p.label, size)),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: size.maxWidth)).paint(canvas, at);
    }
    p.painter.paint(canvas, at);
  }
}

/// Cỡ chữ nhãn: km đoạn to gấp đôi; tên đường xuất phát / về đích (ảnh chia sẻ) gấp rưỡi
double fontFor(MapLabel l, LabelSize size) => isPill(l.kind)
    ? size.font * size.segScale
    : !size.boxed && l.kind != LabelKind.mid && l.kind != LabelKind.poi
    ? size.font *
          max(1.5, size.segScale) // ngang cỡ tên đường trong nhãn km
    : size.font;

/// Nhãn dạng viên thuốc, nằm ngoài cung đường, có đường kẻ nối về chấm
bool isPill(LabelKind k) => k == LabelKind.seg || k == LabelKind.heart;

/// Chữ nhãn nhịp cao nhất: trái tim (biểu tượng của app, máy nào cũng giống nhau) và số
TextSpan heartSpan(String text, LabelSize size) {
  final f = size.font * size.segScale;
  return TextSpan(
    style: size.style.copyWith(fontSize: f, fontWeight: FontWeight.w900),
    children: [
      TextSpan(
        text: String.fromCharCode(Icons.favorite.codePoint),
        style: TextStyle(
          fontFamily: Icons.favorite.fontFamily,
          fontSize: f * 0.85,
        ),
      ),
      TextSpan(text: ' $text'),
    ],
  );
}

/// Chữ nhãn km đoạn: tên đường trắng, số km cam đậm
TextSpan segSpan(String text, LabelSize size) {
  final style = size.style.copyWith(
    fontSize: size.font * size.segScale,
    fontWeight: FontWeight.w600,
  );
  final cut = text.lastIndexOf(' · ');
  // bản gọn (chỉ số km): cả nhãn màu cam
  if (cut < 0) {
    return TextSpan(
      text: text,
      style: style.copyWith(
        color: const Color(0xFFFFB74D),
        fontWeight: FontWeight.w900,
      ),
    );
  }
  return TextSpan(
    style: style,
    children: [
      TextSpan(text: text.substring(0, cut + 3)),
      TextSpan(
        text: text.substring(cut + 3),
        style: const TextStyle(
          color: Color(0xFFFFB74D),
          fontWeight: FontWeight.w900,
        ),
      ),
    ],
  );
}

/// Lề trong của nhãn (ngang, dọc); viên thuốc km đoạn rộng rãi hơn
(double, double) padFor(MapLabel l, LabelSize size) => isPill(l.kind)
    ? (size.font * size.segScale * 0.5, size.font * size.segScale * 0.18)
    : (size.padX, size.padY);

class _LabelPainter extends CustomPainter {
  final List<PlacedLabel> placed;
  final LabelSize size;
  _LabelPainter(this.placed, this.size);
  @override
  void paint(Canvas canvas, Size s) => paintLabels(canvas, placed, size);
  @override
  bool shouldRepaint(_LabelPainter o) => true;
}

class PlacedLabel {
  final MapLabel label;
  final Offset point;
  final Rect box;
  final TextPainter painter;
  PlacedLabel(this.label, this.point, this.box, this.painter);
}

/// Đặt nhãn trên ảnh: thử phía trên điểm, rồi phía dưới; chạm nhãn đã đặt hoặc ra ngoài [area]
/// thì bỏ. Nhãn đứng trước trong danh sách (đầu/cuối) được ưu tiên.
/// Đoạn thẳng a-b có cắt (hoặc nằm trong) hình chữ nhật r không
bool segmentHitsRect(Offset a, Offset b, Rect r) {
  if (r.contains(a) || r.contains(b)) return true;
  if (max(a.dx, b.dx) < r.left || min(a.dx, b.dx) > r.right) return false;
  if (max(a.dy, b.dy) < r.top || min(a.dy, b.dy) > r.bottom) return false;
  double side(Offset p) =>
      (b.dx - a.dx) * (p.dy - a.dy) - (b.dy - a.dy) * (p.dx - a.dx);
  final s = [
    side(r.topLeft),
    side(r.topRight),
    side(r.bottomLeft),
    side(r.bottomRight),
  ];
  return !(s.every((v) => v > 0) || s.every((v) => v < 0));
}

/// [route]: đường đi đã chiếu ra toạ độ màn hình – nhãn không được đè lên.
List<PlacedLabel> placeLabels(
  List<MapLabel> labels,
  Offset Function(LatLng) project,
  Rect area, {
  LabelSize size = LabelSize.normal,
  List<Offset> route = const [],
}) {
  final out = <PlacedLabel>[];
  bool onRoute(Rect box) {
    final b = box.inflate(
      max(3.0, size.font * 0.8),
    ); // nửa bề rộng nét đường (+ chút hở)
    for (var i = 1; i < route.length; i++) {
      if (segmentHitsRect(route[i - 1], route[i], b)) return true;
    }
    return false;
  }

  for (final l in labels) {
    final full = labelTextFor(l, size);
    if (full.isEmpty) continue;
    final pt = project(l.pos);
    if (!area.contains(pt))
      continue; // ngoài khung: khỏi đo chữ (đỡ nặng khi kéo bản đồ)
    final seg = isPill(l.kind);
    // Km đoạn: chật quá thì thử bản gọn chỉ có số km ("2,2 km")
    final cut = full.lastIndexOf(' · ');
    final tries = [
      full,
      if (seg && route.isNotEmpty && cut > 0) full.substring(cut + 3),
    ];
    // Lượt 1: đường kẻ nối không được cắt cung đường; không được thì lượt 2 cho phép
    var ok = false;
    for (final strict in route.isEmpty ? const [false] : const [true, false]) {
      for (final text in tries) {
        if (_placeOne(
          l,
          text,
          pt,
          seg,
          area,
          size,
          route,
          out,
          onRoute,
          strict,
        )) {
          ok = true;
          break;
        }
      }
      if (ok) break;
    }
    // Điểm xuất phát / về đích: hết chỗ ghi tên thì vẫn giữ chấm màu
    final ends = const [
      LabelKind.start,
      LabelKind.end,
      LabelKind.loop,
    ].contains(l.kind);
    if (!ok && ends && !size.boxed) {
      out.add(
        PlacedLabel(
          l,
          pt,
          Rect.fromCenter(center: pt, width: 0, height: 0),
          TextPainter(textDirection: TextDirection.ltr)..layout(),
        ),
      );
    }
  }
  return out;
}

/// Đường kẻ nối (từ chấm tới cạnh gần nhất của nhãn) có cắt cung đường không
/// (bỏ qua khúc sát chấm – chấm nằm ngay trên đường)
bool leaderCrosses(Offset pt, Rect box, List<Offset> route, double skip) {
  final near = Offset(
    pt.dx.clamp(box.left, box.right).toDouble(),
    pt.dy.clamp(box.top, box.bottom).toDouble(),
  );
  final len = (near - pt).distance;
  if (len <= skip) return false;
  final a = pt + (near - pt) * (skip / len);
  double cross(Offset o, Offset p, Offset q) =>
      (p.dx - o.dx) * (q.dy - o.dy) - (p.dy - o.dy) * (q.dx - o.dx);
  double distTo(Offset p, Offset c, Offset d) {
    final cd = d - c;
    final l2 = cd.dx * cd.dx + cd.dy * cd.dy;
    final t = l2 == 0
        ? 0.0
        : (((p - c).dx * cd.dx + (p - c).dy * cd.dy) / l2).clamp(0.0, 1.0);
    return (p - (c + cd * t)).distance;
  }

  // các điểm dọc đường kẻ: không được nằm sát / trùng lên cung đường
  final samples = [
    for (var s = 0.25; s <= 1.0; s += 0.25) Offset.lerp(a, near, s)!,
  ];
  for (var i = 1; i < route.length; i++) {
    final c = route[i - 1], d = route[i];
    final d1 = cross(c, d, a),
        d2 = cross(c, d, near),
        d3 = cross(a, near, c),
        d4 = cross(a, near, d);
    if ((d1 > 0) != (d2 > 0) && (d3 > 0) != (d4 > 0)) return true;
    if (samples.any((p) => distTo(p, c, d) < skip * 0.5)) return true;
  }
  return false;
}

bool _placeOne(
  MapLabel l,
  String text,
  Offset pt,
  bool seg,
  Rect area,
  LabelSize size,
  List<Offset> route,
  List<PlacedLabel> out,
  bool Function(Rect) onRoute,
  bool strict,
) {
  {
    final far =
        seg ||
        (!size.boxed &&
            const [
              LabelKind.start,
              LabelKind.end,
              LabelKind.loop,
            ].contains(l.kind));
    final tp = TextPainter(
      text: l.kind == LabelKind.heart
          ? heartSpan(text, size)
          : seg
          ? segSpan(text, size)
          : TextSpan(
              text: text,
              style: size.style.copyWith(fontSize: fontFor(l, size)),
            ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: seg ? null : '…',
    )..layout(maxWidth: seg ? double.infinity : size.maxWidth);
    final (px, py) = padFor(l, size);
    final w = tp.width + px * 2, h = tp.height + py * 2;
    final maxLeft = max(area.left, area.right - w);
    final left = (pt.dx - w / 2).clamp(area.left, maxLeft).toDouble();
    // Thử: trên, dưới, phải, trái điểm
    final g = size.gap;
    final spots = [
      // Km đoạn đường nằm NGOÀI cung đường: thử 8 hướng, xa dần (đường kẻ nối về chấm)
      for (final k
          in route.isEmpty
              ? const [1.0]
              : far
              ? const [1.5, 3.0, 5.0, 8.0, 12.0, 17.0, 24.0, 32.0]
              : const [1.0, 2.5, 4.5]) ...[
        Offset(left, pt.dy - h - g * k),
        Offset(left, pt.dy + g * k),
        Offset(pt.dx + g * k, pt.dy - h / 2),
        Offset(pt.dx - g * k - w, pt.dy - h / 2),
        // chéo góc: hợp với đoạn đường chạy xiên
        if (route.isNotEmpty) ...[
          Offset(pt.dx - g * k - w, pt.dy - h - g * k),
          Offset(pt.dx + g * k, pt.dy + g * k),
          Offset(pt.dx + g * k, pt.dy - h - g * k),
          Offset(pt.dx - g * k - w, pt.dy + g * k),
        ],
      ],
    ];
    for (final o in spots) {
      final box = o & Size(w, h);
      if (box.top < area.top || box.bottom > area.bottom) continue;
      if (box.left < area.left || box.right > area.right) continue;
      if (out.any((o) => o.box.inflate(size.boxed ? 3 : 2).overlaps(box)))
        continue;
      if (route.isNotEmpty && onRoute(box)) continue;
      if (strict && leaderCrosses(pt, box, route, size.font * 1.2)) continue;
      // né cả chấm xuất phát / về đích (ảnh nền tối vẽ chấm to)
      if (route.isNotEmpty &&
          [
            route.first,
            route.last,
          ].any((e) => box.inflate(size.dot * 1.8).contains(e))) {
        continue;
      }
      out.add(PlacedLabel(l, pt, box, tp));
      return true;
    }
  }
  return false;
}

/// Lớp nhãn địa danh đặt trong FlutterMap, xếp chống đè theo vị trí thật trên màn hình.
/// [keepOut]: phần mép bị che (tiêu đề, dải số liệu) không đặt nhãn.
class MapLabelLayer extends StatelessWidget {
  final List<MapLabel> labels;
  final EdgeInsets keepOut;
  final LabelSize size;

  /// Đường đi: nhãn không đè lên
  final List<LatLng> avoid;

  /// Hiện dần địa điểm theo mức phóng (xem [minZoomFor])
  final bool byZoom;
  const MapLabelLayer(
    this.labels, {
    this.keepOut = EdgeInsets.zero,
    this.size = LabelSize.normal,
    this.avoid = const [],
    this.byZoom = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final cam = MapCamera.of(context);
    final step = avoid.length > 800 ? avoid.length / 800 : 1.0;
    final route = [
      for (var k = 0.0; k < avoid.length; k += step)
        cam.latLngToScreenOffset(avoid[k.floor()]),
      if (avoid.isNotEmpty) cam.latLngToScreenOffset(avoid.last),
    ];
    final shown = byZoom
        ? [
            for (final l in labels)
              if (cam.zoom >= minZoomFor(l)) l,
          ]
        : labels;
    final placed = placeLabels(
      shown,
      cam.latLngToScreenOffset,
      keepOut.deflateRect(Offset.zero & cam.size),
      size: size,
      route: route,
    );
    // Vẽ bằng chính TextPainter đã dùng để đo – chữ luôn khớp khung, không phụ thuộc cỡ chữ
    // hệ thống của máy (trước đây Text phóng theo cài đặt máy nên bị xén chân, cắt đuôi).
    return IgnorePointer(
      child: CustomPaint(
        painter: _LabelPainter(placed, size),
        size: Size.infinite,
      ),
    );
  }
}
