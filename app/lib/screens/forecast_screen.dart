import 'dart:math';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../fc_place.dart';
import '../forecast.dart';
import '../places.dart';
import 'place_picker.dart';
import '../settings.dart';
import '../weather.dart';
import '../widgets.dart';
import 'radar_screen.dart';
import 'trip_screen.dart';
import 'plan_box.dart';

/// Màu theo mức: xanh tốt, vàng được, đỏ nên tránh
Color levelColor(Level l) => switch (l) {
  Level.great || Level.good => kStart,
  Level.ok => kAccent,
  Level.bad => kDanger,
};

String levelDots(Level l) => switch (l) {
  Level.great => '●●●●',
  Level.good => '●●●○',
  Level.ok => '●●○○',
  Level.bad => '●○○○',
};

/// Biểu tượng trời theo mã WMO
String skyIcon(int c) => switch (c) {
  0 || 1 => '☀️',
  2 => '⛅',
  3 => '☁️',
  45 || 48 => '🌫️',
  >= 95 => '⛈️',
  >= 51 => '🌧️',
  _ => '☁️',
};

class ForecastScreen extends StatefulWidget {
  const ForecastScreen({super.key});
  @override
  State<ForecastScreen> createState() => _ForecastScreenState();
}

class _ForecastScreenState extends State<ForecastScreen> {
  Forecast? _fc;
  bool _loading = false, _offline = false;
  String? _place, _msg;

  @override
  void initState() {
    super.initState();
    AppSettings.i.refreshPlan(); // buổi hẹn đã qua -> về hằng ngày
    _load(ask: false);
  }

  RidePref get _pref => RidePref(AppSettings.i.rideFrom, AppSettings.i.rideTo);

