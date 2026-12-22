import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:geolocator/geolocator.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'format.dart';
import 'elevation.dart';
import 'heart.dart' show HrLog, HrPoint;
import 'models.dart';
import 'places.dart';

/// Một ứng dụng mạng xã hội có thể chia sẻ thẳng vào.
class SocialApp {
  final String name;
  final List<String> pkgs; // gói Android (app nào cài thì dùng gói đó)
  final IconData icon;
  final Color color;
  const SocialApp(this.name, this.pkgs, this.icon, this.color);
}

const socialApps = [
  SocialApp(
    'Facebook',
    ['com.facebook.katana'],
    Icons.facebook,
    Color(0xFF1877F2),
  ),
  SocialApp(
    'Messenger',
    ['com.facebook.orca'],
    Icons.messenger,
    Color(0xFF0084FF),
  ),
  SocialApp('Zalo', ['com.zing.zalo'], Icons.chat_bubble, Color(0xFF0068FF)),
  SocialApp(
    'Instagram',
    ['com.instagram.android'],
    Icons.camera_alt,
    Color(0xFFE1306C),
  ),
  SocialApp(
    'TikTok',
    ['com.zhiliaoapp.musically', 'com.ss.android.ugc.trill'],
    Icons.music_note,
    Color(0xFF111111),
  ),
];

class Sharing {
  static Future<Directory> _shareDir() async {
    final d = Directory('${(await getTemporaryDirectory()).path}/share');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// Chụp widget trong RepaintBoundary thành file PNG (độ phân giải cao).
  static Future<String> capture(
    GlobalKey key,
    String name, {
    double pixelRatio = 3,
  }) async {
    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final f = File('${(await _shareDir()).path}/$name.png');
    await f.writeAsBytes(bytes!.buffer.asUint8List());
    return f.path;
  }

  static String caption(Ride r) {
    final where = fromTo(r.places);
    if (r.mode.isWalk) {
      return '${r.mode.emoji} Đi bộ ${fmtMeters(r.distanceM)} m${where.isEmpty ? '' : ' $where'} '
          'trong ${fmtDur(r.movingSec)}, nhịp ${fmtPace(r.avgKmh)}/km #HanhTrinh';
    }
    return '${r.mode.emoji} ${fmtKm(r.distanceM)} km${where.isEmpty ? '' : ' $where'} trong ${fmtDur(r.movingSec)}, '
        'TB ${fmtNum(r.avgKmh)} km/h #HanhTrinh';
  }

  /// Chia sẻ chữ (link) qua bảng chia sẻ chung.
  static Future<void> shareText(String text) =>
      SharePlus.instance.share(ShareParams(text: text));

  /// Bảng chia sẻ chung của Android.
  static Future<void> shareSheet(String path, String text) =>
      SharePlus.instance.share(
        ShareParams(
          files: [XFile(path, mimeType: 'image/png')],
          text: text.isEmpty ? null : text,
        ),
      );

  /// Xuất file GPX để nhập vào Strava, Garmin, Komoot...
  static Future<void> shareGpx(Ride r) async {
    final b = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln(
        '<gpx version="1.1" creator="Hanh Trinh" xmlns="http://www.topografix.com/GPX/1/1">',
      )
      ..writeln(
        '<metadata><time>${r.start.toUtc().toIso8601String()}</time></metadata>',
      )
      ..writeln(
        '<trk><name>${r.mode.label} ${fmtDate(r.start)}</name>'
        '<type>${switch (r.mode) {
          VehicleMode.bike => 'cycling',
          VehicleMode.moto => 'motorcycling',
          VehicleMode.walk => 'walking',
        }}</type><trkseg>',
      );
    for (final p in r.points) {
      b.writeln(
        '<trkpt lat="${p.lat}" lon="${p.lng}"><ele>${p.alt.toStringAsFixed(1)}</ele>'
        '<time>${p.time.toUtc().toIso8601String()}</time></trkpt>',
      );
    }
    b.writeln('</trkseg></trk></gpx>');
    final f = File('${(await _shareDir()).path}/hanh_trinh_${r.id}.gpx');
    await f.writeAsString(b.toString());
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(f.path, mimeType: 'application/gpx+xml')],
        subject: 'Hành trình ${fmtDate(r.start)}',
      ),
    );
  }

  /// Gửi vị trí hiện tại cho người thân khi cần giúp đỡ.
  static Future<void> sos() async {
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    );
    final now = DateTime.now();
    await SharePlus.instance.share(
      ShareParams(
        text:
            'Tôi cần hỗ trợ! Vị trí của tôi lúc ${two(now.hour)}:${two(now.minute)}: '
            'https://maps.google.com/?q=${p.latitude},${p.longitude}',
      ),
    );
  }

  /// Tạo một chuyến đi mẫu (vòng ~12 km) để thử chức năng chia sẻ.
  static Ride demoRide({
    double lat = 10.7769,
    double lng = 106.7009,
    double weight = 65,
  }) {
    final rnd = Random(7);
    final start = DateTime.now().subtract(const Duration(hours: 1));
    final pts = <TrackPoint>[];
    final km = <(int, double)>[]; // giây, mét
    const n = 480;
    const rKm = 1.9;
    var t = start;
    var dist = 0.0, maxKmh = 0.0;
    double? prevLat, prevLng;
    for (var i = 0; i <= n; i++) {
      final th = 2 * pi * i / n;
      final r = rKm * (1 + 0.25 * sin(3 * th));
      final la = lat + r * sin(th) / 111.0;
      final lo = lng + r * cos(th) / (111.0 * cos(lat * pi / 180));
      final alt = 15 + 10 * sin(2 * th) + rnd.nextDouble();
      final kmh = 20 + 6 * sin(5 * th) + rnd.nextDouble() * 3;
      if (prevLat != null) {
        final d = Geolocator.distanceBetween(prevLat, prevLng!, la, lo);
        dist += d;
        t = t.add(Duration(milliseconds: (d / (kmh / 3.6) * 1000).round()));
      }
      km.add((t.difference(start).inSeconds, dist));
      maxKmh = max(maxKmh, kmh);
      pts.add(TrackPoint(la, lo, alt, kmh / 3.6, t));
      prevLat = la;
      prevLng = lo;
    }
    final sec = t.difference(start).inSeconds;
    // nhịp tim giả để xem thử khung nhịp tim khi chưa có dây đeo
    var at = 0;
    final hr = <HrPoint>[];
    for (var s = 0; s <= sec; s += HrLog.step) {
      while (at < km.length - 1 && km[at].$1 < s) {
        at++;
      }
      final b =
          (118 - 40 * exp(-s / 150) + 14 * sin(s / 190) + rnd.nextInt(4))
              .round();
      hr.add((t: s, m: km[at].$2.round(), bpm: b, hi: b));
    }
    return Ride(
      heart: HrLog(
        hr,
        peak: hr.map((e) => e.hi).reduce(max),
        limit: 130,
        maxHr: 166,
      ),
      id: 'demo-${start.millisecondsSinceEpoch}',
      mode: VehicleMode.bike,
      start: start,
      distanceM: dist,
      maxKmh: maxKmh,
      elevGain: elevationGain(pts.map((p) => p.alt)),
      kcal: 8 * weight * sec / 3600,
      movingSec: sec,
      elapsedSec: sec + 240,
      points: pts,
    );
  }
}
