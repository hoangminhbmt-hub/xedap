import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'chores.dart';
import 'sync.dart';

enum CloudFail {
  net, // không có mạng, máy chủ bận: tự thử lại sau
  login, // sai email, mật khẩu, hoặc phải đăng nhập lại
  setup, // chưa chạy file SQL
}

class CloudError implements Exception {
  final CloudFail why;
  const CloudError(this.why);
  @override
  String toString() => 'CloudError($why)';
}

/// Nơi cất phiên đăng nhập (vùng mã hóa của điện thoại)
abstract class Safe {
  Future<String?> read();
  Future<void> write(String? v);
}

class PhoneSafe implements Safe {
  static const _s = FlutterSecureStorage(), _k = 'sync.phien';
  const PhoneSafe();
  @override
  Future<String?> read() => _s.read(key: _k);
  @override
  Future<void> write(String? v) =>
      v == null ? _s.delete(key: _k) : _s.write(key: _k, value: v);
}

/// Nói chuyện với Supabase. Địa chỉ và khóa công khai chèn lúc build bằng
/// --dart-define-from-file=secrets.json
class Cloud implements Remote, ChoreRemote {
  static const _url = String.fromEnvironment('SB_URL');
  static const _anon = String.fromEnvironment('SB_ANON');
  bool get ready => url.isNotEmpty && anon.isNotEmpty;

  final String url, anon;
  final Safe safe;
  Cloud({this.url = _url, this.anon = _anon, this.safe = const PhoneSafe()});

  Map<String, dynamic>? _s;
  bool get signedIn => _s != null;
  String? get uid => _s?['uid'] as String?;
  String? get email => _s?['email'] as String?;

  Future<void> load() async {
    try {
      final v = await safe.read();
      _s = v == null ? null : jsonDecode(v) as Map<String, dynamic>;
    } catch (_) {
      _s = null;
    }
  }

  Future<void> _keep(Map<String, dynamic>? s) async {
    _s = s;
    await safe.write(s == null ? null : jsonEncode(s));
  }

  // ------------------------------------------------------------ gửi yêu cầu
  Future<(int, dynamic)> _call(
    String method,
    String path, {
    Object? body,
    String? token,
  }) async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      return await () async {
        final q = await c.openUrl(method, Uri.parse('$url$path'));
        q.headers.set('apikey', anon);
        if (token != null) q.headers.set('Authorization', 'Bearer $token');
        if (body != null) {
          q.headers.contentType = ContentType.json;
          q.add(utf8.encode(jsonEncode(body)));
        }
        final r = await q.close();
        final text = await r.transform(utf8.decoder).join();
        dynamic v;
        try {
          v = text.isEmpty ? null : jsonDecode(text);
        } catch (_) {}
        return (r.statusCode, v);
      }().timeout(const Duration(seconds: 60));
    } catch (_) {
      throw const CloudError(CloudFail.net);
    } finally {
      c.close(force: true);
    }
  }

  // ------------------------------------------------------------ đăng nhập
  Future<void> _token(String grant, Map<String, String> body) async {
    final (code, v) = await _call(
      'POST',
      '/auth/v1/token?grant_type=$grant',
      body: body,
    );
    if (code == 400 || code == 401 || code == 403 || code == 422) {
      throw const CloudError(CloudFail.login);
    }
    if (code != 200 || v is! Map || v['access_token'] is! String) {
      throw const CloudError(CloudFail.net);
    }
    final user = v['user'] as Map;
    await _keep({
      'access': v['access_token'],
      'refresh': v['refresh_token'],
      'exp':
          DateTime.now().millisecondsSinceEpoch +
          (v['expires_in'] as num).toInt() * 1000,
      'uid': user['id'],
      'email': user['email'],
    });
  }

  Future<void> signIn(String email, String password) =>
      _token('password', {'email': email.trim(), 'password': password});

  Future<void>? _fresh;

  /// Xin vé mới. Nhiều nơi cùng cần thì chỉ xin một lần
  Future<void> _refresh() =>
      _fresh ??= _renew().whenComplete(() => _fresh = null);

  Future<void> _renew() async {
    final old = _s;
    if (old == null) throw const CloudError(CloudFail.login);
    // phần chạy nền có thể vừa xin vé mới: dùng vé đó, đừng dùng lại vé cũ
    await load();
    if (_s == null) {
      _s = old;
    } else if (_s!['refresh'] != old['refresh']) {
      return;
    }
    try {
      await _token('refresh_token', {
        'refresh_token': _s!['refresh'] as String,
      });
    } on CloudError catch (e) {
      // bị thu hồi thật thì phải đăng nhập lại; mất mạng thì giữ nguyên
      if (e.why == CloudFail.login) await _keep(null);
      rethrow;
    }
  }

  Future<void> signOut() async {
    final t = _s?['access'] as String?;
    await _keep(null);
    if (t == null) return;
    try {
      await _call('POST', '/auth/v1/logout?scope=local', token: t);
    } catch (_) {}
  }

  Future<dynamic> _rest(String method, String path, [Object? body]) async {
    for (var again = false; ; again = true) {
      if (_s == null) throw const CloudError(CloudFail.login);
      final left = (_s!['exp'] as int) - DateTime.now().millisecondsSinceEpoch;
      if (left < 60000 && !again) await _refresh();
      final (code, v) = await _call(
        method,
        path,
        body: body,
        token: _s?['access'] as String?,
      );
      if (code >= 200 && code < 300) return v;
      if (code == 401 && !again) {
        await _refresh();
        continue;
      }
      if (code == 404) throw const CloudError(CloudFail.setup);
      throw const CloudError(CloudFail.net);
    }
  }

  // ------------------------------------------------------------ dữ liệu
  @override
  Future<List<NetRow>> pull(int after, int limit) =>
      _pull('app=eq.hanhtrinh', after, limit);

  @override
  Future<void> push(List<NetRow> rows) => _push('hanhtrinh', rows);

  /// Việc của xe nằm chung bảng với việc riêng của người dùng bên app Nhắc việc:
  /// chỉ hỏi và chỉ gửi đúng các dòng của xe
  @override
  Future<List<NetRow>> pullChores(int after, int limit) =>
      _pull('app=eq.nhacviec&id=like.${Chores.prefix}*', after, limit);

  @override
  Future<void> pushChores(List<NetRow> rows) {
    if (rows.any((r) => !r.id.startsWith(Chores.prefix))) {
      throw ArgumentError('chỉ được ghi việc của xe');
    }
    return _push('nhacviec', rows);
  }

  Future<List<NetRow>> _pull(String where, int after, int limit) async {
    final v = await _rest(
      'GET',
      '/rest/v1/app_sync?select=id,data,deleted,mtime,rev'
          '&$where&rev=gt.$after&order=rev&limit=$limit',
    );
    if (v is! List) throw const CloudError(CloudFail.net);
    return [
      for (final e in v.cast<Map<String, dynamic>>())
        NetRow(
          e['id'] as String,
          e['deleted'] == true ? null : e['data'] as Map<String, dynamic>?,
          e['mtime'] as int,
          e['rev'] as int,
        ),
    ];
  }

  Future<void> _push(String app, List<NetRow> rows) =>
      _rest('POST', '/rest/v1/rpc/app_sync_push', {
        'p_app': app,
        'p_rows': [
          for (final r in rows)
            {
              'id': r.id,
              'data': r.data,
              'deleted': r.data == null,
              'mtime': r.mtime,
            },
        ],
      });
}
