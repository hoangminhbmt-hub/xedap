import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dart:convert';

import 'fc_place.dart';
import 'forecast.dart' show RidePref, Sport;
import 'reminders.dart';

import 'models.dart';

class AppSettings extends ChangeNotifier {
  static final i = AppSettings._();
  AppSettings._();

  SharedPreferences? _p;

  VehicleMode mode = VehicleMode.bike;
  double weight = 65;
  bool speedAlert = true;
  double bikeLimit = 40, motoLimit = 60;
  bool announceByKm = true;
  double announceKm = 1;
  int announceMin = 10;
  bool voice = true;
  double voiceRate = 0.5;
  bool autoPause = true;
  bool hydrate = true;
  bool keepScreenOn = true;

  // Phát hiện té ngã
  bool crashOn = true;
  int crashSens = 1; // 0 thấp, 1 vừa, 2 cao
  // Đi bộ: đọc quãng đường mỗi bao nhiêu mét (0 = tắt)
  int walkAnnounceM = 200;
  List<String> contacts = [];
  bool autoCall = false;

  // Nhắc tắt app khi chạy không cần thiết: sau bao nhiêu phút (0 = tắt), có đọc to không
  int offMin = 30;
  bool offSay = true;

  // Dây đeo ngực đo nhịp tim (xem heart.dart)
  String hrAddr = '', hrName = '';
  int birthYear = 0; // 0 = chưa nhập
  int hrLimit = 0; // báo khi vượt (nhịp/phút), 0 = chưa đặt
  bool hrLimitSet = false; // người dùng tự chỉnh mức báo
  bool hrWarn = true, hrSay = true;
  bool hrByKm = false; // bảng nhịp tim chia đoạn theo quãng đường
  List<String> shareHide =
      []; // mục không hiện trên ảnh chia sẻ (share_items.dart)

  // Đọc địa danh khi sang địa bàn mới: 0 tắt, 1 chỉ tỉnh/thành, 2 cả phường/xã
  int placeVoiceBike = 2, placeVoiceMoto = 1;
  // Dự báo đạp xe: giờ đạp quen (phút trong ngày) và giờ nhắc (mặc định 20:00 hôm trước)
  int rideFrom = 270, rideTo = 420;
  bool fcNotify = true;
  int fcAt = 1200; // giờ nhắc (phút trong ngày)
  // Lịch đạp: planDate = ngày hẹn đạp ("2026-12-21"), null = hằng ngày.
  // Hằng ngày: fcPrevDay = nhắc hôm trước, giờ nào cũng được (false = cùng ngày, trước giờ đạp).
  // Có hẹn: remindDate = ngày nhắc (từ hôm nay tới ngày đạp).
  String? planDate, remindDate;
  bool fcPrevDay = true;
  // Từ 1.10.7: danh sách lời nhắc (ngày + giờ + nhắc/báo thức); các trường trên chỉ để chuyển dữ liệu cũ
  List<Reminder> reminders = const [Reminder(at: 1200)];
  bool fcVoice = true; // đọc to lời nhắc dự báo
  // Dự báo: nơi xem (null = vị trí điện thoại), các nơi đã lưu, chấm cho đạp xe hay đi bộ
  FcPlace? fcPlace;
  List<FcPlace> savedPlaces = [];
  static bool placesBroken = false; // đọc danh sách bị lỗi
  Sport fcSport = Sport.bike;
  int get placeVoice =>
      mode == VehicleMode.moto ? placeVoiceMoto : placeVoiceBike;
  set placeVoice(int v) =>
      mode == VehicleMode.moto ? placeVoiceMoto = v : placeVoiceBike = v;

  /// Ngưỡng va chạm (g) theo độ nhạy
  double get crashG => const [5.0, 4.0, 3.0][crashSens.clamp(0, 2)];

  double get limit => mode == VehicleMode.moto ? motoLimit : bikeLimit;
  set limit(double v) =>
      mode == VehicleMode.moto ? motoLimit = v : bikeLimit = v;

  /// Tốc độ (km/h) dưới mức này thì coi là đang dừng.
  double get stopKmh => switch (mode) {
    VehicleMode.bike => 3,
    VehicleMode.moto => 5,
    VehicleMode.walk => 1.2,
  };

