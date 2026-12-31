import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fc_place.dart';
import 'maintenance.dart';
import 'models.dart';
import 'settings.dart';
import 'stay.dart';
import 'storage.dart';
import 'sync.dart';

/// Mã ngắn, cố định cho một chuỗi
String shortId(String s) =>
    sha1.convert(utf8.encode(s)).toString().substring(0, 20);
String _at(double lat, double lng) =>
    '${lat.toStringAsFixed(4)}|${lng.toStringAsFixed(4)}';

/// Chuyến đi: mỗi chuyến một file, nén lại khi gửi cho nhẹ
class RidePart extends Part {
  bool _changed = false;
  static final _safe = RegExp(r'^r:[A-Za-z0-9_-]+$');

  @override
  bool owns(String id) => _safe.hasMatch(id);

  @override
  Future<Map<String, String>> here() async => {
    for (final e in (await RideStore.signs()).entries)
      if (owns('r:${e.key}')) 'r:${e.key}': e.value,
  };

  @override
  Future<String?> sign(String id) => RideStore.sign(id.substring(2));

  @override
  Future<Map<String, dynamic>?> read(String id) async {
    final raw = await RideStore.raw(id.substring(2));
    if (raw == null) return null;
    try {
      jsonDecode(raw); // file hỏng thì không gửi đè lên bản tốt của máy khác
    } on FormatException {
      return null;
    }
    return {'z': base64Encode(gzip.encode(utf8.encode(raw)))};
  }

  @override
  Future<String> put(
    String id,
    Map<String, dynamic> data, {
    bool first = false,
  }) async {
    final raw = utf8.decode(gzip.decode(base64Decode(data['z'] as String)));
    final ride = Ride.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    if ('r:${ride.id}' != id) throw const FormatException('sai mã chuyến');
    _changed = true;
    return RideStore.writeRaw(ride.id, raw);
  }

  @override
  Future<void> remove(String id) {
    _changed = true;
    return RideStore.deleteQuiet(id.substring(2));
  }

  @override
  Future<void> done() async {
    if (_changed) RideStore.changes.value++;
    _changed = false;
  }
}

/// Nơi xem dự báo đã lưu
class PlacePart extends Part {
  List<FcPlace> get _l => AppSettings.i.savedPlaces;
  static String _id(FcPlace p) =>
      'p:${shortId('${p.name}|${_at(p.lat, p.lng)}')}';
  bool _changed = false;

  @override
  bool owns(String id) => id.startsWith('p:');
  @override
  Future<Map<String, String>> here() async => {
    for (final p in _l) _id(p): jsonEncode(p.toJson()),
  };
  @override
  Future<Map<String, dynamic>?> read(String id) async =>
      _l.where((p) => _id(p) == id).firstOrNull?.toJson();
  @override
  Future<String> put(
    String id,
    Map<String, dynamic> data, {
    bool first = false,
  }) async {
    final p = FcPlace.fromJson(data);
    if (_l.every((e) => _id(e) != id)) {
      AppSettings.i.savedPlaces = [..._l, p];
      _changed = true;
    }
    return jsonEncode(p.toJson());
  }

  @override
  Future<void> remove(String id) async {
    AppSettings.i.savedPlaces = _l.where((p) => _id(p) != id).toList();
    _changed = true;
  }

  @override
  Future<void> done() async {
    if (_changed) AppSettings.i.update((_) {});
    _changed = false;
  }
}

/// Chỗ ở đã lưu (s:) và đã đặt (b:)
class StayPart extends Part {
  static String _key(Stay s) => shortId('${s.name}|${_at(s.lat, s.lng)}');
  bool _changed = false;
  Future<Trip> get _t async => Trip.live ?? await Trip.load();

  @override
  bool owns(String id) => id.startsWith('s:') || id.startsWith('b:');

  @override
  Future<Map<String, String>> here() async {
    final t = await _t;
    return {
      for (final s in t.saved) 's:${_key(s)}': jsonEncode(s.toJson()),
      for (final b in t.booked) 'b:${_key(b.stay)}': jsonEncode(b.toJson()),
    };
  }

