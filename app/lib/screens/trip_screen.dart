import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../fc_place.dart';
import '../forecast.dart' show dayShort;
import '../nav.dart' show NavPrefs, Vehicle, navBusy;
import '../poi.dart';
import '../settings.dart';
import '../stay.dart';
import '../widgets.dart';
import 'nav_screen.dart';
import 'place_picker.dart';

const _dim = TextStyle(fontSize: 14, color: Colors.white60);
const _big = TextStyle(fontSize: 17, fontWeight: FontWeight.w700);

/// Mục Du lịch: chọn nơi đạp xe, khoảng cách, loại, ngày -> danh sách / bản đồ chỗ ở.
/// Đóng với kết quả true khi người dùng chọn "Xem dự báo ở đây".
class TripScreen extends StatefulWidget {
  final FcPlace? here; // nơi đang xem dự báo
  const TripScreen({this.here, super.key});
  @override
  State<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends State<TripScreen> {
  Trip? _t;
  List<Stay>? _all; // trong 5 km quanh nơi đạp xe
  bool _busy = false, _failed = false, _onMap = false, _onlySaved = false;
  Stay? _picked; // chỗ đang chọn trên bản đồ
  int _req = 0;

  @override
  void initState() {
    super.initState();
    Trip.load().then((t) {
      if (!mounted) return;
      t.place ??= widget.here;
      setState(() => _t = t);
      _load();
    });
  }

  void _set(void Function(Trip t) f) {
    setState(() => f(_t!));
    _t!.save();
  }

  Future<void> _load() async {
    final p = _t?.place;
    if (p == null) return;
    _RoadKmState._fails = 0;
    final id = ++_req; // đổi nơi giữa chừng: bỏ kết quả cũ
    setState(() {
      _busy = true;
      _failed = false;
      _all = null;
      _picked = null;
    });
    final r = await fetchStays(LatLng(p.lat, p.lng));
    if (!mounted || id != _req) return;
    setState(() {
      _busy = false;
      _all = r;
      _failed = r == null;
    });
  }

  Future<void> _changePlace() async {
    final cur = _t!.place ?? widget.here;
    final p = await pickRidePlace(
      context,
      here: widget.here,
      current: _t!.place,
      near: cur == null ? null : LatLng(cur.lat, cur.lng),
    );
    if (p == null || !mounted) return;
    _set((t) => t.place = p);
    _load();
  }

  Future<void> _dates() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: kPanel,
      isScrollControlled: true,
      builder: (_) => TripDates(_t!),
    );
    if (mounted) _set((_) {});
  }

  Future<void> _open(Stay s) async {
    final fc = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => StayScreen(s, _t!)));
    if (!mounted) return;
    if (fc == true) {
      Navigator.pop(context, true);
    } else {
      setState(() {}); // có thể vừa lưu / bỏ lưu
    }
  }

  Widget _chip(String text, bool on, VoidCallback tap) => Expanded(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Material(
        color: on ? kStart : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(color: on ? kStart : Colors.white38),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: tap,
          child: Container(
            height: 44,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: FittedBox(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: on ? Colors.black : Colors.white,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _box(
    IconData icon,
    String text,
    String action,
    VoidCallback tap, {
    String sub = '',
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: kPanel,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: tap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(icon, color: kAccent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(text, style: _big),
                    if (sub.isNotEmpty) Text(sub, style: _dim),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(action, style: _big.copyWith(color: kAccent)),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _radiusRow(Trip t) => Row(
    children: [
      for (final km in const [1, 3, 5])
        _chip(
          '$km km',
          t.radius == km * 1000,
          () => _set((t) => t.radius = km * 1000),
        ),
    ],
  );

  /// Danh sách đang hiện: (chỗ ở, khoảng cách chim bay; null = nơi đã lưu)
  List<(Stay, double)> _list(Trip t) {
    final p = t.place;
    if (p == null) return const [];
    final c = LatLng(p.lat, p.lng);
    if (_onlySaved) {
      return [for (final s in t.saved) (s, straight(c, s.pos))]
        ..sort((a, b) => a.$2.compareTo(b.$2));
    }
    return nearest(_all ?? const [], c, radius: t.radius, filter: t.filter);
  }

  Widget _status(Trip t, int n) {
    if (_onlySaved || (!_busy && !_failed && n > 0)) {
      return const SizedBox.shrink();
    }
    if (_busy) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 10),
            Text('Đang tìm chỗ ở…', style: _big),
          ],
        ),
      );
    }
    if (_failed) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          children: [
            const Text(
              'Không tải được danh sách (mất mạng hoặc máy chủ bận).',
              textAlign: TextAlign.center,
              style: _big,
            ),
            const SizedBox(height: 10),
            FilledButton(onPressed: _load, child: const Text('Thử lại')),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Text(
        t.place == null
            ? 'Bấm "Chọn" ở trên để chọn nơi muốn đạp xe.'
            : t.radius < 5000
            ? 'Không thấy chỗ ở nào. Thử chọn khoảng cách xa hơn.'
            : 'Không thấy chỗ ở nào trên bản đồ quanh đây.',
        textAlign: TextAlign.center,
        style: _big,
      ),
    );
  }

  Widget _row(Trip t, Stay s, double d) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: kPanel,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _open(s),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.name, style: _big),
                        Text(
                          '${s.typeText}${s.phone == null ? '' : ' · có số điện thoại'}',
                          style: _dim,
                        ),
                      ],
                    ),
                  ),
                  if (t.isSaved(s))
                    const Padding(
                      padding: EdgeInsets.only(left: 6),
                      child: Icon(Icons.star, color: kAccent, size: 20),
                    ),
                  const SizedBox(width: 8),
                  RoadKm(
                    LatLng(t.place!.lat, t.place!.lng),
                    s.pos,
                    d,
                    key: ValueKey(
                      '${t.place!.lat},${t.place!.lng},${s.lat},${s.lng}',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              NavButton(s),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _listView(Trip t) {
    final l = _list(t);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
      itemCount: l.length + 1,
      itemBuilder: (_, i) {
        if (i > 0) return _row(t, l[i - 1].$1, l[i - 1].$2);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _box(
              Icons.directions_bike,
              t.place?.short ?? 'Nơi muốn đạp xe',
              t.place == null ? 'Chọn' : 'Đổi',
              _changePlace,
              sub: t.place?.name.split(',').skip(1).join(',').trim() ?? '',
            ),
            const Text('Cách nơi đạp xe tối đa', style: _dim),
            const SizedBox(height: 4),
            _radiusRow(t),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final (f, name) in const [
                  (StayFilter.all, 'Tất cả'),
                  (StayFilter.hotel, 'Khách sạn'),
                  (StayFilter.other, 'Nhà nghỉ'),
                ])
                  _chip(name, t.filter == f, () => _set((t) => t.filter = f)),
              ],
            ),
            const SizedBox(height: 8),
            _box(
              Icons.calendar_month,
              '${dayShort(t.from)} – ${dayShort(t.to)}',
              'Đổi',
              _dates,
              sub: '${t.nights} đêm, ${t.guests} người',
            ),
            if (t.saved.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    _chip(
                      'Quanh đây',
                      !_onlySaved,
                      () => setState(() => _onlySaved = false),
                    ),
                    _chip(
                      '★ Đã lưu (${t.saved.length})',
                      _onlySaved,
                      () => setState(() => _onlySaved = true),
                    ),
                  ],
                ),
              ),
            if (l.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '${l.length} chỗ ở, gần nhất trước (theo đường chim bay)',
                  style: _dim,
                ),
              ),
            _status(t, l.length),
          ],
        );
      },
    );
  }

  Widget _mapView(Trip t) {
    final p = t.place!;
    final c = LatLng(p.lat, p.lng);
    final l = _list(t);
    final pick = _picked;
    return Column(
      children: [
        if (!_onlySaved)
          Padding(
            padding: const EdgeInsets.fromLTRB(11, 4, 11, 8),
            child: _radiusRow(t),
          ),
        Expanded(
          child: FlutterMap(
            // đổi nơi / khoảng cách: dựng lại để khung vừa vòng tròn mới
            key: ValueKey('${p.lat},${p.lng},${t.radius},$_onlySaved'),
            options: MapOptions(
              initialCameraFit: CameraFit.coordinates(
                coordinates: _onlySaved
                    ? [c, for (final x in l) x.$1.pos]
                    : [
                        for (final b in const [0.0, 90.0, 180.0, 270.0])
                          const Distance().offset(c, t.radius, b),
                      ],
                padding: const EdgeInsets.all(28),
                maxZoom: 16,
              ),
            ),
            children: [
              const ZoomTiles(),
              if (!_onlySaved)
                CircleLayer(
                  circles: [
                    CircleMarker(
                      point: c,
                      radius: t.radius.toDouble(),
                      useRadiusInMeter: true,
                      color: kStart.withValues(alpha: 0.08),
                      borderColor: Colors.green.shade700,
                      borderStrokeWidth: 2,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  // gần nhất vẽ sau cùng để nằm trên
                  for (final (s, _) in l.reversed)
                    if (pick == null || !pick.same(s)) _marker(s, false),
                  Marker(
                    point: c,
                    width: 34,
                    height: 34,
                    child: const IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: kStart,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.directions_bike,
                          size: 22,
                          color: Colors.black,
                        ),
                      ),
                    ),
                  ),
                  if (pick != null) _marker(pick, true),
                ],
              ),
              osmAttribution(),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
            child: pick == null
                ? Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _busy
                          ? 'Đang tìm chỗ ở…'
                          : _failed
                          ? 'Không tải được chỗ ở. Quay lại danh sách để thử lại.'
                          : '${l.length} chỗ ở. Chạm vào một chấm đỏ để xem.',
                      style: _big,
                    ),
                  )
                : _row(t, pick, straight(c, pick.pos)),
          ),
        ),
      ],
    );
  }

  Marker _marker(Stay s, bool on) => Marker(
    point: s.pos,
    width: 36,
    height: 36,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _picked = s),
      child: Center(
        child: Container(
          width: on ? 30 : 18,
          height: on ? 30 : 18,
          decoration: BoxDecoration(
            color: on ? kAccent : kDanger,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.black, width: 2),
          ),
          child: on
              ? const Icon(Icons.hotel, size: 18, color: Colors.black)
              : null,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = _t;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tìm chỗ ở'),
        actions: [
          if (t?.place != null)
            TextButton.icon(
              onPressed: () => setState(() {
                _onMap = !_onMap;
                _picked = null;
              }),
              icon: Icon(_onMap ? Icons.list : Icons.map_outlined),
              label: Text(
                _onMap ? 'Danh sách' : 'Bản đồ',
                style: const TextStyle(fontSize: 15),
              ),
            ),
        ],
      ),
      body: t == null
          ? const SizedBox.shrink()
          : _onMap && t.place != null
          ? _mapView(t)
          : _listView(t),
    );
  }
}

