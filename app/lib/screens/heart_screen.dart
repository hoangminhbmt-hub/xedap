import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../guard.dart';
import '../format.dart';
import '../heart.dart';
import '../models.dart';
import '../settings.dart';
import '../tracker.dart';
import '../widgets.dart';

const _title = TextStyle(fontSize: 18, fontWeight: FontWeight.w800);
const _dim = TextStyle(fontSize: 14, color: Colors.white60);

/// Câu ngắn cho từng tình trạng dây đeo
String heartText(Heart h) => switch (h.state) {
  'on' => h.bpm == null ? 'Đã nối, chưa bắt được nhịp' : 'Đã kết nối',
  'connecting' => 'Đang nối…',
  'search' => 'Đang tìm dây đeo…',
  'btoff' => 'Bluetooth đang tắt',
  'perm' => 'Chưa cho phép Bluetooth',
  'nohr' => 'Thiết bị này không gửi nhịp tim',
  _ => 'Chưa kết nối',
};

/// Dòng nhịp tim trên màn Chạy: đổi màu theo mức, đỏ đặc khi vượt mức báo
class HeartBar extends StatelessWidget {
  final int? bpm;
  final String status; // hiện khi chưa có nhịp
  final int limit, maxHr;
  final VoidCallback? onTap;
  const HeartBar({
    super.key,
    required this.bpm,
    required this.status,
    this.limit = 0,
    this.maxHr = 0,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final b = bpm;
    final over = b != null && limit > 0 && b > limit;
    final zone = b == null || maxHr <= 0 ? null : HrZone.of(b, maxHr);
    final color = b == null
        ? Colors.white38
        : over
        ? kDanger
        : zone?.color ?? kStart;
    final word = over ? 'Vượt mức' : zone?.label ?? '';
    return Material(
      color: over ? kDanger : kPanel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color, width: 2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Icon(
                  b == null ? Icons.heart_broken_outlined : Icons.favorite,
                  color: over ? Colors.white : color,
                  size: 28,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: b == null
                        ? Text(
                            status,
                            style: const TextStyle(
                              fontSize: 17,
                              color: Colors.white70,
                            ),
                          )
                        : Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '$b',
                                  style: const TextStyle(
                                    fontSize: 32,
                                    fontWeight: FontWeight.w900,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                const TextSpan(
                                  text: ' nhịp/phút',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Colors.white70,
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                ),
                if (b != null && word.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        word,
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: over ? Colors.white : color,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Cài đặt > Cảm biến tim: nối dây đeo ngực, năm sinh, mức báo
class HeartScreen extends StatefulWidget {
  const HeartScreen({super.key});
  @override
  State<HeartScreen> createState() => _HeartScreenState();
}

class _HeartScreenState extends State<HeartScreen> {
  final h = Heart.i;
  bool _busy = false;
  String? _msg;
  List<({String addr, String name})> _found = [];

  @override
  void initState() {
    super.initState();
    h.screen(true);
  }

  @override
  void dispose() {
    h.screen(false);
    super.dispose();
  }

  Future<void> _scan() async {
    setState(() {
      _busy = true;
      _msg = null;
      _found = [];
    });
    String? msg;
    var list = <({String addr, String name})>[];
    try {
      if (!await Guard.i.askPermissions()) {
        msg = 'Cần cho phép Bluetooth (thiết bị ở gần) để tìm dây đeo.';
      } else {
        list = await h.scan();
        if (list.isEmpty) {
          msg =
              'Chưa thấy dây đeo. Hãy đeo dây sát ngực, làm ướt hai miếng cảm biến, '
              'và tắt app khác đang dùng dây này rồi tìm lại.';
        } else if (list.length == 1) {
          await h.pick(list.first.addr, list.first.name);
          list = [];
        }
      }
    } on PlatformException catch (e) {
      msg = e.message ?? 'Không tìm được, hãy thử lại.';
      if (e.code == 'btoff') Guard.i.enableBt();
    } on MissingPluginException {
      msg = 'Máy này không dùng được Bluetooth.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _msg = msg;
      _found = list;
    });
  }

  Future<void> _birth() async {
    final s = AppSettings.i;
    final y = await showDialog<int>(
      context: context,
      builder: (_) => _BirthDialog(s.birthYear),
    );
    if (y == null) return;
    s.update((x) {
      x.birthYear = y;
      // chưa tự đặt mức báo thì gợi ý theo tuổi
      if (!x.hrLimitSet) x.hrLimit = suggestLimit(maxHrOf(y));
    });
  }

  void _limit(int d) => AppSettings.i.update((x) {
    x.hrLimit = (x.hrLimit == 0 ? 120 : x.hrLimit + d).clamp(80, 200);
    x.hrLimitSet = true;
  });

  Widget _card(Widget child) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
    decoration: BoxDecoration(
      color: kPanel,
      borderRadius: BorderRadius.circular(14),
    ),
    child: child,
  );

  Widget _switch(
    String t,
    String? sub,
    bool v,
    void Function(AppSettings, bool) set,
  ) => _card(
    InkWell(
      onTap: () => AppSettings.i.update((x) => set(x, !v)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t, style: const TextStyle(fontSize: 16)),
                if (sub != null) Text(sub, style: _dim),
              ],
            ),
          ),
          Switch(
            value: v,
            onChanged: (n) => AppSettings.i.update((x) => set(x, n)),
          ),
        ],
      ),
    ),
  );

