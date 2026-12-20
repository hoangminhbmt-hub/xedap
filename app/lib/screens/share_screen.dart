import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';

import '../format.dart';
import '../guard.dart';
import '../models.dart';
import '../places.dart';
import '../poi.dart';
import '../maplink.dart';
import '../segments.dart';
import '../weather.dart';
import '../sharing.dart';
import '../storage.dart';
import '../widgets.dart';

enum CardSize { square, story }

enum CardStyle { dark, map }

/// Soạn ảnh chia sẻ: chọn khổ (vuông / Story), kiểu nền (tối / bản đồ), sửa chú thích,
/// rồi gửi thẳng vào Facebook, Messenger, Zalo, Instagram, TikTok, lưu ảnh hoặc mở bảng chia sẻ.
class ShareScreen extends StatefulWidget {
  final Ride ride;
  final SocialApp? target;
  const ShareScreen(this.ride, {this.target, super.key});
  @override
  State<ShareScreen> createState() => _ShareScreenState();
}

class _ShareScreenState extends State<ShareScreen> {
  final _key = GlobalKey();
  // Lời nhắn gửi kèm ảnh: mặc định trống (chỉ gửi ảnh); người dùng tự viết, chèn biểu tượng
  // hoặc bấm ✨ để điền câu số liệu gợi ý.
  final _caption = TextEditingController();
  final _captionKey = GlobalKey();
  static const _emojis = [
    '🚴',
    '💪',
    '🔥',
    '😄',
    '🎉',
    '☀️',
    '🌧️',
    '☕',
    '❤️',
    '👍',
  ];

  void _insert(String s) {
    final v = _caption.value;
    final sel = v.selection.isValid
        ? v.selection
        : TextSelection.collapsed(offset: v.text.length);
    _caption.value = TextEditingValue(
      text: v.text.replaceRange(sel.start, sel.end, s),
      selection: TextSelection.collapsed(offset: sel.start + s.length),
    );
    setState(() {});
  }

  CardSize _size = CardSize.square;
  CardStyle _style = CardStyle.map;
  Map<String, String> _installed = {}; // tên app -> gói đã cài
  bool _busy = false;
  late Ride _r = widget.ride;
  bool _showPlaces = true;
  String? _geoProgress;
  String? _waitMsg; // đang chờ bản đồ tải
  TrackedTileProvider _tiles = TrackedTileProvider();
  String _tilesFor = '';

  // Ảnh nặng về dữ liệu: chỉ tên đường xuất phát / về đích và km các đoạn đường dài
  // (không ghi quán xá, trường, chùa… – những thứ đó xem trong app hoặc link bản đồ).
  List<MapLabel> get _labels => _showPlaces ? shareLabels(_r) : const [];

  bool _skipped = false; // đã bấm Bỏ qua

  void _skip() {
    _skipped = true;
    Enrich.cancel(_r.id);
    setState(() => _geoProgress = 'Đang dừng…');
  }

  Future<void> _lookup() async {
    final before = Sharing.caption(_r);
    _skipped = false;
    final marks = await lookupRoute(
      _r.points,
      alive: () => mounted && !_skipped,
      progress: (n, t) =>
          setState(() => _geoProgress = 'Đang tra địa danh $n/$t…'),
    );
    if (!mounted) return;
    if (marks.isEmpty) {
      setState(() => _geoProgress = null);
      _snack('Chưa tra được địa danh – kiểm tra kết nối mạng.');
      return;
    }
    final updated = _r.withPlaces(marks);
    await RideStore.save(updated);
    if (!mounted) return;
    setState(() {
      _r = updated;
      _geoProgress = null;
      if (_caption.text == before) _caption.text = Sharing.caption(updated);
    });
  }