/// Bảng chọn ngày đến, số đêm, số người (nút − / + to)
class TripDates extends StatefulWidget {
  final Trip t;
  const TripDates(this.t, {super.key});
  @override
  State<TripDates> createState() => _TripDatesState();
}

class _TripDatesState extends State<TripDates> {
  Trip get t => widget.t;

  Future<void> _date() async {
    final now = DateTime.now();
    final first = DateTime(now.year, now.month, now.day);
    final d = await showDatePicker(
      context: context,
      initialDate: t.from.isBefore(first) ? first : t.from,
      firstDate: first,
      lastDate: DateTime(now.year + 1, now.month, now.day),
      initialEntryMode: DatePickerEntryMode.calendarOnly,
      helpText: 'Ngày đến',
      cancelText: 'Thôi',
      confirmText: 'Chọn',
      // lịch tiếng Việt, chỉ áp dụng cho bảng này
      builder: (c, child) => Localizations.override(
        context: c,
        locale: const Locale('vi'),
        delegates: GlobalMaterialLocalizations.delegates,
        // chữ quá to làm số ngày trong ô tròn bị cắt
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.15,
          child: child!,
        ),
      ),
    );
    if (d != null && mounted) setState(() => t.from = d);
  }

  Widget _count(String name, int v, int max, ValueChanged<int> set) => Row(
    children: [
      Expanded(child: Text(name, style: _big)),
      IconButton.filledTonal(
        tooltip: 'Bớt',
        iconSize: 28,
        onPressed: v > 1 ? () => setState(() => set(v - 1)) : null,
        icon: const Icon(Icons.remove),
      ),
      SizedBox(
        width: 48,
        child: Text('$v', textAlign: TextAlign.center, style: _big),
      ),
      IconButton.filledTonal(
        tooltip: 'Thêm',
        iconSize: 28,
        onPressed: v < max ? () => setState(() => set(v + 1)) : null,
        icon: const Icon(Icons.add),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Ngày ở và số người',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
            ),
            onPressed: _date,
            icon: const Icon(Icons.calendar_month),
            label: Text('Đến: ${dayShort(t.from)}', style: _big),
          ),
          const SizedBox(height: 10),
          _count('Số đêm', t.nights, 30, (v) => t.nights = v),
          const SizedBox(height: 10),
          _count('Số người', t.guests, 10, (v) => t.guests = v),
          const SizedBox(height: 10),
          Text('Trả phòng: ${dayShort(t.to)}', style: _dim),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
            ),
            onPressed: () => Navigator.pop(context),
            child: const Text('Xong', style: _big),
          ),
        ],
      ),
    ),
  );
}

