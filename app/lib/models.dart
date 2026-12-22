import 'package:latlong2/latlong.dart';

import 'elevation.dart';
import 'heart.dart' show HrLog;
import 'places.dart';
import 'poi.dart';
import 'weather.dart';

export 'places.dart' show PlaceMark;
export 'poi.dart' show Poi;
export 'weather.dart' show Weather;

/// Thứ tự lưu theo số (0, 1, 2) – chỉ thêm vào cuối
enum VehicleMode { bike, moto, walk }

/// Thứ tự hiện trên nút chọn: Đi bộ · Xe đạp · Xe máy
const modesShown = [VehicleMode.walk, VehicleMode.bike, VehicleMode.moto];

extension VehicleModeX on VehicleMode {
  String get label => switch (this) {
    VehicleMode.bike => 'Xe đạp',
    VehicleMode.moto => 'Xe máy',
    VehicleMode.walk => 'Đi bộ',
  };
  String get emoji => switch (this) {
    VehicleMode.bike => '🚴',
    VehicleMode.moto => '🏍️',
    VehicleMode.walk => '🚶',
  };
  bool get isWalk => this == VehicleMode.walk;
}

class TrackPoint {
  final double lat, lng, alt, speed; // speed: m/s
  final DateTime time;
  TrackPoint(this.lat, this.lng, this.alt, this.speed, this.time);

  LatLng get latLng => LatLng(lat, lng);

  Map<String, dynamic> toJson() => {
    'a': lat,
    'o': lng,
    'e': alt,
    's': speed,
    't': time.millisecondsSinceEpoch,
  };

  factory TrackPoint.fromJson(Map<String, dynamic> j) => TrackPoint(
    (j['a'] as num).toDouble(),
    (j['o'] as num).toDouble(),
    (j['e'] as num).toDouble(),
    (j['s'] as num).toDouble(),
    DateTime.fromMillisecondsSinceEpoch(j['t'] as int),
  );
}

class Ride {
  final String id;
  final VehicleMode mode;
  final DateTime start;
  final double distanceM, maxKmh, elevGain, kcal;
  final int movingSec, elapsedSec;
  final List<TrackPoint> points;
  final List<PlaceMark> places;
  final List<Poi>? pois; // null = chưa tìm địa điểm
  final bool streetsTried; // đã tự tra bù tên đường
  final Weather? weather; // null = chưa lấy được thời tiết
  final HrLog? heart; // null = chuyến không đeo dây đo tim

  Ride({
    this.weather,
    this.heart,
    this.places = const [],
    this.pois,
    this.streetsTried = false,
    required this.id,
    required this.mode,
    required this.start,
    required this.distanceM,
    required this.maxKmh,
    required this.elevGain,
    required this.kcal,
    required this.movingSec,
    required this.elapsedSec,
    required this.points,
  });

  double get avgKmh => movingSec > 0 ? distanceM / movingSec * 3.6 : 0;
  List<LatLng> get latLngs => points.map((p) => p.latLng).toList();

  Map<String, dynamic> toJson() => {
    'id': id,
    'mode': mode.index,
    'start': start.millisecondsSinceEpoch,
    'dist': distanceM,
    'max': maxKmh,
    'elev': elevGain,
    'kcal': kcal,
    'moving': movingSec,
    'elapsed': elapsedSec,
    'pts': points.map((p) => p.toJson()).toList(),
    if (places.isNotEmpty) 'pl': places.map((p) => p.toJson()).toList(),
    if (pois != null) 'poi': pois!.map((p) => p.toJson()).toList(),
    if (streetsTried) 'st': true,
    if (weather != null) 'wx': weather!.toJson(),
    if (heart != null) 'hr': heart!.toJson(),
  };

  Ride withPlaces(List<PlaceMark> pl) => copyWith(places: pl);

  Ride copyWith({
    List<PlaceMark>? places,
    List<Poi>? pois,
    bool? streetsTried,
    Weather? weather,
  }) => Ride(
    weather: weather ?? this.weather,
    heart: heart,
    id: id,
    mode: mode,
    start: start,
    distanceM: distanceM,
    maxKmh: maxKmh,
    elevGain: elevGain,
    kcal: kcal,
    movingSec: movingSec,
    elapsedSec: elapsedSec,
    points: points,
    places: places ?? this.places,
    pois: pois ?? this.pois,
    streetsTried: streetsTried ?? this.streetsTried,
  );

  factory Ride.fromJson(Map<String, dynamic> j) {
    final pts = (j['pts'] as List)
        .map((e) => TrackPoint.fromJson(e as Map<String, dynamic>))
        .toList();
    return Ride(
      id: j['id'] as String,
      mode: VehicleMode.values[j['mode'] as int],
      start: DateTime.fromMillisecondsSinceEpoch(j['start'] as int),
      distanceM: (j['dist'] as num).toDouble(),
      maxKmh: (j['max'] as num).toDouble(),
      // Tính lại leo dốc từ đường đi (cách lọc nhiễu mới), kể cả chuyến cũ
      elevGain: pts.length > 10
          ? elevationGain(pts.map((p) => p.alt))
          : (j['elev'] as num).toDouble(),
      kcal: (j['kcal'] as num).toDouble(),
      movingSec: j['moving'] as int,
      elapsedSec: j['elapsed'] as int,
      points: pts,
      places: ((j['pl'] as List?) ?? [])
          .map((e) => PlaceMark.fromJson(e as Map<String, dynamic>))
          .toList(),
      pois: (j['poi'] as List?)
          ?.map((e) => Poi.fromJson(e as Map<String, dynamic>))
          .toList(),
      streetsTried: j['st'] == true,
      weather: j['wx'] == null
          ? null
          : Weather.fromJson(j['wx'] as Map<String, dynamic>),
      heart: j['hr'] == null
          ? null
          : HrLog.fromJson(j['hr'] as Map<String, dynamic>),
    );
  }
}