  Future<void> load() async {
    try {
      final p = _p = await SharedPreferences.getInstance();
      mode =
          VehicleMode.values[(p.getInt('mode') ?? 0).clamp(
            0,
            VehicleMode.values.length - 1,
          )];
      walkAnnounceM = p.getInt('walkAnnounceM') ?? walkAnnounceM;
      weight = p.getDouble('weight') ?? weight;
      speedAlert = p.getBool('speedAlert') ?? speedAlert;
      bikeLimit = p.getDouble('bikeLimit') ?? bikeLimit;
      motoLimit = p.getDouble('motoLimit') ?? motoLimit;
      announceByKm = p.getBool('announceByKm') ?? announceByKm;
      announceKm = p.getDouble('announceKm') ?? announceKm;
      announceMin = p.getInt('announceMin') ?? announceMin;
      voice = p.getBool('voice') ?? voice;
      voiceRate = p.getDouble('voiceRate') ?? voiceRate;
      autoPause = p.getBool('autoPause') ?? autoPause;
      hydrate = p.getBool('hydrate') ?? hydrate;
      keepScreenOn = p.getBool('keepScreenOn') ?? keepScreenOn;
      crashOn = p.getBool('crashOn') ?? crashOn;
      crashSens = p.getInt('crashSens') ?? crashSens;
      contacts = p.getStringList('contacts') ?? contacts;
      autoCall = p.getBool('autoCall') ?? autoCall;
      offMin = p.getInt('offMin') ?? 30;
      offSay = p.getBool('offSay') ?? true;
      hrAddr = p.getString('hrAddr') ?? '';
      hrName = p.getString('hrName') ?? '';
      birthYear = p.getInt('birthYear') ?? 0;
      hrLimit = p.getInt('hrLimit') ?? 0;
      hrLimitSet = p.getBool('hrLimitSet') ?? false;
      hrWarn = p.getBool('hrWarn') ?? true;
      hrSay = p.getBool('hrSay') ?? true;
      hrByKm = p.getBool('hrByKm') ?? false;
      shareHide = p.getStringList('shareHide') ?? [];
      placeVoiceBike = p.getInt('placeVoiceBike') ?? placeVoiceBike;
      placeVoiceMoto = p.getInt('placeVoiceMoto') ?? placeVoiceMoto;
      rideFrom = p.getInt('rideFrom') ?? rideFrom;
      rideTo = p.getInt('rideTo') ?? rideTo;
      fcNotify = p.getBool('fcNotify') ?? fcNotify;
      fcAt = p.getInt('fcAt') ?? fcAt;
      // bản cũ: nhắc trước giờ đạp nghĩa là nhắc cùng ngày
      fcPrevDay = p.getBool('fcPrevDay') ?? (fcAt >= rideFrom);
      fcVoice = p.getBool('fcVoice') ?? fcVoice;
      planDate = p.getString('planDate');
      remindDate = p.getString('remindDate');
      final raw = p.getString('fcReminders');
      if (raw != null) {
        reminders = Reminder.decode(raw);
      } else {
        // chuyển từ bản cũ: một lời nhắc theo cài đặt trước đây
        reminders = !fcNotify
            ? []
            : planDate != null && remindDate != null
            ? [Reminder(date: remindDate, at: fcAt)]
            : [Reminder(at: fcAt)];
        p.setString('fcReminders', Reminder.encode(reminders));
      }
      _expirePlan();
      fcPlace = _placeOf(p.getString('fcPlace'));
      savedPlaces = _placesOf(p.getString('fcPlaces'));
      fcSport = Sport
          .values[(p.getInt('fcSport') ?? (mode.isWalk ? 1 : 0)).clamp(0, 1)];
      RidePref.current = RidePref(rideFrom, rideTo);
      RidePref.sport = fcSport;
    } catch (_) {}
  }

  /// Buổi hẹn đã qua (quá giờ đạp xong) -> về hằng ngày
  void _expirePlan() {
    final now = DateTime.now();
    final kept = [
      for (final r in reminders)
        if (!r.expired(now)) r,
    ];
    if (kept.length != reminders.length) {
      reminders = kept;
      _p?.setString('fcReminders', Reminder.encode(kept));
    }
    final d = planDate == null ? null : DateTime.tryParse(planDate!);
    if (d == null) return;
    final end = d.add(Duration(minutes: rideTo));
    if (DateTime.now().isAfter(end)) {
      planDate = null;
      remindDate = null;
      _p?.remove('planDate');
      _p?.remove('remindDate');
    }
  }