  /// Tự bổ sung tên đường (nếu thiếu) và địa điểm dọc đường (nếu chưa tìm)
  Future<void> _enrich() async {
    if (!Enrich.needed(_r)) return;
    final before = _r;
    final r = await Enrich.run(
      _r,
      progress: (m) {
        if (mounted) setState(() => _geoProgress = m);
      },
    );
    if (!mounted) return;
    setState(() {
      _r = r;
      _geoProgress = null;
    });
    _afterEnrich(before);
  }

  void _afterEnrich(Ride before) {
    if (_caption.text == Sharing.caption(before))
      _caption.text = Sharing.caption(_r);
  }

  @override
  void initState() {
    super.initState();
    _enrich();
    if (widget.target?.name == 'Instagram' || widget.target?.name == 'TikTok') {
      _size = CardSize.story;
    }
    _loadInstalled();
  }

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  Future<void> _loadInstalled() async {
    final all = [for (final a in socialApps) ...a.pkgs];
    final have = await Guard.installed(all);
    final m = <String, String>{};
    for (final a in socialApps) {
      for (final p in a.pkgs) {
        if (have.contains(p)) {
          m[a.name] = p;
          break;
        }
      }
    }
    if (mounted) setState(() => _installed = m);
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  /// Chụp thẻ; kiểu Bản đồ thì chờ các ô bản đồ tải xong trước.
  Future<String> _image() async {
    if (_style == CardStyle.map) {
      // Hiện tiến độ: "Đang tải bản đồ 38/42"
      void progress() {
        if (mounted)
          setState(
            () =>
                _waitMsg = 'Đang tải bản đồ ${_tiles.done}/${_tiles.requested}',
          );
      }

      progress();
      // cập nhật định kỳ (không nghe trực tiếp: ô có thể được xin giữa lúc dựng khung hình)
      final ticker = Timer.periodic(
        const Duration(milliseconds: 300),
        (_) => progress(),
      );
      var ok = await _tiles.waitIdle(const Duration(seconds: 8));
      // Chỉ còn 1–2 ô ở chỗ không có cung đường: gửi luôn, khỏi hỏi
      if (!ok && _tiles.pending.value <= 2 && _tiles.missingOffRoute) ok = true;
      while (!ok && mounted) {
        final more = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Bản đồ chưa tải xong'),
            content: Text(
              'Còn ${_tiles.pending.value}/${_tiles.requested} ô bản đồ chưa tải (mạng chậm '
              'hoặc mất mạng). Gửi luôn thì chỗ thiếu là ô xám trống. Gửi luôn hay chờ thêm?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Gửi luôn'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Chờ thêm'),
              ),
            ],
          ),
        );
        if (more != true) break;
        ok = await _tiles.waitIdle(const Duration(seconds: 8));
      }
      ticker.cancel();
      if (mounted) setState(() => _waitMsg = null);
    }
    // 360 x 6 = 2160 px (khổ dọc 2160 x 3840): gửi "HD" trong Zalo để giữ độ nét
    return Sharing.capture(
      _key,
      'hanh_trinh_${widget.ride.id}_${_size.name}_${_style.name}_${_labels.length}',
      pixelRatio: 6,
    );
  }

  Future<void> _run(Future<void> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      _snack('Không chia sẻ được: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _sendTo(SocialApp a) => _run(() async {
    final pkg = _installed[a.name];
    final path = await _image();
    final text = _caption.text.trim();
    if (text.isNotEmpty) await Clipboard.setData(ClipboardData(text: text));
    final ok = pkg != null && await Guard.shareTo(pkg, path, 'image/png', text);
    if (!ok) {
      await Sharing.shareSheet(path, text);
    } else {
      final hd = a.name == 'Zalo'
          ? ' Trong Zalo bấm "HD" trước khi gửi để ảnh nét.'
          : '';
      final paste = text.isEmpty
          ? ''
          : 'Đã chép lời nhắn – nếu ô chữ trống, nhấn giữ để Dán.';
      if (hd.isNotEmpty || paste.isNotEmpty) _snack('$paste$hd'.trim());
    }
  });

  Future<void> _save() => _run(() async {
    final path = await _image();
    if (await Guard.saveImage(path)) {
      _snack('Đã lưu ảnh vào thư viện (album HanhTrinh).');
    } else {
      await Sharing.shareSheet(path, _caption.text.trim());
    }
  });

  /// Link bản đồ tương tác: người nhận mở trên trình duyệt, phóng to như Google Maps
  Future<void> _sendLink() => _run(() async {
    final url = mapLink(_r, [
      ...shareLabels(_r).where((l) => l.kind == LabelKind.seg),
      ...mapLabels(_r.places, _r.latLngs, max: 10),
      ...poiLabels(_r.pois),
    ]);
    final text =
        '🗺️ Xem bản đồ cung đường, phóng to để thấy tên đường và địa điểm:\n$url';
    await Clipboard.setData(ClipboardData(text: text));
    await Sharing.shareText(text);
  });

  Future<void> _other() => _run(() async {
    final path = await _image();
    await Sharing.shareSheet(path, _caption.text.trim());
  });

  @override
  Widget build(BuildContext context) {
    final t = widget.target;
    final apps = socialApps
        .where((a) => _installed.containsKey(a.name))
        .toList();
    final h = _size == CardSize.square ? 360.0 : 640.0;
    final story = _size == CardSize.story;
    // Mỗi lần dựng lại bản đồ (đổi khổ / kiểu) cần bộ theo dõi ô bản đồ mới:
    // TileLayer tự huỷ tile provider khi bị gỡ.
    // Khoá gồm cả bật/tắt nhãn: đổi nền (có chữ / không chữ) là dựng TileLayer mới
    final mk = '${_size.name}-${_style.name}-${_labels.isNotEmpty}';
    if (mk != _tilesFor) {
      _tilesFor = mk;
      _tiles = TrackedTileProvider();
    }
    final others = apps.where((a) => a.name != t?.name).toList();
    final geoBusy = _geoProgress != null;
    final typing =
        MediaQuery.viewInsetsOf(context).bottom > 0; // bàn phím đang mở
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chia sẻ'),
        actions: [
          IconButton(
            tooltip: 'Lưu ảnh vào máy',
            onPressed: _busy ? null : _save,
            icon: const Icon(Icons.download),
          ),
          IconButton(
            tooltip: 'Gửi link bản đồ (người nhận phóng to được)',
            onPressed: _busy ? null : _sendLink,
            icon: const Icon(Icons.link),
          ),
          IconButton(
            tooltip: 'Xuất GPX (Strava, Garmin)',
            onPressed: _busy ? null : () => _run(() => Sharing.shareGpx(_r)),
            icon: const Icon(Icons.route),
          ),
          IconButton(
            tooltip: 'Hướng dẫn',
            onPressed: _help,
            icon: const Icon(Icons.help_outline),
          ),
        ],
      ),
      // Mọi thứ trong một khung hình: ảnh xem trước co giãn, nút gửi luôn ở đáy
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Container(
                color: Colors.black,
                padding: const EdgeInsets.all(8),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    FittedBox(
                      child: RepaintBoundary(
                        key: _key,
                        // Ảnh không phóng chữ theo cài đặt máy: giống nhau trên mọi điện thoại
                        child: MediaQuery.withNoTextScaling(
                          child: SizedBox(
                            width: 360,
                            height: h,
                            child: _style == CardStyle.dark
                                ? _DarkCard(_r, _labels, story: story)
                                : _MapCard(
                                    _r,
                                    _labels,
                                    _tiles,
                                    story: story,
                                    key: ValueKey(mk),
                                  ),
                          ),
                        ),
                      ),
                    ),
                    if (_waitMsg != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black87,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 10),
                            Text(_waitMsg!),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // Đang tra địa danh / chưa có địa danh: một dòng
            if (geoBusy || _r.places.isEmpty || streetsOf(_r.places).isEmpty)
              SizedBox(
                height: 36,
                child: Row(
                  children: [
                    const SizedBox(width: 16),
                    if (geoBusy)
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      const Icon(
                        Icons.travel_explore,
                        size: 18,
                        color: Colors.white60,
                      ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _geoProgress ??
                            (_r.places.isEmpty
                                ? 'Chuyến này chưa có địa danh'
                                : 'Chuyến này chưa có tên đường'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                    geoBusy
                        ? TextButton(
                            onPressed: _skipped ? null : _skip,
                            child: const Text('Bỏ qua'),
                          )
                        : TextButton(
                            onPressed: _lookup,
                            child: const Text('Tra'),
                          ),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
            // Tuỳ chọn: một hàng, hai nút bằng nhau. Chữ chỉ to theo hệ thống ở mức vừa phải
            // để máy đặt cỡ chữ lớn không làm vỡ hàng. Đang gõ lời nhắn (bàn phím mở) thì ẩn bớt.
            // Chỉ ẩn (Offstage), không gỡ khỏi cây: gỡ đi thì khung lời nhắn bên dưới bị dựng lại,
            // mất con trỏ, bàn phím đóng ngay (lỗi 1.8.7).
            Offstage(
              offstage: typing,
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.15,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 4, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: SegmentedButton<CardSize>(
                          style: _segStyle,
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: CardSize.square,
                              label: _SegText('Vuông'),
                            ),
                            ButtonSegment(
                              value: CardSize.story,
                              label: _SegText('Story'),
                            ),
                          ],
                          selected: {_size},
                          onSelectionChanged: (v) =>
                              setState(() => _size = v.first),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SegmentedButton<CardStyle>(
                          style: _segStyle,
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: CardStyle.dark,
                              label: _SegText('Tối'),
                            ),
                            ButtonSegment(
                              value: CardStyle.map,
                              label: _SegText('Bản đồ'),
                            ),
                          ],
                          selected: {_style},
                          onSelectionChanged: (v) =>
                              setState(() => _style = v.first),
                        ),
                      ),
                      SizedBox(
                        width: 44,
                        child:
                            (_r.places.isNotEmpty ||
                                (_r.pois ?? const []).isNotEmpty)
                            ? IconButton(
                                tooltip: _showPlaces
                                    ? 'Ẩn địa danh trên ảnh'
                                    : 'Hiện địa danh trên ảnh',
                                onPressed: () =>
                                    setState(() => _showPlaces = !_showPlaces),
                                icon: Icon(
                                  _showPlaces
                                      ? Icons.label
                                      : Icons.label_off_outlined,
                                  color: _showPlaces ? kAccent : Colors.white38,
                                ),
                              )
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // Lời nhắn gửi kèm: để trống thì chỉ gửi ảnh. Khoá riêng để giữ con trỏ (và bàn phím)
            // kể cả khi các hàng phía trên thay đổi (vd. tra địa danh xong).
            Padding(
              key: _captionKey,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: TextField(
                controller: _caption,
                minLines: 1,
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
                style: const TextStyle(fontSize: 15),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: kPanel,
                  hintText: 'Lời nhắn (không bắt buộc)',
                  hintStyle: const TextStyle(
                    color: Colors.white38,
                    fontSize: 14,
                  ),
                  contentPadding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  suffixIcon: _caption.text.isEmpty
                      ? IconButton(
                          tooltip: 'Gợi ý: điền số liệu chuyến đi',
                          onPressed: () => setState(
                            () => _caption.text = Sharing.caption(_r),
                          ),
                          icon: const Text('✨', style: TextStyle(fontSize: 20)),
                        )
                      : IconButton(
                          tooltip: 'Xoá lời nhắn',
                          onPressed: () => setState(() => _caption.clear()),
                          icon: const Icon(Icons.close, color: Colors.white54),
                        ),
                ),
              ),
            ),
            // Biểu tượng vui: chạm là chèn vào lời nhắn (vừa một hàng, không cuộn)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
              child: Row(
                children: [
                  for (final e in _emojis)
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _insert(e),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Center(
                            child: FittedBox(
                              child: Text(
                                e,
                                style: const TextStyle(fontSize: 22),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // Nút gửi: luôn ở đáy
            if (t != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: t.color,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _busy ? null : () => _sendTo(t),
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(t.icon),
                  label: Text(
                    'Gửi lên ${t.name}',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            Offstage(
              offstage: typing,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    for (final a in others)
                      _AppButton(
                        a.name,
                        a.icon,
                        a.color,
                        _busy ? null : () => _sendTo(a),
                      ),
                    _AppButton(
                      'Khác…',
                      Icons.more_horiz,
                      const Color(0xFF3A3F47),
                      _busy ? null : _other,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _help() => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Mẹo chia sẻ'),
      content: const Text(
        'Chú thích được tự chép vào bộ nhớ tạm: Facebook và Instagram không cho app khác '
        'điền sẵn chữ, bạn nhấn giữ ô viết bài > Dán.\n\n'
        'Nút ⬇ trên cùng: lưu ảnh vào máy. Nút đường đi: xuất GPX để nhập vào Strava, Garmin.\n\n'
        'Ảnh rất nét (2160 điểm ảnh): tên đường, địa điểm nhỏ – phóng ảnh lên để đọc. '
        'Gửi Zalo nhớ bấm "HD" để không bị giảm nét.\n\n'
        'Nút 🔗: gửi link bản đồ – người nhận mở trên trình duyệt, phóng to kéo như Google Maps. '
        'Ai có link đều xem được cả lộ trình, kể cả điểm xuất phát.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Đã hiểu'),
        ),
      ],
    ),
  );
}

const _segStyle = ButtonStyle(
  visualDensity: VisualDensity.compact,
  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 4)),
  minimumSize: WidgetStatePropertyAll(Size(0, 40)),
);

/// Chữ trong nút chọn: một dòng, không gãy chữ (co nhỏ nếu thiếu chỗ)
class _SegText extends StatelessWidget {
  final String text;
  const _SegText(this.text);
  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(text, maxLines: 1, softWrap: false),
  );
}

class _AppButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  const _AppButton(this.label, this.icon, this.color, this.onTap);

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: SizedBox(
      width: 66,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: color,
              child: Icon(icon, color: Colors.white, size: 20),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    ),
  );
}

// ---------------- Mẫu ảnh ----------------

class _Header extends StatelessWidget {
  final Ride r;
  final bool showRoute;
  const _Header(this.r, {this.showRoute = true});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Icon(modeIcon(r.mode), color: kAccent, size: 20),
          const SizedBox(width: 6),
          Text(
            'HÀNH TRÌNH • ${r.mode.label}',
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              color: kAccent,
              fontSize: 14,
            ),
          ),
        ],
      ),
      const SizedBox(height: 2),
      Text(
        '${fmtDate(r.start)}–${endClock(r)}',
        style: const TextStyle(color: Colors.white70, fontSize: 12),
      ),
      if (r.weather != null) ...[
        const SizedBox(height: 3),
        WeatherText(r, fontSize: 10.5),
      ],
      if (showRoute && r.places.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text(
          '📍 ${routeText(r.places, max: 4)}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
      ],
    ],
  );
}