  Widget _status(AppSettings s) {
    final b = h.bpm;
    return _card(
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(h.paired ? s.hrName : 'Chưa có dây đeo', style: _title),
                Text(
                  h.paired
                      ? heartText(h)
                      : 'Đeo dây sát ngực rồi bấm Tìm dây đeo',
                  style: TextStyle(
                    fontSize: 15,
                    color: b != null ? kStart : Colors.white70,
                  ),
                ),
                if (h.state == 'on' && h.battery != null)
                  Text('Pin ${h.battery}%', style: _dim),
              ],
            ),
          ),
          if (b != null) ...[
            Text(
              '$b',
              textScaler: TextScaler.noScaling,
              style: const TextStyle(
                fontSize: 40,
                fontWeight: FontWeight.w900,
                color: kStart,
              ),
            ),
            const SizedBox(width: 6),
            const Icon(Icons.favorite, color: kStart),
            const SizedBox(width: 4),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([h, AppSettings.i]),
    builder: (context, _) {
      final s = AppSettings.i;
      return Scaffold(
        appBar: AppBar(title: const Text('Cảm biến tim')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
          children: [
            _status(s),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(54),
              ),
              onPressed: _busy ? null : _scan,
              icon: Icon(_busy ? Icons.bluetooth_searching : Icons.search),
              label: FittedBox(
                child: Text(
                  _busy
                      ? 'Đang tìm, chờ 8 giây…'
                      : h.paired
                      ? 'Tìm dây đeo khác'
                      : 'Tìm dây đeo',
                  style: _title,
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (_msg != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                child: Text(_msg!, style: const TextStyle(color: kAccent)),
              ),
            for (final d in _found)
              _card(
                InkWell(
                  onTap: () {
                    setState(() => _found = []);
                    h.pick(d.addr, d.name);
                  },
                  child: Row(
                    children: [
                      Expanded(child: Text(d.name, style: _title)),
                      const Text(
                        'Chọn',
                        style: TextStyle(fontSize: 18, color: kAccent),
                      ),
                      const Icon(Icons.chevron_right, color: kAccent),
                    ],
                  ),
                ),
              ),
            _card(
              InkWell(
                onTap: _birth,
                child: SizedBox(
                  height: 44,
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text('Năm sinh', style: TextStyle(fontSize: 16)),
                      ),
                      Text(
                        s.birthYear == 0 ? 'Chọn' : '${s.birthYear}',
                        style: _title.copyWith(color: kAccent),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ),
                ),
              ),
            ),
            _card(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Báo khi vượt', style: TextStyle(fontSize: 16)),
                  Row(
                    children: [
                      IconButton.filledTonal(
                        tooltip: 'Giảm 5 nhịp',
                        style: IconButton.styleFrom(
                          minimumSize: const Size(56, 48),
                        ),
                        onPressed: () => _limit(-5),
                        icon: const Icon(Icons.remove),
                      ),
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            s.hrLimit == 0 ? 'Chưa đặt' : '${s.hrLimit} nhịp',
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                              color: kAccent,
                            ),
                          ),
                        ),
                      ),
                      IconButton.filledTonal(
                        tooltip: 'Tăng 5 nhịp',
                        style: IconButton.styleFrom(
                          minimumSize: const Size(56, 48),
                        ),
                        onPressed: () => _limit(5),
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            _switch(
              'Đọc to khi vượt mức',
              s.voice ? null : 'Giọng nói đang tắt trong Cài đặt',
              s.hrWarn,
              (x, v) => x.hrWarn = v,
            ),
            _switch(
              'Đọc nhịp tim khi báo quãng đường',
              null,
              s.hrSay,
              (x, v) => x.hrSay = v,
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 4, 4, 0),
              child: Text(
                'Các mức Nhẹ, Vừa sức, Nặng ước tính theo năm sinh, chỉ để tham khảo. '
                'Có bệnh tim, huyết áp hoặc đang uống thuốc thì hỏi bác sĩ mức nên dừng. '
                'App không phát hiện được cơn đau tim hay rối loạn nhịp: thấy đau ngực, '
                'khó thở, choáng thì dừng lại và gọi 115.',
                style: _dim,
              ),
            ),
            if (h.paired)
              TextButton(
                onPressed: h.forget,
                child: const Text('Bỏ dây đeo này'),
              ),
          ],
        ),
      );
    },
  );
}

