import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'format.dart';
import 'maintenance.dart';
import 'models.dart';
import 'sync.dart';
import 'sync_parts.dart';

/// Đường tới các việc của xe nằm bên app Nhắc việc
abstract class ChoreRemote {
  Future<List<NetRow>> pullChores(int after, int limit);
  Future<void> pushChores(List<NetRow> rows);
}

class _Row {
  final Map<String, dynamic>? data; // null = đã xóa
  final int t;
  bool ours; // chính Hành Trình xóa, không phải người dùng bấm Xong
  bool again; // vừa trả lời "Chưa làm", chờ gửi lại
  _Row(this.data, this.t, {this.ours = false, this.again = false});
}

/// Gửi mục bảo dưỡng đã tới mốc sang app Nhắc việc, mỗi lần tới mốc một dòng.
/// Bên đó bấm Xong thì dòng bị xóa: hỏi người dùng có đếm lại từ 0 không
class Chores {
  static const prefix = 'xd:bd:'; // không đọc, không ghi dòng nào khác
  static const _key = 'xeViec', _page = 200;

  final int Function() now;
  Chores({int Function()? now})
    : now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  String? _uid;
  int _rev = 0;
  final Map<String, _Row> _rows = {};

  /// Đóng thẻ hỏi mà chưa trả lời: lần mở app sau hỏi lại
  final later = <String>{};

  static int _epoch(MaintItem i) => i.resetAt?.millisecondsSinceEpoch ?? 0;

  /// Mọi máy ra cùng một mã. Đếm lại từ 0 hoặc đổi mốc km thì ra mã mới
  static String idOf(MaintItem i) =>
      '$prefix${shortId(i.uid)}:${_epoch(i)}-${i.everyKm}';

  // làm tròn tới mét như lúc đồng bộ, để các máy tính ra cùng một kết quả
  static int _m(MaintItem i) => (i.km * 1000).round();
  static bool _due(MaintItem i) => _m(i) >= i.everyKm * 1000;

  static Map<String, MaintItem> _live() => {
    for (final i in Maintenance.i.items)
      if (i.enabled) idOf(i): i,
  };

  /// Các mục vừa được bấm Xong bên Nhắc việc, chờ người dùng trả lời
  List<MaintItem> get asking => [
    for (final e in _live().entries)
      if (_rows[e.key] case _Row(data: null, ours: false, again: false))
        if (_due(e.value) && !later.contains(e.key)) e.value,
  ];

  /// Trả lời "Chưa làm": việc hiện lại bên Nhắc việc
  Future<void> notYet(MaintItem i) async {
    _rows[idOf(i)]?.again = true;
    await _save();
  }

  // ------------------------------------------------------------ lưu trên máy
  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    try {
      final m = jsonDecode(p.getString(_key) ?? '{}') as Map<String, dynamic>;
      _uid = m['uid'] as String?;
      _rev = m['rev'] as int? ?? 0;
      _rows.clear();
      for (final e in (m['rows'] as Map<String, dynamic>? ?? {}).entries) {
        final v = e.value as List;
        _rows[e.key] = _Row(
          v[0] as Map<String, dynamic>?,
          v[1] as int,
          ours: v[2] as bool,
          again: v[3] as bool,
        );
      }
    } catch (_) {
      _forget(null);
    }
  }

  void _forget(String? uid) {
    _uid = uid;
    _rev = 0;
    _rows.clear();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      _key,
      jsonEncode({
        'uid': _uid,
        'rev': _rev,
        'rows': {
          for (final e in _rows.entries)
            e.key: [e.value.data, e.value.t, e.value.ours, e.value.again],
        },
      }),
    );
  }

  // ------------------------------------------------------------ nhận, gửi
  /// Lấy về nhưng CHƯA áp dụng. Phải gọi trước khi đồng bộ bảo dưỡng: thấy dòng
  /// bị xóa thì lúc xét đã biết máy kia có vừa RESET hay tắt mục đó không
  Future<List<NetRow>> pull(ChoreRemote remote, String uid) async {
    if (_uid != uid) _forget(uid);
    final all = <NetRow>[];
    var after = _rev;
    while (true) {
      final rows = await remote.pullChores(after, _page);
      all.addAll(rows);
      if (rows.length < _page) return all;
      after = rows.last.rev;
    }
  }

  /// Gọi sau khi đồng bộ bảo dưỡng xong. [mine] trả về false (vừa đăng xuất) thì thôi
  Future<void> settle(
    ChoreRemote remote,
    List<NetRow> got, {
    bool Function()? mine,
  }) async {
    bool ok() => mine?.call() ?? true;
    for (final r in got) {
      _rev = max(_rev, r.rev);
      if (!r.id.startsWith(prefix)) continue;
      final old = _rows[r.id];
      final same = r.data == null && old != null && r.mtime <= old.t;
      _rows[r.id] = _Row(
        r.data,
        r.mtime,
        ours: same && old.ours,
        again: same && old.again,
      );
    }

    final live = _live(), out = <NetRow>[];
    int newer(_Row r) => max(now(), r.t + 1);
    _rows.forEach((id, r) {
      if (live.containsKey(id)) return;
      // đã RESET, tắt, xóa hoặc đổi mốc ngay trong Hành Trình
      if (r.data != null) {
        out.add(NetRow(id, null, newer(r)));
      } else {
        r.ours = true;
      }
    });
    live.forEach((id, i) {
      if (!_due(i)) return;
      final r = _rows[id];
      if (r == null) {
        // giờ ghi là lúc bắt đầu đếm: hai máy cùng gửi thì máy chủ chỉ nhận một,
        // và không bao giờ đè lên lần bấm Xong
        out.add(NetRow(id, _data(i), max(1, _epoch(i))));
      } else if (r.data case final was?) {
        final d = {..._data(i), 'date': was['date'], 'created': was['created']};
        final km = (was['km'] as num?) ?? 0;
        if ((d['km'] as int) > km || d['text'] != was['text']) {
          // chỉ nhích giờ thêm 1 để thua lần bấm Xong chưa kịp nhận về
          out.add(NetRow(id, d, r.t + 1));
        }
      } else if (r.ours || r.again) {
        out.add(NetRow(id, _data(i), newer(r)));
      }
    });

    if (out.isNotEmpty && ok()) {
      await remote.pushChores(out);
      if (!ok()) return;
      for (final r in out) {
        _rows[r.id] = _Row(r.data, r.mtime, ours: r.data == null);
      }
    }
    await _save();
  }

  static Map<String, dynamic> _data(MaintItem i) {
    final d = DateTime.now();
    return {
      'kind': 'task',
      'text': i.name,
      // Hành Trình không hẹn ngày; bản Nhắc việc cũ cần ngày mới hiện được
      'date': '${d.year}-${two(d.month)}-${two(d.day)}',
      'repeat': 'none',
      'created': d.millisecondsSinceEpoch,
      'xe': i.mode == VehicleMode.moto ? 'moto' : 'bike',
      'km': (_m(i) + 500) ~/ 1000,
      'kmDue': i.everyKm,
    };
  }
}