/// Số liệu: Story thì chữ lớn nhiều dòng, ảnh vuông thì gọn một hàng.
class _Numbers extends StatelessWidget {
  final Ride r;
  final bool story;
  const _Numbers(this.r, this.story);
  @override
  Widget build(BuildContext context) {
    final km = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: rideDist(r),
            style: TextStyle(
              fontSize: story ? 64 : 40,
              fontWeight: FontWeight.w900,
              height: 1,
            ),
          ),
          TextSpan(
            text: ' ${rideDistUnit(r)}',
            style: const TextStyle(fontSize: 18, color: Colors.white70),
          ),
        ],
      ),
    );
    if (story) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          km,
          const SizedBox(height: 10),
          Wrap(
            spacing: 18,
            runSpacing: 8,
            children: [
              Stat('Thời gian', fmtDur(r.movingSec)),
              if (r.mode.isWalk) ...[
                Stat('Nhịp đi', fmtPace(r.avgKmh), '/km'),
                Stat('Số bước', '~${fmtThousands(stepsOf(r.distanceM))}'),
              ] else ...[
                Stat('Trung bình', fmtNum(r.avgKmh), 'km/h'),
                Stat('Tối đa', fmtNum(r.maxKmh), 'km/h'),
                Stat('Leo dốc', '${r.elevGain.round()}', 'm'),
              ],
              if (r.mode != VehicleMode.moto)
                Stat('Calo', '${r.kcal.round()}', 'kcal'),
            ],
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        km,
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            children: [
              _Mini('Thời gian', fmtDur(r.movingSec)),
              const SizedBox(width: 16),
              if (r.mode.isWalk) ...[
                _Mini('Nhịp đi', fmtPace(r.avgKmh), '/km'),
                const SizedBox(width: 16),
                _Mini('Số bước', '~${fmtThousands(stepsOf(r.distanceM))}'),
                const SizedBox(width: 16),
                _Mini('Calo', '${r.kcal.round()}', 'kcal'),
              ] else ...[
                _Mini('Trung bình', fmtNum(r.avgKmh), 'km/h'),
                const SizedBox(width: 16),
                _Mini('Tối đa', fmtNum(r.maxKmh), 'km/h'),
                const SizedBox(width: 16),
                if (r.mode == VehicleMode.bike) ...[
                  _Mini('Calo', '${r.kcal.round()}', 'kcal'),
                  const SizedBox(width: 16),
                ],
                _Mini('Leo dốc', '${r.elevGain.round()}', 'm'),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Mini extends StatelessWidget {
  final String label, value, unit;
  const _Mini(this.label, this.value, [this.unit = '']);
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label, style: const TextStyle(fontSize: 11, color: Colors.white60)),
      Text.rich(
        TextSpan(
          children: [
            TextSpan(text: value),
            if (unit.isNotEmpty)
              TextSpan(
                text: ' $unit',
                style: const TextStyle(fontSize: 10, color: Colors.white60),
              ),
          ],
        ),
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        maxLines: 1,
      ),
    ],
  );
}