  /// Vị trí: nơi đã chọn (đi xa); không thì GPS (nếu đã có quyền / [ask] thì xin),
  /// không được thì nơi xem lần trước
  Future<(double, double)?> _where(bool ask) async {
    final chosen = AppSettings.i.fcPlace;
    if (chosen != null) return (chosen.lat, chosen.lng);
    try {
      if (await Geolocator.isLocationServiceEnabled()) {
        var p = await Geolocator.checkPermission();
        if (p == LocationPermission.denied && ask)
          p = await Geolocator.requestPermission();
        if (p == LocationPermission.always ||
            p == LocationPermission.whileInUse) {
          final last = await Geolocator.getLastKnownPosition();
          if (last != null) return (last.latitude, last.longitude);
          final cur = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.low,
            ),
          ).timeout(const Duration(seconds: 12));
          return (cur.latitude, cur.longitude);
        }
      }
    } catch (_) {}
    final old = await cachedForecast();
    return old == null ? null : (old.lat, old.lng);
  }

  Future<void> _load({bool ask = true}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _msg = null;
    });
    final cached = _fc ?? await cachedForecast();
    if (mounted && cached != null && _fc == null) setState(() => _fc = cached);
    final at = await _where(ask);
    if (at == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _msg = 'Chưa biết vị trí. Bật Vị trí (GPS) rồi bấm Tải lại.';
        });
      }
      return;
    }
    final fc = await loadForecast(at.$1, at.$2, useCache: false);
    final chosen = AppSettings.i.fcPlace;
    final place = chosen != null ? null : await Geo.lookup(at.$1, at.$2);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (fc != null) {
        _fc = fc;
        _offline = false;
      } else {
        _offline = true;
        _fc ??= cached;
        if (_fc == null)
          _msg = 'Không tải được dự báo (mất mạng?). Bấm Tải lại.';
      }
      if (chosen != null) {
        _place = chosen.name;
      } else if (place != null) {
        _place = shortPlace(
          place.ward.isNotEmpty ? place.ward : place.province,
        );
      }
    });
  }

  /// Khung giờ tốt nhất sắp tới: còn lại hôm nay (nếu tốt), không thì ngày mai, ngày kia
  (RideWindow, DayFc)? _next(Forecast fc) {
    final now = DateTime.now();
    (RideWindow, DayFc)? fallback;
    for (final d in fc.days.take(3)) {
      final isToday =
          d.date.year == now.year &&
          d.date.month == now.month &&
          d.date.day == now.day;
      if (d.date.isBefore(DateTime(now.year, now.month, now.day))) continue;
      final w = bestWindow(d, _pref, after: isToday ? now : null);
      if (w == null) continue;
      if (w.score >= 6.5) return (w, d);
      if (fallback == null || w.score > fallback.$1.score) fallback = (w, d);
    }
    return fallback;
  }

  List<DayFc> _upcoming(Forecast fc) {
    final today = DateTime.now();
    final t0 = DateTime(today.year, today.month, today.day);
    return fc.days.where((d) => !d.date.isBefore(t0)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final fc = _fc;
    return Scaffold(
      // bàn phím mở trong bảng chọn nơi: màn phía sau giữ nguyên, không bị ép tràn chữ
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: const Text('Dự báo thời tiết'),
        actions: [
          IconButton(
            tooltip: 'Tải lại',
            onPressed: _loading ? null : () => _load(),
            icon: _loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: fc == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: _loading
                      ? const CircularProgressIndicator()
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _msg ?? 'Chưa có dự báo.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 16),
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: () => _load(),
                              icon: const Icon(Icons.my_location),
                              label: const Text('Tải dự báo nơi tôi đang ở'),
                            ),
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed: _changePlace,
                              icon: const Icon(Icons.travel_explore),
                              label: const Text('Chọn nơi khác'),
                            ),
                          ],
                        ),
                ),
              )
            // đổi giờ đạp -> chấm lại ngay
            : ListenableBuilder(
                listenable: AppSettings.i,
                builder: (_, _) => _body(fc),
              ),
      ),
    );
  }

  Future<void> _changePlace() async {
    final fc = _fc;
    final changed = await showPlacePicker(
      context,
      near: fc == null ? null : LatLng(fc.lat, fc.lng),
    );
    if (changed && mounted) {
      setState(() {
        _place = AppSettings.i.fcPlace?.name;
        _fc = null; // tải lại cho nơi mới, không hiện dự báo nơi cũ
      });
      _load();
    }
  }

  /// Mục Du lịch: tìm chỗ ở quanh nơi muốn đạp xe
  Future<void> _trip() async {
    final fc = _fc;
    final here =
        AppSettings.i.fcPlace ??
        (fc == null ? null : FcPlace(_place ?? 'Tại chỗ', fc.lat, fc.lng));
    final changed = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => TripScreen(here: here)));
    if (changed == true && mounted) {
      setState(() {
        _place = AppSettings.i.fcPlace?.name;
        _fc = null;
      });
      _load();
    }
  }

  /// Nút dưới cùng: hình trên, chữ dưới
  Widget _bottomBtn(IconData icon, String text, VoidCallback tap) => Expanded(
    child: SizedBox(
      height: 58,
      child: FilledButton.tonal(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        onPressed: tap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 24),
            // cỡ chữ cố định để ba nút đều nhau
            FittedBox(
              child: Text(
                text,
                textScaler: TextScaler.noScaling,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  /// Hàng trên cùng: [📍 Đà Lạt  Đổi]  [🚴 | 🚶]
  Widget _header() {
    final s = AppSettings.i;
    final away = s.fcPlace != null;
    return Row(
      children: [
        Expanded(
          child: Material(
            color: away ? kAccent.withValues(alpha: 0.15) : kPanel,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _changePlace,
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.fromLTRB(10, 4, 8, 4),
                child: Row(
                  children: [
                    Icon(
                      away ? Icons.place : Icons.my_location,
                      size: 20,
                      color: kAccent,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        s.fcPlace?.short ?? _place ?? 'Tại chỗ',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const Text(
                      'Đổi',
                      style: TextStyle(
                        color: kAccent,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SegmentedButton<Sport>(
          showSelectedIcon: false,
          style: const ButtonStyle(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          segments: const [
            ButtonSegment(
              value: Sport.bike,
              tooltip: 'Đạp xe',
              icon: Icon(Icons.directions_bike),
            ),
            ButtonSegment(
              value: Sport.walk,
              tooltip: 'Đi bộ',
              icon: Icon(Icons.directions_walk),
            ),
          ],
          selected: {s.fcSport},
          onSelectionChanged: (v) => s.update((x) => x.fcSport = v.first),
        ),
      ],
    );
  }

  Widget _body(Forecast fc) {
    final next = _next(fc);
    final days = _upcoming(fc);
    final week = days.take(7).toList();
    final now = DateTime.now();
    final age = now.difference(fc.fetched);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(),
          const SizedBox(height: 6),
          if (next != null) _TopCard(next.$1, next.$2, now),
          const SizedBox(height: 8),
          PlanBox(fc: fc),
          const SizedBox(height: 6),
          const Text(
            '7 ngày tới (chạm để xem từng giờ)',
            style: TextStyle(fontSize: 12, color: Colors.white60),
          ),
          const SizedBox(height: 2),
          Expanded(
            child: Column(
              children: [
                for (final d in week)
                  Expanded(
                    child: _DayRow(
                      d,
                      bestWindow(
                        d,
                        _pref,
                        after: _isToday(d, now) ? now : null,
                      ),
                      onTap: () => showDayDetail(context, d, _pref),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              '${_offline ? 'Mất mạng – bản tải lúc ' : 'Cập nhật '}${hm(fc.fetched)}'
              '${age.inHours >= 1 ? ' (${age.inHours} giờ trước)' : ''} · Open-Meteo · 1–3 ngày khá chắc, '
              'xa hơn để tham khảo',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                color: _offline ? kAccent : Colors.white38,
              ),
              maxLines: 2,
            ),
          ),
          Row(
            children: [
              _bottomBtn(
                Icons.radar,
                'Ra-đa mưa',
                () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => RadarScreen(lat: fc.lat, lng: fc.lng),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _bottomBtn(Icons.hotel, 'Tìm chỗ ở', _trip),
              const SizedBox(width: 8),
              _bottomBtn(
                Icons.date_range,
                '16 ngày',
                () => showLongRange(context, days, _pref),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

bool _isToday(DayFc d, DateTime now) =>
    d.date.year == now.year &&
    d.date.month == now.month &&
    d.date.day == now.day;

class _TopCard extends StatelessWidget {
  final RideWindow w;
  final DayFc d;
  final DateTime now;
  const _TopCard(this.w, this.d, this.now);
  @override
  Widget build(BuildContext context) {
    final lv = levelOf(w.score);
    final good = lv != Level.bad;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      decoration: BoxDecoration(
        color: kPanel,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            good
                ? 'Giờ ${RidePref.sport.noun} tốt nhất sắp tới'
                : 'Mấy ngày tới thời tiết không đẹp',
            style: const TextStyle(fontSize: 13, color: Colors.white60),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '${windowTitle(w, now)} ${hm(w.from)}–${hm(w.to)}',
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w900,
                color: kAccent,
              ),
            ),
          ),
          Text(
            '${levelText(lv)}${good ? '' : ' – ${dayProblem(d)}'}',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: levelColor(lv),
            ),
          ),
          const SizedBox(height: 2),
          Text(windowLine1(w), style: const TextStyle(fontSize: 15)),
          Text(
            '${windowLine2(w, d)} · mặt trời mọc ${hm(d.sunrise)}',
            style: const TextStyle(fontSize: 13, color: Colors.white70),
          ),
          const SizedBox(height: 8),
          SizedBox(height: 40, child: HourBars(d, window: w)),
        ],
      ),
    );
  }
}

/// Thanh điểm từng giờ 4h–21h: cao = điểm, màu = mức, mờ = trời tối, viền = khung đề xuất
class HourBars extends StatelessWidget {
  final DayFc d;
  final RideWindow? window;
  const HourBars(this.d, {this.window, super.key});
  @override
  Widget build(BuildContext context) {
    final byHour = {for (final h in d.hours) h.t.hour: h};
    return Column(
      children: [
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var hr = 4; hr <= 21; hr++)
                Expanded(
                  child: Builder(
                    builder: (_) {
                      final h = byHour[hr];
                      final inW =
                          window != null &&
                          hr >= window!.from.hour &&
                          hr < window!.to.hour &&
                          window!.from.day == d.date.day;
                      if (h == null) return const SizedBox();
                      final s = h.score;
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1),
                        child: FractionallySizedBox(
                          heightFactor: max(0.12, s / 10),
                          child: Container(
                            decoration: BoxDecoration(
                              // trời tối: xám
                              color: h.light
                                  ? levelColor(levelOf(s))
                                  : Colors.white24,
                              border: inW
                                  ? Border.all(color: Colors.white, width: 1.5)
                                  : null,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
        const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('4h', style: TextStyle(fontSize: 10, color: Colors.white54)),
            Text('8h', style: TextStyle(fontSize: 10, color: Colors.white54)),
            Text('12h', style: TextStyle(fontSize: 10, color: Colors.white54)),
            Text('16h', style: TextStyle(fontSize: 10, color: Colors.white54)),
            Text('21h', style: TextStyle(fontSize: 10, color: Colors.white54)),
          ],
        ),
      ],
    );
  }
}

class _DayRow extends StatelessWidget {
  final DayFc d;
  final RideWindow? w;
  final VoidCallback onTap;
  const _DayRow(this.d, this.w, {required this.onTap});
  @override
  Widget build(BuildContext context) {
    final w = this.w;
    final bad = w == null || w.score < 5;
    final lv = w == null ? Level.bad : levelOf(w.score);
    // chữ to (130%) thì nới các cột theo, rồi FittedBox thu cả dòng lại cho vừa – không xuống dòng
    final k = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return InkWell(
      onTap: onTap,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Colors.white12)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: 340 * k,
            child: Row(
              children: [
                SizedBox(
                  width: 74 * k,
                  child: Text(
                    dayShort(d.date),
                    style: const TextStyle(fontSize: 15),
                  ),
                ),
                SizedBox(
                  width: 28 * k,
                  child: Text(
                    skyIcon(d.code),
                    style: const TextStyle(fontSize: 15),
                  ),
                ),
                SizedBox(
                  width: 96 * k,
                  child: Text(
                    bad ? '—' : '${hm(w.from)}–${hm(w.to)}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    bad
                        ? '${dayProblem(d)[0].toUpperCase()}${dayProblem(d).substring(1)}'
                        : '${levelDots(lv)} ${levelText(lv)}',
                    style: TextStyle(
                      fontSize: 14,
                      color: levelColor(lv),
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Chi tiết từng giờ của một ngày
void showDayDetail(BuildContext context, DayFc d, RidePref pref) {
  final w = bestWindow(d, pref);
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: kBg,
    builder: (ctx) => SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(ctx).height * 0.85,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${dayShort(d.date)} · ${d.tMin.round()}–${d.tMax.round()}° · mưa ${d.popMax}%',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                'Mặt trời mọc ${hm(d.sunrise)}, lặn ${hm(d.sunset)}'
                '${w == null ? '' : ' · nên ${RidePref.sport == Sport.walk ? 'đi' : 'đạp'} ${hm(w.from)}–${hm(w.to)}'}',
                style: const TextStyle(fontSize: 14, color: Colors.white70),
              ),
              const SizedBox(height: 8),
              SizedBox(height: 44, child: HourBars(d, window: w)),
              const SizedBox(height: 6),
              Expanded(
                child: ListView(
                  children: [
                    for (final h in d.hours.where(
                      (h) => h.t.hour >= 4 && h.t.hour <= 21,
                    ))
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        decoration: const BoxDecoration(
                          border: Border(
                            top: BorderSide(color: Colors.white12),
                          ),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 52,
                              child: Text(
                                '${h.t.hour}:00',
                                style: TextStyle(
                                  fontSize: 15,
                                  color: h.light
                                      ? Colors.white
                                      : Colors.white54,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.circle,
                              size: 12,
                              color: h.light
                                  ? levelColor(levelOf(h.score))
                                  : Colors.white38,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${h.temp.round()}° (cảm giác ${h.feels.round()}°) · mưa ${h.pop}%'
                                '${h.rain >= 0.1 ? ' ${h.rain.toStringAsFixed(1)} mm' : ''} · '
                                'gió ${windDirText(h.windDir)} ${h.wind.round()}'
                                '${h.uv >= 3 ? ' · UV ${h.uv.round()}' : ''}'
                                '${h.aqi != null ? ' · AQI ${h.aqi}' : ''}'
                                '${h.light ? '' : ' · tối'}',
                                style: const TextStyle(fontSize: 14),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Đóng'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 16 ngày: xu hướng
void showLongRange(BuildContext context, List<DayFc> days, RidePref pref) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: kBg,
    builder: (ctx) => SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(ctx).height * 0.9,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '16 ngày tới',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const Text(
                'Ngày càng xa càng kém chắc: 1–3 ngày khá tin cậy, 4–7 ngày tham khảo, '
                'sau đó chỉ là xu hướng (chữ mờ).',
                style: TextStyle(fontSize: 13, color: Colors.white60),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: ListView(
                  children: [
                    for (var i = 0; i < days.length; i++)
                      Builder(
                        builder: (_) {
                          final d = days[i];
                          final w = bestWindow(d, pref);
                          final lv = w == null ? Level.bad : levelOf(w.score);
                          final faded = i >= 7;
                          return InkWell(
                            onTap: () => showDayDetail(context, d, pref),
                            child: Opacity(
                              opacity: faded ? 0.6 : 1,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 7,
                                ),
                                decoration: const BoxDecoration(
                                  border: Border(
                                    top: BorderSide(color: Colors.white12),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width:
                                          78 *
                                          MediaQuery.textScalerOf(context)
                                              .scale(1)
                                              .clamp(1.0, 2.0),
                                      child: Text(
                                        dayShort(d.date),
                                        softWrap: false,
                                        style: const TextStyle(fontSize: 15),
                                      ),
                                    ),
                                    Text(
                                      skyIcon(d.code),
                                      style: const TextStyle(fontSize: 15),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          '${d.tMin.round()}–${d.tMax.round()}° · mưa ${d.popMax}%',
                                          style: const TextStyle(fontSize: 15),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      levelText(lv),
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: levelColor(lv),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
              SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Đóng'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