class _BirthDialog extends StatefulWidget {
  final int year;
  const _BirthDialog(this.year);
  @override
  State<_BirthDialog> createState() => _BirthDialogState();
}

class _BirthDialogState extends State<_BirthDialog> {
  late final _c = TextEditingController(
    text: widget.year == 0 ? '' : '${widget.year}',
  );
  String? _err;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _ok() {
    final y = int.tryParse(_c.text) ?? 0;
    final now = DateTime.now().year;
    if (y < now - 100 || y > now - 10) {
      setState(() => _err = 'Nhập đủ 4 số, ví dụ 1960');
      return;
    }
    Navigator.pop(context, y);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Năm sinh'),
    content: TextField(
      controller: _c,
      autofocus: true,
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(4),
      ],
      style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
      decoration: InputDecoration(hintText: '1960', errorText: _err),
      onSubmitted: (_) => _ok(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Thôi'),
      ),
      FilledButton(onPressed: _ok, child: const Text('Lưu')),
    ],
  );
}

/// Khung gọn ngay dưới bản đồ Tổng kết; bấm để xem biểu đồ và từng đoạn
class HeartCard extends StatelessWidget {
  final HrLog log;
  final bool walk;
  const HeartCard(this.log, {this.walk = false, super.key});

  Widget _num(String label, int v) => Expanded(
    flex: 4,
    // số và chữ thu nhỏ riêng: chữ dài không làm hai số to nhỏ khác nhau
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '$v',
            style: TextStyle(
              fontSize: 32,
              height: 1.1,
              fontWeight: FontWeight.w900,
              color: log.maxHr <= 0 ? kAccent : HrZone.of(v, log.maxHr).color,
            ),
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label, style: _dim),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    child: Material(
      color: kPanel,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => HeartDetailScreen(log, walk: walk)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.favorite, color: kDanger, size: 20),
                  SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Nhịp tim (nhịp/phút)',
                      style: TextStyle(
                        color: kAccent,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  _num('Trung bình', log.avg),
                  const SizedBox(width: 8),
                  _num('Cao nhất', log.peak),
                  const SizedBox(width: 8),
                  const Expanded(
                    flex: 5,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Row(
                        children: [
                          Text(
                            'Từng đoạn',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: kAccent,
                            ),
                          ),
                          Icon(Icons.chevron_right, color: kAccent),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Nhịp tim của một chuyến: bảng từng đoạn, biểu đồ, số phút từng mức
class HeartDetailScreen extends StatelessWidget {
  final HrLog log;
  final bool walk;
  const HeartDetailScreen(this.log, {this.walk = false, super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const FittedBox(child: Text('Nhịp tim cả chuyến'))),
    body: ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: kPanel,
            borderRadius: BorderRadius.circular(16),
          ),
          child: HeartStages(log.points, maxHr: log.maxHr, walk: walk),
        ),
        HeartSummary(log),
      ],
    ),
  );
}

/// Khung nhịp tim: trung bình, cao nhất, biểu đồ, số phút từng mức
class HeartSummary extends StatelessWidget {
  final HrLog log;
  const HeartSummary(this.log, {super.key});