/// Tiêu đề một dòng nhỏ (ảnh bản đồ): loại xe · ngày giờ; [showRoute] thêm dòng lộ trình.
class _SlimHeader extends StatelessWidget {
  final Ride r;
  final bool showRoute;
  const _SlimHeader(this.r, {this.showRoute = true});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        children: [
          Icon(modeIcon(r.mode), color: kAccent, size: 14),
          const SizedBox(width: 4),
          Text(
            'HÀNH TRÌNH',
            style: const TextStyle(
              fontWeight: FontWeight.w900,
              color: kAccent,
              fontSize: 11,
            ),
          ),
          Expanded(
            child: Text(
              '  ${fmtDate(r.start)}–${endClock(r)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 10),
            ),
          ),
        ],
      ),
      if (showRoute && r.places.isNotEmpty)
        Text(
          '📍 ${routeText(r.places, max: 4)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      if (r.weather != null) ...[
        const SizedBox(height: 2),
        WeatherText(r, fontSize: kWxFont),
      ],
    ],
  );
}

/// Giờ về (giờ:phút)
String endClock(Ride r) {
  final e = r.start.add(Duration(seconds: r.elapsedSec));
  return '${e.hour.toString().padLeft(2, '0')}:${e.minute.toString().padLeft(2, '0')}';
}

