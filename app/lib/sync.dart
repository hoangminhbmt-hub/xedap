import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// Một dòng trên mạng: một chuyến đi, một địa điểm, một mục bảo dưỡng…
class NetRow {
  final String id;
  final Map<String, dynamic>? data; // null = đã xóa
  final int mtime, rev;
  const NetRow(this.id, this.data, this.mtime, [this.rev = 0]);
}

/// Đường nối với máy chủ. Lỗi mạng thì ném ra ngoài
abstract class Remote {
  Future<List<NetRow>> pull(int after, int limit);
  Future<void> push(List<NetRow> rows);
}

/// Một loại dữ liệu trong app. Mỗi mục có một "dấu" (chuỗi) – nội dung đổi thì dấu đổi
abstract class Part {
  bool owns(String id);

  /// Mọi mục đang có trên máy: id -> dấu
  Future<Map<String, String>> here();
  Future<String?> sign(String id) async => (await here())[id];
  Future<Map<String, dynamic>?> read(String id);

  /// Ghi mục từ máy khác, trả về dấu của đúng bản trên mạng.
  /// [first]: lần gộp đầu, máy này cũng đang có mục đó
  Future<String> put(
    String id,
    Map<String, dynamic> data, {
    bool first = false,
  });
  Future<void> remove(String id);

  /// Gộp lần đầu xong, trước khi gửi phần của máy này đi
  Future<void> joined(Set<String> live) async {}

  /// Vừa nhận xong một loạt: lưu, vẽ lại màn hình
  Future<void> done() async {}
}

class _Known {
  String? sign; // null = đã xóa
  int t; // lúc sửa (mili giây)
  bool dirty; // chưa gửi lên mạng
  _Known(this.sign, this.t, this.dirty);
}

/// Bộ gộp dữ liệu giữa các máy: so dấu với bản đã biết để tự tìm ra mục mới,
/// mục sửa, mục xóa; hai máy cùng sửa thì bản sau thắng
class Sync {
  static const _key = 'syncState';
  static const page = 10; // chuyến đi khá nặng nên mỗi lần lấy ít thôi

  final List<Part> parts;
  final int Function() now;
  Sync(this.parts, {int Function()? now})
    : now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  String? uid;
  int _rev = 0;
  bool _joined = false;
  final Map<String, _Known> _known = {};

  int get waiting => _known.values.where((k) => k.dirty).length;
  Part? _of(String id) => parts.where((p) => p.owns(id)).firstOrNull;

  /// [broken]: dữ liệu trên máy đọc bị lỗi – tải lại từ mạng, đừng coi là đã xóa
  Future<void> load({bool broken = false}) async {
    final p = await SharedPreferences.getInstance();
    try {
      final m = jsonDecode(p.getString(_key) ?? '{}') as Map<String, dynamic>;
      uid = m['uid'] as String?;
      _rev = m['rev'] as int? ?? 0;
      _joined = m['joined'] as bool? ?? false;
      _known.clear();
      for (final e in (m['known'] as Map<String, dynamic>? ?? {}).entries) {
        final v = e.value as List;
        _known[e.key] = _Known(v[0] as String?, v[1] as int, v[2] as bool);
      }
    } catch (_) {
      _forget();
    }
    if (broken) _forget();
  }

