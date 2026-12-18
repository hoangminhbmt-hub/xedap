import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'format.dart';
import 'models.dart';

/// Một hạng mục bảo dưỡng: đếm số km đã đi kể từ lần reset (vừa thay / vừa làm xong).
class MaintItem {
  VehicleMode mode;
  String name;
  int everyKm; // đến hạn sau mỗi chừng này km
  double km; // đã đi kể từ lần reset
  DateTime? resetAt;
  double? lastRunKm; // lần trước reset lúc đã đi bao nhiêu km
  MaintItem(this.mode, this.name, this.everyKm, {this.km = 0, this.resetAt, this.lastRunKm});

  Map<String, dynamic> toJson() => {
        'm': mode.index,
        'n': name,
        'e': everyKm,
        'k': km,
        if (resetAt != null) 't': resetAt!.millisecondsSinceEpoch,
        if (lastRunKm != null) 'p': lastRunKm,
      };

  factory MaintItem.fromJson(Map<String, dynamic> j) => MaintItem(
        VehicleMode.values[j['m'] as int],
        j['n'] as String,
        j['e'] as int,
        km: (j['k'] as num).toDouble(),
        resetAt: j['t'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['t'] as int),
        lastRunKm: (j['p'] as num?)?.toDouble(),
      );
}

/// Nhắc bảo dưỡng: mỗi chuyến ghi bằng app cộng km vào các hạng mục của đúng loại xe.
class Maintenance extends ChangeNotifier {
  Maintenance._();
  static final i = Maintenance._();

  List<MaintItem> items = defaults();

  static List<MaintItem> defaults() => [
        MaintItem(VehicleMode.moto, 'Thay nhớt máy', 1500),
        MaintItem(VehicleMode.moto, 'Tra dầu sên (xích)', 500),
        MaintItem(VehicleMode.moto, 'Thay nhớt láp / hộp số', 5000),
        MaintItem(VehicleMode.moto, 'Kiểm tra má phanh', 5000),
        MaintItem(VehicleMode.moto, 'Vệ sinh / thay lọc gió', 8000),
        MaintItem(VehicleMode.moto, 'Thay bugi', 8000),
        MaintItem(VehicleMode.bike, 'Tra dầu sên (xích)', 200),
        MaintItem(VehicleMode.bike, 'Kiểm tra phanh', 500),
        MaintItem(VehicleMode.bike, 'Kiểm tra lốp', 1000),
        MaintItem(VehicleMode.bike, 'Thay xích', 3000),
      ];

  List<MaintItem> of(VehicleMode m) => items.where((x) => x.mode == m).toList();
  double left(MaintItem m) => m.everyKm - m.km;
  bool due(MaintItem m) => left(m) <= 0;
  bool soon(MaintItem m) => !due(m) && left(m) <= m.everyKm * 0.1;
  List<MaintItem> dueItems(VehicleMode mode) => of(mode).where(due).toList();

  static const _key = 'maint.v2';

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      if (raw != null) {
        items = [
          for (final e in jsonDecode(raw) as List) MaintItem.fromJson(e as Map<String, dynamic>),
        ];
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _save() async {
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, jsonEncode([for (final m in items) m.toJson()]));
    } catch (_) {}
  }

  /// Sau mỗi chuyến: cộng km vào mọi hạng mục của loại xe đó
  Future<void> addKm(VehicleMode mode, double km) {
    for (final m in of(mode)) {
      m.km += km;
    }
    return _save();
  }

  /// Vừa thay / vừa làm xong: tính lại từ 0
  Future<void> reset(MaintItem m) {
    m.lastRunKm = m.km;
    m.km = 0;
    m.resetAt = DateTime.now();
    return _save();
  }

  Future<void> add(MaintItem m) {
    items.add(m);
    return _save();
  }

  Future<void> changed() => _save();

  Future<void> remove(MaintItem m) {
    items.remove(m);
    return _save();
  }

  /// Câu nhắc khi bắt đầu chuyến (rỗng nếu không có gì đến hạn)
  String reminder(VehicleMode mode) {
    final d = dueItems(mode);
    if (d.isEmpty) return '';
    return 'Nhắc bảo dưỡng: đã đến hạn ${d.map((m) => m.name.toLowerCase()).join(', ')}. ';
  }

  /// "còn 320 km" / "quá 120 km"
  String leftText(MaintItem m) {
    final l = left(m);
    return l >= 0 ? 'còn ${fmtThousands(l)} km' : 'quá ${fmtThousands(-l)} km';
  }
}