/// Cỡ chữ thời tiết trên ảnh (nhỏ – nhìn thoáng thấy, phóng ảnh đọc kỹ) và chiều cao 2 dòng
const kWxFont = 9.5;
const kWxHeight = 26.0;

/// Hai dòng thời tiết: nhiệt độ cam đậm, ngược gió đỏ nhạt
class WeatherText extends StatelessWidget {
  final Ride r;
  final double fontSize;
  final Color color;

  /// true (ảnh chia sẻ): mỗi dòng một hàng; false (trong app): xuống dòng thoải mái
  final bool oneLine;
  const WeatherText(
    this.r, {
    this.fontSize = 10,
    this.color = Colors.white,
    this.oneLine = true,
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final l = weatherLines(r);
    if (l == null) return const SizedBox.shrink();
    final (temp, rest1, line2) = l;
    final base = TextStyle(fontSize: fontSize, color: color, height: 1.25);
    final cut = line2.indexOf('ngược gió');
    final end = cut < 0 ? -1 : line2.indexOf(' · ', cut);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text.rich(
          TextSpan(
            style: base,
            children: [
              TextSpan(
                text: temp,
                style: const TextStyle(
                  color: Color(0xFFFFB74D),
                  fontWeight: FontWeight.w900,
                ),
              ),
              TextSpan(text: rest1),
            ],
          ),
          maxLines: oneLine ? 1 : null,
          overflow: oneLine ? TextOverflow.ellipsis : null,
        ),
        Text.rich(
          TextSpan(
            style: base,
            children: [
              if (cut < 0)
                TextSpan(text: line2)
              else ...[
                TextSpan(text: line2.substring(0, cut)),
                TextSpan(
                  text: end < 0
                      ? line2.substring(cut)
                      : line2.substring(cut, end),
                  style: const TextStyle(
                    color: Color(0xFFFF8A80),
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (end >= 0) TextSpan(text: line2.substring(end)),
              ],
            ],
          ),
          maxLines: oneLine ? 1 : null,
          overflow: oneLine ? TextOverflow.ellipsis : null,
        ),
      ],
    );
  }
}

/// Số liệu một dòng nhỏ (ảnh bản đồ): km đậm, còn lại chữ nhỏ.
class _SlimNumbers extends StatelessWidget {
  final Ride r;
  const _SlimNumbers(this.r);
  @override
  Widget build(BuildContext context) {
    const v = TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w800,
      color: Colors.white,
    );
    const u = TextStyle(fontSize: 10, color: Colors.white70);
    Widget item(String icon, String value, [String unit = '']) => Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$icon ',
            style: const TextStyle(fontSize: 12, color: Colors.white70),
          ),
          TextSpan(text: value, style: v),
          if (unit.isNotEmpty) TextSpan(text: ' $unit', style: u),
        ],
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: rideDist(r),
                style: const TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w900,
                  height: 1,
                  color: Colors.white,
                ),
              ),
              TextSpan(
                text: ' ${rideDistUnit(r)}',
                style: const TextStyle(fontSize: 13, color: Colors.white70),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                item('⏱', fmtDur(r.movingSec)),
                const SizedBox(width: 10),
                if (r.mode.isWalk) ...[
                  item('nhịp', fmtPace(r.avgKmh), '/km'),
                  const SizedBox(width: 10),
                  item('👣', '~${fmtThousands(stepsOf(r.distanceM))}'),
                  const SizedBox(width: 10),
                  item('🔥', '${r.kcal.round()}', 'kcal'),
                ] else ...[
                  item('TB', fmtNum(r.avgKmh)),
                  const SizedBox(width: 10),
                  item('max', fmtNum(r.maxKmh), 'km/h'),
                  const SizedBox(width: 10),
                  if (r.mode == VehicleMode.bike) ...[
                    item('🔥', '${r.kcal.round()}', 'kcal'),
                    const SizedBox(width: 10),
                  ],
                  item('⛰', '${r.elevGain.round()}', 'm'),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DarkCard extends StatelessWidget {
  final Ride r;
  final List<MapLabel> labels;
  final bool story;
  const _DarkCard(this.r, this.labels, {required this.story});
  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.fromLTRB(18, 16, 18, story ? 18 : 14),
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF1A1E24), Color(0xFF07080A)],
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Header(r, showRoute: story || labels.isEmpty),
        Expanded(
          child: CustomPaint(
            painter: RoutePainter(r.latLngs, labels),
            size: Size.infinite,
          ),
        ),
        _Numbers(r, story),
      ],
    ),
  );
}