  @override
  Future<Map<String, dynamic>?> read(String id) async {
    final s = (await here())[id];
    return s == null ? null : jsonDecode(s) as Map<String, dynamic>;
  }

  @override
  Future<String> put(
    String id,
    Map<String, dynamic> data, {
    bool first = false,
  }) async {
    final t = await _t;
    _changed = true;
    if (id.startsWith('s:')) {
      final s = Stay.fromJson(data);
      if (t.saved.every((x) => 's:${_key(x)}' != id)) t.saved = [...t.saved, s];
      t.saved = [for (final x in t.saved) 's:${_key(x)}' == id ? s : x];
      return jsonEncode(s.toJson());
    }
    final b = Booked.fromJson(data);
    t.booked = [
      for (final x in t.booked)
        if ('b:${_key(x.stay)}' != id) x,
      b,
    ]..sort((a, b) => a.from.compareTo(b.from));
    return jsonEncode(b.toJson());
  }

  @override
  Future<void> remove(String id) async {
    final t = await _t;
    _changed = true;
    t.saved = t.saved.where((x) => 's:${_key(x)}' != id).toList();
    t.booked = t.booked.where((x) => 'b:${_key(x.stay)}' != id).toList();
  }

  @override
  Future<void> done() async {
    if (_changed) await (await _t).save();
    _changed = false;
  }
}

typedef _Km = Map<String, (int, double)>; // mục -> (đợt đếm, km)

/// Bảo dưỡng. Tên, mốc, lần reset (m:) thì bản sau thắng. Số km thì KHÔNG đè nhau:
/// mỗi máy gửi phần km của riêng nó (k:), mọi máy cộng lại. Reset mở một đợt đếm
/// mới, km của đợt cũ thôi không tính nữa
class MaintPart extends Part {
  static const _othersKey = 'maint.others', _devKey = 'sync.dev';
  final String dev;
  final Map<String, _Km> _others;
  MaintPart._(this.dev, this._others);

  static Future<MaintPart> open() async {
    final p = await SharedPreferences.getInstance();
    var dev = p.getString(_devKey);
    if (dev == null) {
      final r = Random.secure();
      dev = [for (var i = 0; i < 12; i++) r.nextInt(36).toRadixString(36)]
          .join();
      await p.setString(_devKey, dev);
    }
    final others = <String, _Km>{};
    try {
      final m = jsonDecode(p.getString(_othersKey) ?? '{}') as Map;
      for (final e in m.entries) {
        others[e.key as String] = _parse((e.value as Map).cast());
      }
    } catch (_) {}
    return MaintPart._(dev, others);
  }

  Maintenance get _m => Maintenance.i;
  static String _id(MaintItem i) => 'm:${shortId(i.uid)}';
  static int _ep(MaintItem i) => i.resetAt?.millisecondsSinceEpoch ?? 0;
  static double _r(double x) => (x * 1000).round() / 1000;

  static _Km _parse(Map<String, dynamic> c) => {
    for (final e in c.entries)
      e.key: ((e.value as List)[0] as int, _r((e.value[1] as num).toDouble())),
  };
  static Map<String, dynamic> _json(_Km k) => {
    for (final u in k.keys.toList()..sort()) u: [k[u]!.$1, k[u]!.$2],
  };

  double _sum(MaintItem i) {
    var s = 0.0;
    for (final o in _others.values) {
      final v = o[i.uid];
      if (v != null && v.$1 == _ep(i)) s += v.$2;
    }
    return s;
  }

  double _own(MaintItem i) => max(0, _r(i.km - _sum(i)));
  _Km get _mine => {
    for (final i in _m.items)
      if (_own(i) > 0) i.uid: (_ep(i), _own(i)),
  };

  /// Chỉ phần nên giống nhau giữa các máy; "đã báo chưa" là chuyện của từng máy
  static Map<String, dynamic> _item(MaintItem i) => {
    'u': i.uid,
    'm': i.mode.index,
    'n': i.name,
    'e': i.everyKm,
    'on': i.enabled,
    't': _ep(i),
    'p': _r(i.lastRunKm ?? -1),
  };

