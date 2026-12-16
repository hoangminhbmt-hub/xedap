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
    final d = await _dir();
    await File('${d.path}/${r.id}.json').writeAsString(jsonEncode(r.toJson()));
    changes.value++;
  }

  static Future<void> delete(String id) async {
    final f = File('${(await _dir()).path}/$id.json');
    if (await f.exists()) await f.delete();
    changes.value++;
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