  Widget _num(String label, int v) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: _dim),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '$v',
            style: const TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w900,
              color: kAccent,
            ),
          ),
        ),
      ],
    ),
  );

  static String _min(int sec) => sec == 0
      ? '0 phút'
      : sec < 60
      ? 'dưới 1 phút'
      : '${(sec / 60).round()} phút';

  @override
  Widget build(BuildContext context) {
    final z = log.zones;
    final total = z.values.fold(0, (a, b) => a + b);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kPanel,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Nhịp tim (nhịp/phút)',
            style: TextStyle(color: kAccent, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Row(
            children: [_num('Trung bình', log.avg), _num('Cao nhất', log.peak)],
          ),
          if (log.samples.length > 1) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 130,
              width: double.infinity,
              child: CustomPaint(painter: _HrPainter(log)),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_min(log.samples.first.$1), style: _dim),
                Text(_min(log.samples.last.$1), style: _dim),
              ],
            ),
          ],
          const SizedBox(height: 10),
          if (total > 0)
            for (final e in z.entries) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      e.key.label,
                      style: const TextStyle(fontSize: 16),
                    ),
                  ),
                  Text(_min(e.value), style: const TextStyle(fontSize: 16)),
                ],
              ),
              const SizedBox(height: 3),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: e.value / total,
                  minHeight: 8,
                  color: e.key.color,
                  backgroundColor: Colors.white12,
                ),
              ),
              const SizedBox(height: 8),
            ]
          else
            const Text(
              'Nhập năm sinh ở Cài đặt > Cảm biến tim để lần sau xem số phút từng mức.',
              style: _dim,
            ),
        ],
      ),
    );
  }
}

class _HrPainter extends CustomPainter {
  final HrLog log;
  _HrPainter(this.log);

  @override
  void paint(Canvas canvas, Size size) {
    final s = log.samples;
    var lo = s.first.$2, hi = s.first.$2;
    for (final (_, b) in s) {
      if (b < lo) lo = b;
      if (b > hi) hi = b;
    }
    if (log.limit > 0 && log.limit > hi) hi = log.limit;
    lo = (lo - 5) ~/ 10 * 10;
    hi = (hi + 14) ~/ 10 * 10;
    const left = 34.0;
    final t0 = s.first.$1, t1 = s.last.$1;
    double x(int t) =>
        left + (t - t0) / (t1 > t0 ? t1 - t0 : 1) * (size.width - left - 2);
    double y(num b) => 8 + (hi - b) / (hi - lo) * (size.height - 16);

    void label(String t, double yy, Color c) {
      final p = TextPainter(
        text: TextSpan(
          text: t,
          style: TextStyle(fontSize: 13, color: c, fontFamily: 'Roboto'),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      p.paint(canvas, Offset(0, yy - p.height / 2));
    }

    final grid = Paint()
      ..color = Colors.white12
      ..strokeWidth = 1;
    final limitY = log.limit > lo ? y(log.limit) : null;
    for (final b in [hi, (hi + lo) ~/ 2, lo]) {
      canvas.drawLine(Offset(left, y(b)), Offset(size.width, y(b)), grid);
      // nhường chỗ cho số của mức báo
      if (limitY == null || (y(b) - limitY).abs() > 15) {
        label('$b', y(b), Colors.white60);
      }
    }
    if (limitY != null) {
      final p = Paint()
        ..color = kDanger
        ..strokeWidth = 1.5;
      for (var a = left; a < size.width; a += 9) {
        canvas.drawLine(Offset(a, limitY), Offset(a + 5, limitY), p);
      }
      label('${log.limit}', limitY, kDanger);
    }

    final path = Path()..moveTo(x(s.first.$1), y(s.first.$2));
    for (var i = 1; i < s.length; i++) {
      final o = Offset(x(s[i].$1), y(s[i].$2));
      // mất tín hiệu thì để hở, không nối bừa
      s[i].$1 - s[i - 1].$1 > 30
          ? path.moveTo(o.dx, o.dy)
          : path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = kAccent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_HrPainter old) => old.log != log;
}

/// Bảng nhịp tim từng đoạn. [live]: đang đi – đoạn mới nhất nằm trên cùng.
class HeartStages extends StatelessWidget {
  final List<HrPoint> points;
  final int maxHr;
  final bool walk, live;
  const HeartStages(
    this.points, {
    super.key,
    this.maxHr = 0,
    this.walk = false,
    this.live = false,
  });

  static String _n(double v) =>
      (v - v.round()).abs() < 0.05 ? '${v.round()}' : fmtNum(v);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppSettings.i,
    builder: (context, _) {
      final hasKm = points.isNotEmpty && points.last.m >= 0;
      final byKm = AppSettings.i.hrByKm && hasKm;
      final min = walk ? 5 : 10, meters = walk ? 500 : 5000;
      final l = hrStages(points, min: min, meters: byKm ? meters : null);
      final top = live ? null : hardest(l);

      String span(HrStage s, bool now) {
        // phút lẻ cuối chuyến làm tròn, km giữ một số lẻ
        final to = byKm ? _n(s.to) : '${s.to.round()}';
        return '${_n(s.from)}–${now ? 'nay' : to}';
      }

      Widget cell(String t, int flex, {TextStyle? style, bool left = false}) =>
          Expanded(
            flex: flex,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: left ? Alignment.centerLeft : Alignment.centerRight,
                child: Text(t, maxLines: 1, style: style),
              ),
            ),
          );

      Widget row(HrStage s, bool now) {
        const v = TextStyle(
          fontSize: 18,
          fontFeatures: [FontFeature.tabularFigures()],
        );
        final a = s.avg;
        return Container(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
          decoration: BoxDecoration(
            color: now ? Colors.white10 : null,
            border: const Border(top: BorderSide(color: Colors.white12)),
          ),
          child: Row(
            children: [
              cell(span(s, now), 30, style: v, left: true),
              cell(s.kmh == null ? '–' : fmtNum(s.kmh!), 22, style: v),
              cell(
                a == null ? '–' : '$a',
                25,
                style: v.copyWith(
                  fontWeight: FontWeight.w900,
                  color: a == null || maxHr <= 0
                      ? null
                      : HrZone.of(a, maxHr).color,
                ),
              ),
              cell(s.peak == null ? '–' : '${s.peak}', 25, style: v),
            ],
          ),
        );
      }

      Widget pick(String t, bool km) {
        final on = byKm == km;
        return Expanded(
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              backgroundColor: on ? kStart : null,
              foregroundColor: on ? Colors.black : Colors.white,
            ),
            onPressed: () => AppSettings.i.update((x) => x.hrByKm = km),
            child: FittedBox(
              child: Text(
                t,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!live)
            const Text(
              'Nhịp tim từng đoạn',
              style: TextStyle(color: kAccent, fontWeight: FontWeight.w800),
            ),
          const SizedBox(height: 8),
          if (hasKm)
            Row(
              children: [
                pick('$min phút', false),
                const SizedBox(width: 10),
                pick(walk ? '500 m' : '5 km', true),
              ],
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
            child: Row(
              children: [
                cell(byKm ? 'Km' : 'Phút', 30, style: _dim, left: true),
                cell('km/h', 22, style: _dim),
                cell('Nhịp TB', 25, style: _dim),
                cell('Cao nhất', 25, style: _dim),
              ],
            ),
          ),
          if (l.isEmpty) const Text('Chưa có số liệu.', style: _dim),
          for (var i = 0; i < l.length; i++)
            if (live) row(l[l.length - 1 - i], i == 0) else row(l[i], false),
          if (top != null) ...[
            const SizedBox(height: 10),
            Text(
              'Nặng nhất: ${byKm ? 'km' : 'phút'} ${span(top, false)}, '
              'trung bình ${top.avg} nhịp',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ],
          if (maxHr <= 0)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Nhập năm sinh ở Cài đặt > Cảm biến tim để số nhịp có màu theo mức.',
                style: _dim,
              ),
            ),
        ],
      );
    },
  );
}