/// Chi tiết một chỗ ở: đường đạp xe, địa điểm dọc đường, link đặt phòng.
class StayScreen extends StatefulWidget {
  final Stay s;
  final Trip t;
  const StayScreen(this.s, this.t, {super.key});
  @override
  State<StayScreen> createState() => _StayScreenState();
}

class _StayScreenState extends State<StayScreen> {
  Stay get s => widget.s;
  Trip get t => widget.t;
  LatLng get _from => LatLng(t.place!.lat, t.place!.lng);

  BikeRoute? _r;
  bool _routing = true, _finding = false;
  List<(Poi, double)>? _pois;
  late final Future<String?> _town;
  Vehicle _v = Vehicle.car; // loại xe dùng gần nhất

  Future<void> _loadVehicle() async {
    final v = await NavPrefs.vehicle();
    if (mounted) setState(() => _v = v);
  }

  @override
  void initState() {
    super.initState();
    _loadRoute();
    _town = townOf(s.pos);
    _loadVehicle();
  }

  Future<void> _loadRoute() async {
    setState(() => _routing = true);
    final r = await fetchRoute(_from, s.pos);
    if (!mounted) return;
    setState(() {
      _r = r;
      _routing = false;
    });
    if (r != null) _loadPois(r);
  }

  Future<void> _loadPois(BikeRoute r) async {
    setState(() => _finding = true);
    final p = await fetchPois(r.points, radius: 120);
    if (!mounted) return;
    setState(() {
      _finding = false;
      _pois = p == null ? null : alongRoute(p, r.points);
    });
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _go(Uri u) async {
    try {
      if (await launchUrl(u, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) _snack('Không mở được. Kiểm tra lại mạng hoặc trình duyệt.');
  }

  /// Tên thành phố chưa tra xong thì chờ tối đa 3 giây, không có thì tìm bằng tên chỗ ở thôi
  Future<String> _townName() async =>
      await _town.timeout(const Duration(seconds: 3), onTimeout: () => null) ??
      '';

  Future<void> _book(BookSite site) async =>
      _go(bookLink(site, s, await _townName(), t));

  Future<void> _forecast() async {
    final town = await _townName();
    if (!mounted) return;
    AppSettings.i.choosePlace(
      FcPlace([s.name, if (town.isNotEmpty) town].join(', '), s.lat, s.lng),
    );
    Navigator.pop(context, true);
  }

  Widget _num(String v, String name) => Expanded(
    child: Column(
      children: [
        Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 5),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              v,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: kAccent,
              ),
            ),
          ),
        ),
        FittedBox(child: Text(name, style: _dim)),
      ],
    ),
  );

  Widget _panel(Widget child) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: kPanel,
      borderRadius: BorderRadius.circular(12),
    ),
    child: child,
  );

  Widget _head(String x) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 6),
    child: Text(
      x,
      style: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w800,
        color: kAccent,
      ),
    ),
  );

  Widget _site(BookSite site, String name, String sub) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(58),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      onPressed: () => _book(site),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(sub, style: const TextStyle(fontSize: 13)),
              ],
            ),
          ),
          const Icon(Icons.open_in_new),
        ],
      ),
    ),
  );

  Widget _map() {
    final r = _r;
    final pts = r?.points ?? [_from, s.pos];
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        height: 220,
        child: FlutterMap(
          key: ValueKey(r != null), // có đường thì canh lại khung
          options: MapOptions(
            initialCameraFit: CameraFit.coordinates(
              coordinates: [...pts, _from, s.pos],
              padding: const EdgeInsets.all(30),
              maxZoom: 17,
            ),
          ),
          children: [
            const ZoomTiles(),
            if (r != null)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: pts,
                    strokeWidth: 5,
                    color: Colors.deepOrange,
                  ),
                ],
              ),
            MarkerLayer(
              markers: [
                for (final (p, _) in _pois ?? const <(Poi, double)>[])
                  Marker(
                    point: LatLng(p.lat, p.lng),
                    width: 26,
                    height: 26,
                    child: FittedBox(child: Text(p.icon)),
                  ),
                _end(_from, Icons.directions_bike, kStart),
                _end(s.pos, Icons.hotel, kAccent),
              ],
            ),
            osmAttribution(),
          ],
        ),
      ),
    );
  }

  Marker _end(LatLng p, IconData i, Color c) => Marker(
    point: p,
    width: 34,
    height: 34,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: c,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.black, width: 2),
      ),
      child: Icon(i, size: 20, color: Colors.black),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final pois = _pois;
    final on = t.isSaved(s);
    return Scaffold(
      appBar: AppBar(
        actions: [
          TextButton.icon(
            onPressed: () {
              setState(() => t.toggle(s));
              t.save();
            },
            icon: Icon(on ? Icons.star : Icons.star_border),
            label: Text(
              on ? 'Đã lưu' : 'Lưu',
              style: const TextStyle(fontSize: 15),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
        children: [
          Text(
            s.name,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
          ),
          Text('${s.typeText} · từ ${t.place!.short} về', style: _dim),
          const SizedBox(height: 8),
          _map(),
          const SizedBox(height: 8),
          NavButton(s, big: true, onClosed: _loadVehicle),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
            ),
            onPressed: () async {
              if (!await openGoogle(_v, s.pos) && mounted) {
                _snack('Không mở được Google Maps trên máy này.');
              }
            },
            icon: Icon(vehicleIcon(_v)),
            label: FittedBox(
              child: Text(
                'Google Maps (${_v.label.toLowerCase()})',
                style: _big,
              ),
            ),
          ),
          const SizedBox(height: 8),
          _panel(
            _routing
                ? const Text('Đang tính đường đạp xe…', style: _big)
                : r != null
                ? Row(
                    children: [
                      _num(kmText(r.meters), 'đường đi'),
                      _num('~${r.minutes} phút', 'đạp xe'),
                      _num('${r.climb.round()} m', 'leo dốc'),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Chưa tính được đường đi. Đường chim bay: '
                        '${kmText(straight(_from, s.pos))}.',
                        style: _big,
                      ),
                      TextButton(
                        onPressed: _loadRoute,
                        child: const Text('Thử lại', style: _big),
                      ),
                    ],
                  ),
          ),
          _head('Xem giá và đặt phòng'),
          Text(
            '${dayShort(t.from)} – ${dayShort(t.to)}, ${t.guests} người',
            style: _big,
          ),
          const SizedBox(height: 8),
          _site(BookSite.booking, 'Booking.com', 'Có sẵn tên, ngày, số người'),
          _site(BookSite.google, 'Google', 'So giá, chọn lại ngày'),
          _site(BookSite.agoda, 'Agoda', 'Tìm qua Google, chọn lại ngày'),
          if (s.phone != null)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(54),
              ),
              onPressed: () => _go(Uri(scheme: 'tel', path: s.phone)),
              icon: const Icon(Icons.call),
              label: FittedBox(child: Text('Gọi ${s.phone}', style: _big)),
            ),
          if (r != null) ...[
            _head('Địa điểm dọc đường'),
            _panel(
              _finding
                  ? const Text('Đang tìm địa điểm…', style: _big)
                  : pois == null
                  ? Row(
                      children: [
                        const Expanded(
                          child: Text('Chưa tải được.', style: _big),
                        ),
                        TextButton(
                          onPressed: () => _loadPois(r),
                          child: const Text('Thử lại', style: _big),
                        ),
                      ],
                    )
                  : pois.isEmpty
                  ? const Text('Không có địa điểm nổi bật.', style: _big)
                  : Column(
                      children: [
                        for (final (p, d) in pois)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${p.icon} ${p.name}',
                                    style: const TextStyle(fontSize: 16),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  kmText(d),
                                  style: const TextStyle(
                                    fontSize: 16,
                                    color: kAccent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
          ],
          const SizedBox(height: 14),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
            ),
            onPressed: _forecast,
            icon: const Icon(Icons.wb_sunny_outlined),
            label: const FittedBox(
              child: Text('Xem dự báo ở đây', style: _big),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Vị trí, tên lấy từ bản đồ OpenStreetMap, có thể cũ. Hãy xem kỹ tên và địa chỉ '
            'trên trang đặt phòng trước khi trả tiền.',
            style: _dim,
          ),
        ],
      ),
    );
  }
}