  /// Mục có sẵn của app mà người dùng chưa đụng tới
  static bool _plain(MaintItem i) =>
      i.enabled &&
      i.resetAt == null &&
      Maintenance.defaults().any(
        (d) => d.uid == i.uid && d.name == i.name && d.everyKm == i.everyKm,
      );

  @override
  bool owns(String id) => id.startsWith('m:') || id.startsWith('k:');

  Map<String, Map<String, dynamic>> _all() {
    final mine = _mine;
    return {
      for (final i in _m.items) _id(i): _item(i),
      if (mine.isNotEmpty) 'k:$dev': {'c': _json(mine)},
      for (final e in _others.entries) 'k:${e.key}': {'c': _json(e.value)},
    };
  }

  @override
  Future<Map<String, String>> here() async => {
    for (final e in _all().entries) e.key: jsonEncode(e.value),
  };
  @override
  Future<Map<String, dynamic>?> read(String id) async => _all()[id];

  /// Đổi phần km của máy khác mà giữ nguyên phần của máy này
  void _setOther(String d, _Km? v) {
    final own = {for (final i in _m.items) i: _own(i)};
    v == null ? _others.remove(d) : _others[d] = v;
    own.forEach((i, x) => i.km = x + _sum(i));
  }

  @override
  Future<String> put(
    String id,
    Map<String, dynamic> data, {
    bool first = false,
  }) async {
    if (id.startsWith('k:')) {
      final got = _parse((data['c'] as Map).cast());
      if (id == 'k:$dev') {
        // phần của chính máy này (dữ liệu trên máy từng bị mất): lấy số lớn hơn
        for (final i in _m.items) {
          final v = got[i.uid];
          if (v != null && v.$1 == _ep(i)) i.km = max(_own(i), v.$2) + _sum(i);
        }
      } else {
        _setOther(id.substring(2), got);
      }
      return jsonEncode({'c': _json(got)});
    }
    final t = data['t'] as int, p = (data['p'] as num).toDouble();
    final net = MaintItem(
      VehicleMode.values[data['m'] as int],
      data['n'] as String,
      data['e'] as int,
      uid: data['u'] as String,
      enabled: data['on'] as bool,
      resetAt: t == 0 ? null : DateTime.fromMillisecondsSinceEpoch(t),
      lastRunKm: p < 0 ? null : p,
    );
    if (_id(net) != id) throw const FormatException('sai mã mục');
    final sign = jsonEncode(_item(net));
    final i = _m.items.where((x) => x.uid == net.uid).firstOrNull;
    if (i == null) {
      net.km = _sum(net);
      _m.items.add(net);
      return sign;
    }
    // lần gộp đầu: bản mặc định không đè lên mục người dùng đã chỉnh
    if (first && _plain(net) && !_plain(i)) return sign;
    var own = _own(i);
    i
      ..name = net.name
      ..everyKm = net.everyKm
      ..enabled = net.enabled;
    if (_ep(net) > _ep(i)) {
      // máy kia vừa bấm RESET
      own = 0;
      i
        ..resetAt = net.resetAt
        ..lastRunKm = net.lastRunKm
        ..soonSent = false
        ..dueSentKm = null;
    }
    i.km = own + _sum(i);
    return sign;
  }

  @override
  Future<void> remove(String id) async {
    if (id.startsWith('k:')) return _setOther(id.substring(2), null);
    _m.items.removeWhere((i) => _id(i) == id);
  }

  /// Máy mới có sẵn các mục mặc định; mục nào máy kia đã bỏ thì bỏ theo
  @override
  Future<void> joined(Set<String> live) async {
    if (!live.any((id) => id.startsWith('m:'))) return;
    _m.items.removeWhere(
      (i) => _plain(i) && _own(i) == 0 && !live.contains(_id(i)),
    );
  }

  @override
  Future<void> done() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      _othersKey,
      jsonEncode({for (final e in _others.entries) e.key: _json(e.value)}),
    );
    await _m.changed();
  }
}