/// Chạm dòng nhịp tim lúc đang đi: nhịp hiện tại và bảng từng đoạn
class HeartStagesScreen extends StatelessWidget {
  const HeartStagesScreen({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([Tracker.i, Heart.i, AppSettings.i]),
    builder: (context, _) {
      final s = AppSettings.i, t = Tracker.i;
      final maxHr = s.birthYear == 0 ? 0 : maxHrOf(s.birthYear);
      return Scaffold(
        appBar: AppBar(
          title: const FittedBox(child: Text('Nhịp tim từng đoạn')),
          actions: [
            IconButton(
              tooltip: 'Cảm biến tim',
              icon: const Icon(Icons.settings, color: kAccent),
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const HeartScreen())),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
          children: [
            HeartBar(
              bpm: Heart.i.bpm,
              status: heartText(Heart.i),
              limit: s.hrLimit,
              maxHr: maxHr,
            ),
            HeartStages(
              t.hr.points,
              maxHr: maxHr,
              walk: s.mode.isWalk,
              live: true,
            ),
            const SizedBox(height: 10),
            const Text(
              'Đoạn đang đi nằm trên cùng. Không tính lúc dừng. '
              'Dấu – là đoạn mất tín hiệu dây đeo.',
              style: _dim,
            ),
          ],
        ),
      );
    },
  );
}
