import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../fc_place.dart';
import '../places.dart';
import '../settings.dart';
import '../stay.dart' show searchSpots;
import '../widgets.dart';

/// Bảng "Xem dự báo ở đâu?": vị trí điện thoại / nơi đã lưu / tìm theo tên / chọn trên bản đồ.
/// Trả về true nếu đã đổi nơi.
Future<bool> showPlacePicker(BuildContext context, {LatLng? near}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kBg,
      builder: (_) => _PlaceSheet(near),
    ) ==
    true;

/// Mục Du lịch: chọn nơi muốn đạp xe (không đổi nơi xem dự báo). null = không chọn.
Future<FcPlace?> pickRidePlace(
  BuildContext context, {
  FcPlace? here,
  FcPlace? current,
  LatLng? near,
}) => showModalBottomSheet<FcPlace>(
  context: context,
  isScrollControlled: true,
  backgroundColor: kBg,
  builder: (_) => _PlaceSheet(near, ride: true, here: here, current: current),
);

class _PlaceSheet extends StatefulWidget {
  final LatLng? near;
  final bool ride; // chọn nơi đạp xe (mục Du lịch) thay vì nơi xem dự báo
  final FcPlace? here, current;
  const _PlaceSheet(this.near, {this.ride = false, this.here, this.current});
  @override
  State<_PlaceSheet> createState() => _PlaceSheetState();
}

class _PlaceSheetState extends State<_PlaceSheet> {
  final _q = TextEditingController();
  final _focus = FocusNode();
  List<FcPlace>? _found;
  bool _busy = false;
  String? _err;

  @override
  void dispose() {
    _q.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Nút ✕: xoá chữ và kết quả cũ, giữ bàn phím để gõ tên mới
  void _clear() {
    _q.clear();
    setState(() {
      _found = null;
      _err = null;
    });
    _focus.requestFocus();
  }

  void _pick(FcPlace? p) {
    if (widget.ride) {
      Navigator.pop(context, p);
      return;
    }
    AppSettings.i.choosePlace(p);
    Navigator.pop(context, true);
  }

  Future<void> _search() async {
    FocusScope.of(context).unfocus();
    if (_q.text.trim().length < 2) {
      setState(() => _err = 'Gõ ít nhất 2 chữ, ví dụ: Đà Lạt');
      return;
    }
    setState(() {
      _busy = true;
      _err = null;
    });
    final r = await (widget.ride ? searchSpots : searchPlaces)(_q.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _found = r;
      _err = r == null
          ? 'Không tìm được (mất mạng?). Thử lại sau.'
          : r.isEmpty
          ? 'Không thấy "${_q.text.trim()}". Thử gõ ngắn hơn (chỉ tên huyện, thị trấn), '
                'hoặc chọn trên bản đồ.'
          : null;
    });
  }

  Future<void> _map() async {
    final p = await Navigator.of(context).push<FcPlace>(
      MaterialPageRoute(builder: (_) => MapPickScreen(widget.near)),
    );
    if (p != null && mounted) _pick(p);
  }

