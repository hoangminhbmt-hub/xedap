import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'models.dart';

/// Lưu các chuyến đi dưới dạng file JSON trên máy.
class RideStore {
  static final changes = ValueNotifier<int>(0);

  static Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/rides');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<void> save(Ride r) async {
    await _write(r.id, jsonEncode(r.toJson()));
    changes.value++;
  }

  /// Ghi ra file tạm rồi mới đổi tên: tắt máy giữa chừng cũng không hỏng chuyến cũ
  static int _n = 0;
  static Future<File> _write(String id, String json) async {
    final f = await _file(id);
    final tmp = File('${f.path}.${_n++}.tmp');
    await tmp.writeAsString(json, flush: true);
    return tmp.rename(f.path);
  }

  static Future<void> delete(String id) async {
    final f = File('${(await _dir()).path}/$id.json');
    if (await f.exists()) await f.delete();
    changes.value++;
  }

  // ---------- Cho phần đồng bộ nhiều máy (không báo màn hình vẽ lại) ----------
  static Future<File> _file(String id) async =>
      File('${(await _dir()).path}/$id.json');

  static String _sign(FileStat s) =>
      '${s.size}-${s.modified.millisecondsSinceEpoch}';

  /// Dấu của từng file chuyến đi (cỡ + giờ sửa), khỏi phải đọc hết nội dung
  static Future<Map<String, String>> signs() async {
    final out = <String, String>{};
    await for (final e in (await _dir()).list()) {
      if (e is! File || !e.path.endsWith('.json')) continue;
      final n = e.uri.pathSegments.last;
      out[n.substring(0, n.length - 5)] = _sign(await e.stat());
    }
    return out;
  }

  static Future<String?> sign(String id) async {
    final s = await (await _file(id)).stat();
    return s.type == FileSystemEntityType.notFound ? null : _sign(s);
  }

  static Future<String?> raw(String id) async {
    final f = await _file(id);
    return await f.exists() ? f.readAsString() : null;
  }

  static Future<String> writeRaw(String id, String json) async {
    return _sign(await (await _write(id, json)).stat());
  }

  static Future<void> deleteQuiet(String id) async {
    final f = await _file(id);
    if (await f.exists()) await f.delete();
  }

  static Future<List<Ride>> all() async {
    final d = await _dir();
    final rides = <Ride>[];
    await for (final e in d.list()) {
      if (e is File && e.path.endsWith('.json')) {
        try {
          rides.add(Ride.fromJson(jsonDecode(await e.readAsString())));
        } catch (_) {}
      }
    }
    rides.sort((a, b) => b.start.compareTo(a.start));
    return rides;
  }
}