/// Nút "Chỉ đường" đến chỗ ở, mở bảng chọn ô tô / xe máy / xe đạp / đi bộ
class NavButton extends StatelessWidget {
  final Stay s;
  final bool big;
  final VoidCallback? onClosed;
  const NavButton(this.s, {this.big = false, this.onClosed, super.key});
  @override
  Widget build(BuildContext context) => FilledButton.icon(
    style: FilledButton.styleFrom(
      minimumSize: Size.fromHeight(big ? 56 : 46),
      backgroundColor: kStart,
      foregroundColor: Colors.black,
    ),
    onPressed: () async {
      await showNavSheet(context, s.name, s.pos);
      onClosed?.call();
    },
    icon: const Icon(Icons.navigation),
    label: Text(big ? 'Chỉ đường đến đây' : 'Chỉ đường', style: _big),
  );
}

/// Số km đường đi thật từ nơi đạp xe đến chỗ ở. Chưa có thì ghi rõ "chim bay".
/// Chỉ hỏi cho dòng đang hiện, mỗi lúc một dòng, để không làm phiền máy chủ miễn phí.
class RoadKm extends StatefulWidget {
  final LatLng from, to;
  final double air;
  const RoadKm(this.from, this.to, this.air, {super.key});
  @override
  State<RoadKm> createState() => _RoadKmState();
}

class _RoadKmState extends State<RoadKm> {
  static final _cache = <String, double>{};
  static Future<void> _queue = Future.value();
  static int _fails = 0;

  String get _key => '${widget.from}|${widget.to}';

  @override
  void initState() {
    super.initState();
    if (_cache.containsKey(_key)) return;
    _queue = _queue.then((_) => _ask()).catchError((_) {});
  }

  Future<void> _ask() async {
    // cuộn qua rồi, hoặc máy chủ hỏng 3 lần liền: thôi
    if (!mounted || _cache.containsKey(_key)) return;
    if (_fails >= 3) return;
    while (navBusy) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;
    }
    final key = _key;
    final r = await fetchRoute(widget.from, widget.to);
    if (r == null) {
      _fails++;
      return;
    }
    _fails = 0;
    _cache[key] = r.meters;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final road = _cache[_key];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(kmText(road ?? widget.air), style: _big.copyWith(color: kAccent)),
        Text(
          road == null ? 'chim bay' : 'đường đi',
          style: const TextStyle(fontSize: 12, color: Colors.white60),
        ),
      ],
    );
  }
}
