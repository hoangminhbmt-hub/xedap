import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Gửi tin Zalo qua máy chủ Supabase của người dùng (hàm xedap_app_notify ->
/// iot_zalo_send, cùng bot Zalo với hồ cá). Địa chỉ + khoá công khai chèn lúc build
/// bằng --dart-define-from-file=secrets.json (file không đẩy lên GitHub).
class Zalo {
  static const _url = String.fromEnvironment('SB_URL');
  static const _anon = String.fromEnvironment('SB_ANON');

  /// Bản build có kèm khoá Supabase hay không
  static bool get available => _url.isNotEmpty && _anon.isNotEmpty;

  /// Trả về 'ok' hoặc mã lỗi: sai-ma, khoa-tam, qua-gioi-han, chua-dang-ky, mang, loi-<http>
  static Future<String> send(String code, String text) async {
    if (!available) return 'khong-co-khoa';
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.postUrl(Uri.parse('$_url/rest/v1/rpc/xedap_app_notify'));
      req.headers
        ..set('apikey', _anon)
        ..contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({'p_key': code.trim(), 'p_msg': text})));
      final res = await req.close().timeout(const Duration(seconds: 20));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 404) return 'chua-dang-ky'; // chưa chạy file SQL
      if (res.statusCode < 200 || res.statusCode >= 300) return 'loi-${res.statusCode}';
      final v = jsonDecode(body);
      return v is String ? v : 'ok';
    } on SocketException {
      return 'mang';
    } on TimeoutException {
      return 'mang';
    } on HandshakeException {
      return 'mang';
    } catch (_) {
      return 'loi';
    } finally {
      client.close(force: true);
    }
  }

  /// Câu dễ hiểu cho người dùng
  static String explain(String r) => switch (r) {
        'ok' => 'Zalo đã gửi',
        'sai-ma' => 'Zalo lỗi: sai mã ghép nối',
        'khoa-tam' => 'Zalo tạm khoá (nhập sai mã quá nhiều) – thử lại ngày mai',
        'qua-gioi-han' => 'Zalo: đã gửi đủ 20 tin hôm nay',
        'chua-dang-ky' => 'Zalo lỗi: chưa chạy file SQL trên Supabase',
        'mang' => 'Zalo: chưa có mạng – sẽ tự gửi lại sau',
        'khong-co-khoa' => 'Bản cài này không có kết nối Zalo',
        _ => 'Zalo lỗi ($r) – sẽ thử lại sau',
      };

  /// Lỗi tạm thời (giữ tin trong hàng đợi để gửi lại)
  static bool retryable(String r) => r == 'mang' || r.startsWith('loi');
}