  /// Gọi khi mở màn Dự báo / Cài đặt: buổi hẹn đã qua thì về hằng ngày
  void refreshPlan() {
    final had = planDate, n = reminders.length;
    _expirePlan();
    if (had != planDate || n != reminders.length) notifyListeners();
  }

  void update(void Function(AppSettings s) f) {
    final oldMode = mode;
    f(this);
    // đổi Đi bộ / Xe đạp ở màn Chạy -> dự báo chấm theo môn đó
    if (mode != oldMode) fcSport = mode.isWalk ? Sport.walk : Sport.bike;
    RidePref.current = RidePref(rideFrom, rideTo);
    RidePref.sport = fcSport;
    final p = _p;
    if (p != null) {
      p.setInt('mode', mode.index);
      p.setInt('walkAnnounceM', walkAnnounceM);
      p.setDouble('weight', weight);
      p.setBool('speedAlert', speedAlert);
      p.setDouble('bikeLimit', bikeLimit);
      p.setDouble('motoLimit', motoLimit);
      p.setBool('announceByKm', announceByKm);
      p.setDouble('announceKm', announceKm);
      p.setInt('announceMin', announceMin);
      p.setBool('voice', voice);
      p.setDouble('voiceRate', voiceRate);
      p.setBool('autoPause', autoPause);
      p.setBool('hydrate', hydrate);
      p.setBool('keepScreenOn', keepScreenOn);
      p.setBool('crashOn', crashOn);
      p.setInt('crashSens', crashSens);
      p.setStringList('contacts', contacts);
      p.setBool('autoCall', autoCall);
      p.setInt('offMin', offMin);
      p.setBool('offSay', offSay);
      p.setString('hrAddr', hrAddr);
      p.setString('hrName', hrName);
      p.setInt('birthYear', birthYear);
      p.setInt('hrLimit', hrLimit);
      p.setBool('hrLimitSet', hrLimitSet);
      p.setBool('hrWarn', hrWarn);
      p.setBool('hrSay', hrSay);
      p.setBool('hrByKm', hrByKm);
      p.setStringList('shareHide', shareHide);
      p.setInt('placeVoiceBike', placeVoiceBike);
      p.setInt('placeVoiceMoto', placeVoiceMoto);
      p.setInt('rideFrom', rideFrom);
      p.setInt('rideTo', rideTo);
      p.setBool('fcNotify', fcNotify);
      p.setInt('fcAt', fcAt);
      p.setBool('fcPrevDay', fcPrevDay);
      p.setString('fcReminders', Reminder.encode(reminders));
      p.setBool('fcVoice', fcVoice);
      p.setInt('fcSport', fcSport.index);
      fcPlace == null
          ? p.remove('fcPlace')
          : p.setString('fcPlace', jsonEncode(fcPlace!.toJson()));
      p.setString(
        'fcPlaces',
        jsonEncode([for (final x in savedPlaces) x.toJson()]),
      );
      planDate == null
          ? p.remove('planDate')
          : p.setString('planDate', planDate!);
      remindDate == null
          ? p.remove('remindDate')
          : p.setString('remindDate', remindDate!);
    }
    notifyListeners();
  }

  static FcPlace? _placeOf(String? s) {
    if (s == null) return null;
    try {
      return FcPlace.fromJson(jsonDecode(s) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static List<FcPlace> _placesOf(String? s) {
    if (s == null) return [];
    try {
      return [
        for (final x in jsonDecode(s) as List)
          FcPlace.fromJson(x as Map<String, dynamic>),
      ];
    } catch (_) {
      placesBroken = true;
      return [];
    }
  }

  /// Chọn nơi xem dự báo (null = vị trí điện thoại); nơi mới được lưu lên đầu (tối đa 10)
  void choosePlace(FcPlace? pl) => update((x) {
    x.fcPlace = pl;
    if (pl != null) {
      x.savedPlaces = [
        pl,
        ...x.savedPlaces.where((e) => !e.same(pl)),
      ].take(10).toList();
    }
  });
}