  Widget _tile(
    String title, {
    String? sub,
    required bool on,
    required VoidCallback onTap,
    Widget? trailing,
  }) => Material(
    color: on ? kAccent.withValues(alpha: 0.15) : Colors.transparent,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (sub != null)
                    Text(
                      sub,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Colors.white60,
                      ),
                    ),
                ],
              ),
            ),
            if (on) const Icon(Icons.check_circle, color: kAccent),
            ?trailing,
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = AppSettings.i;
    final cur = widget.ride ? widget.current : s.fcPlace;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.9,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            children: [
              Text(
                widget.ride ? 'Muốn đạp xe ở đâu?' : 'Xem dự báo ở đâu?',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 10),
              if (!widget.ride)
                _tile(
                  '📱 Vị trí điện thoại',
                  sub: 'Nơi bạn đang đứng (mặc định)',
                  on: cur == null,
                  onTap: () => _pick(null),
                )
              else if (widget.here != null)
                _tile(
                  '☀️ ${widget.here!.name}',
                  sub: 'Nơi đang xem dự báo',
                  on: cur != null && cur.same(widget.here!),
                  onTap: () => _pick(widget.here),
                ),
              if (s.savedPlaces.isNotEmpty) ...[
                const Padding(
                  padding: EdgeInsets.only(top: 12, bottom: 4),
                  child: Text(
                    'Đã lưu',
                    style: TextStyle(fontSize: 15, color: Colors.white60),
                  ),
                ),
                for (final p in s.savedPlaces)
                  _tile(
                    '⭐ ${p.name}',
                    on: cur != null && cur.same(p),
                    onTap: () => _pick(p),
                    trailing: widget.ride
                        ? null
                        : IconButton(
                            tooltip: 'Xoá khỏi danh sách',
                            icon: const Icon(
                              Icons.delete_outline,
                              color: Colors.white60,
                            ),
                            onPressed: () => setState(
                              () => s.update((x) {
                                x.savedPlaces = x.savedPlaces
                                    .where((e) => !e.same(p))
                                    .toList();
                                if (x.fcPlace != null && x.fcPlace!.same(p))
                                  x.fcPlace = null;
                              }),
                            ),
                          ),
                  ),
              ],
              Padding(
                padding: const EdgeInsets.only(top: 14, bottom: 6),
                child: Text(
                  widget.ride
                      ? 'Tìm hồ, bãi biển, công viên, thành phố…'
                      : 'Tìm nơi khác – chỉ gõ tên nơi, không cần tên tỉnh',
                  style: const TextStyle(fontSize: 15, color: Colors.white60),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: ValueListenableBuilder(
                      valueListenable: _q,
                      builder: (_, v, _) => TextField(
                        controller: _q,
                        focusNode: _focus,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _search(),
                        style: const TextStyle(fontSize: 18),
                        decoration: InputDecoration(
                          hintText: widget.ride
                              ? 'Hồ Xuân Hương…'
                              : 'Đà Lạt, Bù Đăng…',
                          border: const OutlineInputBorder(),
                          isDense: true,
                          contentPadding: const EdgeInsets.fromLTRB(
                            12,
                            14,
                            4,
                            14,
                          ),
                          suffixIcon: v.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Xoá để gõ tên khác',
                                  onPressed: _clear,
                                  icon: const Icon(Icons.cancel, size: 28),
                                ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      onPressed: _busy ? null : _search,
                      child: _busy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Tìm', style: TextStyle(fontSize: 18)),
                    ),
                  ),
                ],
              ),
              if (_err != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _err!,
                    style: const TextStyle(fontSize: 15, color: kAccent),
                  ),
                ),
              for (final p in _found ?? const <FcPlace>[])
                _tile(
                  p.name,
                  on: false,
                  onTap: () => _pick(p),
                  trailing: const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: Text(
                      'Chọn',
                      style: TextStyle(
                        color: kAccent,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              SizedBox(
                height: 52,
                child: OutlinedButton.icon(
                  onPressed: _map,
                  icon: const Icon(Icons.map_outlined),
                  label: const Text(
                    'Chọn trên bản đồ',
                    style: TextStyle(fontSize: 18),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Chọn nơi trên bản đồ: kéo bản đồ cho dấu ✛ ở giữa nằm đúng chỗ, bấm "Chọn chỗ này".
class MapPickScreen extends StatefulWidget {
  final LatLng? start;
  const MapPickScreen(this.start, {super.key});
  @override
  State<MapPickScreen> createState() => _MapPickScreenState();
}

class _MapPickScreenState extends State<MapPickScreen> {
  final _map = MapController();
  bool _busy = false;

  Future<void> _choose() async {
    final c = _map.camera.center;
    setState(() => _busy = true);
    final p = await Geo.lookup(c.latitude, c.longitude);
    if (!mounted) return;
    final name = p == null
        ? 'Điểm ${c.latitude.toStringAsFixed(3)}, ${c.longitude.toStringAsFixed(3)}'
        : [
            shortPlace(p.ward),
            shortPlace(p.province),
          ].where((e) => e.isNotEmpty).join(', ');
    Navigator.pop(
      context,
      FcPlace(name.isEmpty ? 'Điểm đã chọn' : name, c.latitude, c.longitude),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Chọn trên bản đồ')),
    body: Column(
      children: [
        Expanded(
          child: Stack(
            alignment: Alignment.center,
            children: [
              FlutterMap(
                mapController: _map,
                options: MapOptions(
                  initialCenter: widget.start ?? const LatLng(12.67, 108.04),
                  initialZoom: 9,
                ),
                children: [const ZoomTiles(), osmAttribution()],
              ),
              const IgnorePointer(
                child: Icon(Icons.add, size: 56, color: kDanger),
              ),
            ],
          ),
        ),
        Container(
          color: kBg,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Kéo bản đồ cho dấu ✛ đỏ nằm đúng nơi bạn muốn.',
                  style: TextStyle(fontSize: 16, color: Colors.white70),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 56,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _choose,
                    icon: const Icon(Icons.check),
                    label: const Text(
                      'Chọn chỗ này',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