class _MapCard extends StatelessWidget {
  final Ride r;
  final List<MapLabel> labels;
  final TrackedTileProvider tiles;
  final bool story;
  const _MapCard(
    this.r,
    this.labels,
    this.tiles, {
    required this.story,
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final pts = r.latLngs;
    tiles.route = pts;
    final showRoute = story || labels.isEmpty;
    final wx = r.weather != null
        ? kWxHeight
        : 0.0; // dải trên cao thêm cho 2 dòng thời tiết
    // Bản đồ dựng to gấp k lần rồi thu vào khung: mức phóng cao hơn, tên đường và địa điểm
    // nhỏ mà vẫn nét trong ảnh 2160 px – nhìn tổng thể gọn, phóng ảnh lên đọc được.
    const k = 3.0;
    final h = story ? 640.0 : 360.0;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (pts.length > 1)
          FittedBox(
            fit: BoxFit.fill,
            child: SizedBox(
              width: 360 * k,
              height: h * k,
              child: FlutterMap(
                options: MapOptions(
                  initialCameraFit: CameraFit.coordinates(
                    coordinates: pts,
                    // chừa chỗ cho tiêu đề ở trên (và nhãn), dải số liệu ở dưới
                    padding:
                        EdgeInsets.fromLTRB(
                          22,
                          (showRoute ? 64 : 46) + wx,
                          22,
                          story ? 80 : 74,
                        ) *
                        k,
                    maxZoom: 18,
                  ),
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.none,
                  ),
                ),
                children: [
                  osmTiles(provider: tiles, panBuffer: 0),
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: pts,
                        strokeWidth: 6 * k,
                        color: Colors.black54,
                      ),
                      Polyline(
                        points: pts,
                        strokeWidth: 4 * k,
                        color: const Color(0xFFFF6B00),
                      ),
                    ],
                  ),
                  // mũi tên chiều đi (dưới nhãn)
                  RouteArrowLayer(
                    pts,
                    meters: r.distanceM,
                    size: 5.8 * k,
                    avoid: [pts.first, pts.last, for (final l in labels) l.pos],
                  ),
                  MapLabelLayer(
                    labels,
                    size: LabelSize.hd,
                    avoid: pts,
                    keepOut:
                        EdgeInsets.fromLTRB(
                          0,
                          (showRoute ? 50 : 32) + wx,
                          0,
                          story ? 70 : 64,
                        ) *
                        k,
                  ),
                ],
              ),
            ),
          ),
        // Dải tối mỏng phía trên cho tiêu đề
        Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            height: (showRoute ? 54 : 36) + wx,
            width: double.infinity,
            child: DecoratedBox(
              // Có thời tiết: giữ tối đậm tới hết dòng chữ cuối rồi mới mờ dần
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: wx > 0 ? const [0, 0.8, 1] : const [0, 1],
                  colors: wx > 0
                      ? const [
                          Color(0xD9000000),
                          Color(0xC8000000),
                          Color(0x00000000),
                        ]
                      : const [Color(0xD9000000), Color(0x00000000)],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 12,
          right: 12,
          top: 8,
          child: _SlimHeader(r, showRoute: showRoute),
        ),
        // Dải số liệu một dòng ở đáy
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            color: const Color(0xE6101215),
            padding: EdgeInsets.fromLTRB(12, 8, 12, story ? 14 : 10),
            child: _SlimNumbers(r),
          ),
        ),
        Positioned(
          right: 4,
          bottom: story ? 66 : 60,
          child: Container(
            color: Colors.white70,
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: const Text(
              kMapCredit,
              style: TextStyle(fontSize: 7, color: Colors.black87),
            ),
          ),
        ),
      ],
    );
  }
}