  void _forget() {
    _rev = 0;
    _joined = false;
    _known.clear();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      _key,
      jsonEncode({
        'uid': uid,
        'rev': _rev,
        'joined': _joined,
        'known': {
          for (final e in _known.entries)
            e.key: [e.value.sign, e.value.t, e.value.dirty],
        },
      }),
    );
  }

  /// Đúng tài khoản cũ thì nối tiếp, tài khoản khác thì gộp từ đầu
  Future<void> join(String id) async {
    if (uid != id) {
      _forget();
      uid = id;
    }
    await _save();
  }

  bool _mark(String id, String? sign) {
    final k = _known[id];
    if (k?.sign == sign) return false;
    // giờ sửa luôn sau bản đã biết, kể cả khi đồng hồ máy này chạy chậm
    _known[id] = _Known(sign, max(now(), (k?.t ?? 0) + 1), true);
    return true;
  }

  /// Ghi nhận những gì vừa đổi trên máy này
  Future<void> track() async {
    if (await _track()) await _save();
  }

  Future<bool> _track() async {
    if (uid == null || !_joined) return false;
    final here = <String, String>{for (final p in parts) ...await p.here()};
    // mọi chuyến cùng biến mất một lúc: bộ nhớ có vấn đề, không phải người dùng xóa
    final rides = _known.entries.where(
      (e) => e.key.startsWith('r:') && e.value.sign != null,
    );
    if (rides.length >= 3 && !here.keys.any((k) => k.startsWith('r:'))) {
      _forget();
      return true;
    }
    var changed = false;
    here.forEach((id, s) => changed |= _mark(id, s));
    for (final id in _known.keys.toList()) {
      if (!here.containsKey(id) && _of(id) != null) changed |= _mark(id, null);
    }
    return changed;
  }

  Future<void> _apply(List<NetRow> rows, {required bool last}) async {
    final used = <Part>{};
    for (final r in rows) {
      _rev = max(_rev, r.rev);
      final p = _of(r.id);
      if (p == null) continue; // loại dữ liệu của bản app mới hơn
      try {
        final cur = await p.sign(r.id);
        // vừa sửa trong lúc chờ mạng thì tính trước đã
        if (_known[r.id] != null || _joined) {
          if (cur != null || _known[r.id] != null) _mark(r.id, cur);
        }
        final k = _known[r.id];
        if (k != null && k.dirty && k.t > r.mtime) continue; // máy này mới hơn
        if (r.data == null) {
          _known[r.id] = _Known(null, r.mtime, false);
          if (cur == null || k == null) continue; // lần gộp đầu: giữ, không xóa
          await p.remove(r.id);
        } else {
          final s = await p.put(r.id, r.data!, first: k == null && cur != null);
          _known[r.id] = _Known(s, r.mtime, false);
        }
        used.add(p);
      } catch (_) {
        // dòng hỏng thì bỏ qua, không làm kẹt các dòng khác
      }
    }
    if (last && !_joined) {
      final live = {
        for (final e in _known.entries)
          if (e.value.sign != null) e.key,
      };
      for (final p in parts) {
        await p.joined(live);
      }
      used.addAll(parts);
      _joined = true;
    }
    for (final p in used) {
      await p.done();
    }
    // mốc lưu sau cùng: tắt máy giữa chừng thì tải lại, không hiểu nhầm là đã xóa
    await _save();
  }

  /// Nhận về, gửi đi. [mine] trả về false (vừa đăng xuất) thì thôi, không ghi nữa
  Future<void> run(Remote remote, {bool Function()? mine}) async {
    bool ok() => mine?.call() ?? true;

    Future<bool> pullAll() async {
      while (true) {
        final rows = await remote.pull(_rev, page);
        if (!ok()) return false;
        final last = rows.length < page;
        if (rows.isNotEmpty || !_joined) await _apply(rows, last: last);
        if (last) return true;
      }
    }

    if (!await pullAll()) return;
    await track();
    final out = _known.entries.where((e) => e.value.dirty).toList();
    if (out.isEmpty) return;
    for (var i = 0; i < out.length; i += page) {
      final part = out.skip(i).take(page).toList();
      final rows = <NetRow>[];
      for (final e in part) {
        final data = e.value.sign == null
            ? null
            : await _of(e.key)?.read(e.key);
        // vừa bị xóa trong lúc chuẩn bị gửi: để lần sau
        if (e.value.sign != null && data == null) continue;
        rows.add(NetRow(e.key, data, e.value.t));
      }
      if (rows.isEmpty) continue;
      await remote.push(rows);
      if (!ok()) return;
      final sent = {for (final r in rows) r.id};
      for (final e in part) {
        if (sent.contains(e.key) && identical(_known[e.key], e.value)) {
          e.value.dirty = false;
        }
      }
      await _save();
    }
    await pullAll();
  }
}
