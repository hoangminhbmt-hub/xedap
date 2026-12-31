import 'package:flutter/material.dart';

import '../link.dart';
import '../maintenance.dart';
import '../models.dart';
import '../widgets.dart';

const _verbs =
    'tra thay kiểm vệ bơm rửa sửa siết căng châm lau chỉnh cân xả đổ bảo làm '
    'đổi bôi tháo lắp sạc nạp vá dán chùi đảo tăng xịt đánh súc mài canh';

/// "Tra dầu sên (xích)" -> "Đã tra dầu sên xong?"
String choreQuestion(String name) {
  final n = shortName(name), first = n.split(' ').first.toLowerCase();
  // tên tự đặt không phải một việc, như "Dầu phanh"
  if (!_verbs.split(' ').contains(first)) return 'Đã làm xong "$n"?';
  return 'Đã ${n[0].toLowerCase()}${n.substring(1)} xong?';
}

/// Vừa bấm Xong bên Nhắc việc: hỏi có đếm lại từ 0 không, rồi làm theo câu trả lời
Future<void> askChore(BuildContext context, MaintItem i) async {
  final say = ScaffoldMessenger.of(context);
  final yes = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: kPanel,
    isDismissible: false, // chạm nhầm ra ngoài không mất câu hỏi
    enableDrag: false,
    isScrollControlled: true,
    builder: (_) => _Ask(i),
  );
  if (yes == null) {
    // còn chờ trả lời thì để lần mở app sau, máy kia đã trả lời thì thôi
    if (Link.asking.contains(i)) Link.askLater(i);
    return;
  }
  if (yes) {
    await Maintenance.i.reset(i);
  } else {
    await Link.notYet(i);
  }
  say.showSnackBar(
    SnackBar(
      content: Text(
        yes ? 'Đã đếm lại từ 0 km.' : 'Việc sẽ hiện lại bên Nhắc việc.',
        style: const TextStyle(fontSize: 16),
      ),
    ),
  );
}

class _Ask extends StatefulWidget {
  final MaintItem item;
  const _Ask(this.item);
  @override
  State<_Ask> createState() => _AskState();
}

class _AskState extends State<_Ask> {
  late final _all = Listenable.merge([Link.view, Maintenance.i]);

  @override
  void initState() {
    super.initState();
    _all.addListener(_check);
  }

  @override
  void dispose() {
    _all.removeListener(_check);
    super.dispose();
  }

  /// Điện thoại kia trả lời rồi thì đóng thẻ
  void _check() {
    if (!mounted || Link.asking.any((i) => identical(i, widget.item))) return;
    if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.item;
    Widget label(String s) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        s,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
      ),
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(modeIcon(i.mode), color: Colors.white70, size: 22),
                const SizedBox(width: 8),
                Text(
                  i.mode.label,
                  style: const TextStyle(fontSize: 16, color: Colors.white70),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              choreQuestion(i.name),
              style: const TextStyle(
                fontSize: 27,
                height: 1.2,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Bạn vừa bấm Xong bên Nhắc việc. Đếm lại từ 0\u00A0km nhé?',
              style: TextStyle(fontSize: 17, height: 1.35),
            ),
            const SizedBox(height: 18),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(58),
              ),
              onPressed: () => Navigator.pop(context, true),
              child: label('Đếm lại từ 0'),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(58),
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white, width: 1.5),
              ),
              onPressed: () => Navigator.pop(context, false),
              child: label('Chưa làm'),
            ),
          ],
        ),
      ),
    );
  }
}
