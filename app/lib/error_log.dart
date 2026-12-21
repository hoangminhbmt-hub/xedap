import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Nhật ký lỗi: lưu 30 dòng gần nhất trong máy (không gửi đi đâu), xem trong Cài đặt
class ErrorLog {
  static const _key = 'errLog';
  static const _max = 30;

  static String _time(DateTime n) =>
      '${n.day}/${n.month} ${n.hour}:${n.minute.toString().padLeft(2, '0')}:'
      '${n.second.toString().padLeft(2, '0')}';

  static Future<void> add(String what, [Object? e, StackTrace? st]) async {
    try {
      final p = await SharedPreferences.getInstance();
      final l = p.getStringList(_key) ?? [];
      final lines =
          st
              ?.toString()
              .split('\n')
              .where((x) => x.contains('hanh_trinh'))
              .take(4)
              .join('\n') ??
          '';
      l.add(
        '${_time(DateTime.now())} – $what${e == null ? '' : ': $e'}${lines.isEmpty ? '' : '\n$lines'}',
      );
      while (l.length > _max) {
        l.removeAt(0);
      }
      await p.setStringList(_key, l);
    } catch (_) {}
  }

  static Future<List<String>> all() async =>
      (await SharedPreferences.getInstance()).getStringList(_key) ?? [];

  static Future<void> clear() async =>
      (await SharedPreferences.getInstance()).remove(_key);

  /// Bắt mọi lỗi của app ghi vào nhật ký
  static void install() {
    final old = FlutterError.onError;
    FlutterError.onError = (d) {
      add('Lỗi giao diện', d.exception, d.stack);
      old?.call(d);
    };
    PlatformDispatcher.instance.onError = (e, st) {
      add('Lỗi', e, st);
      return true;
    };
  }

  /// Bảng xem nhật ký (Cài đặt → Thử nghiệm)
  static Future<void> show(BuildContext context) async {
    var l = await all();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Nhật ký lỗi'),
          content: SizedBox(
            width: double.maxFinite,
            child: l.isEmpty
                ? const Text('Chưa có lỗi nào.')
                : SingleChildScrollView(
                    child: SelectableText(l.reversed.join('\n\n')),
                  ),
          ),
          actions: [
            if (l.isNotEmpty)
              TextButton(
                onPressed: () async {
                  await clear();
                  setS(() => l = []);
                },
                child: const Text('Xoá'),
              ),
            if (l.isNotEmpty)
              TextButton(
                onPressed: () {
                  Clipboard.setData(
                    ClipboardData(text: l.reversed.join('\n\n')),
                  );
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    const SnackBar(
                      content: Text('Đã sao chép – dán vào tin nhắn gửi đi.'),
                    ),
                  );
                },
                child: const Text('Sao chép'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Đóng'),
            ),
          ],
        ),
      ),
    );
  }
}
