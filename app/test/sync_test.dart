import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/cloud.dart';
import 'package:hanh_trinh/fc_place.dart';
import 'package:hanh_trinh/maintenance.dart';
import 'package:hanh_trinh/models.dart';
import 'package:hanh_trinh/settings.dart';
import 'package:hanh_trinh/sharing.dart';
import 'package:hanh_trinh/stay.dart';
import 'package:hanh_trinh/storage.dart';
import 'package:hanh_trinh/sync.dart';
import 'package:hanh_trinh/sync_parts.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Máy chủ giả, cùng luật với app_sync_push trong file SQL
class Server implements Remote {
  final rows = <String, NetRow>{};
  int rev = 0, pushed = 0;
  bool down = false, loseReply = false;

  @override
  Future<List<NetRow>> pull(int after, int limit) async {
    if (down) throw const CloudError(CloudFail.net);
    final l = rows.values.where((r) => r.rev > after).toList()
      ..sort((a, b) => a.rev.compareTo(b.rev));
    return l.take(limit).toList();
  }

  @override
  Future<void> push(List<NetRow> list) async {
    if (down) throw const CloudError(CloudFail.net);
    for (final r in list) {
      pushed++;
      rev++;
      if (rows[r.id] != null && r.mtime <= rows[r.id]!.mtime) continue;
      rows[r.id] = NetRow(
        r.id,
        r.data == null ? null : jsonDecode(jsonEncode(r.data)),
        r.mtime,
        rev,
      );
    }
    if (loseReply) {
      loseReply = false;
      throw const CloudError(CloudFail.net);
    }
  }
}

class _Paths extends PathProviderPlatform {
  final String dir;
  _Paths(this.dir);
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
}

int clock = DateTime(2026, 12, 23).millisecondsSinceEpoch;
late Directory root;

/// Một điện thoại: bộ nhớ và thư mục riêng, mỗi lần dùng là một lần mở app
class Phone {
  final String dir;
  Map<String, Object> disk = {};
  Phone(String n) : dir = '${root.path}/$n' {
    Directory(dir).createSync(recursive: true);
  }

  Future<T> open<T>(Future<T> Function(Sync s) f, {bool broken = false}) async {
    SharedPreferences.setMockInitialValues(disk);
    PathProviderPlatform.instance = _Paths(dir);
    Maintenance.i.items = Maintenance.defaults();
    await Maintenance.i.load();
    await AppSettings.i.load();
    await Trip.load();
    final s = Sync([
      RidePart(),
      PlacePart(),
      StayPart(),
      await MaintPart.open(),
    ], now: () => ++clock);
    await s.load(broken: broken);
    final r = await f(s);
    await Future<void>.delayed(Duration.zero);
    final p = await SharedPreferences.getInstance();
    disk = {for (final k in p.getKeys()) k: p.get(k)!};
    return r;
  }

  Future<void> edit(Future<void> Function() f) => open((s) async {
    await f();
    await s.track();
  });
  Future<void> join(Server v) => open((s) async {
    await s.join('toi');
    await s.run(v);
  });
  Future<void> sync(Server v) => open((s) => s.run(v));

  Future<Set<String>> get rides =>
      open((_) async => (await RideStore.all()).map((r) => r.id).toSet());
  Future<double> km(String name) => open(
    (_) async => Maintenance.i.items.firstWhere((i) => i.name == name).km,
  );

  /// Mọi thứ người dùng thấy, để so hai máy
  Future<String> get view => open((_) async {
    final m = [
      for (final i in Maintenance.i.items)
        '${i.uid} ${i.name} ${i.everyKm} ${i.enabled} ${i.resetAt} ${i.km.toStringAsFixed(2)}',
    ]..sort();
    final p = [for (final x in AppSettings.i.savedPlaces) x.name]..sort();
    final t = Trip.live!;
    final s = [for (final x in t.saved) x.name]..sort();
    final b = [for (final x in t.booked) '${x.stay.name} ${x.from}']..sort();
    final r = (await RideStore.all()).map((x) => '${x.id} ${x.places.length}');
    return jsonEncode([m, p, s, b, r.toList()]);
  });
}

Ride ride(String id) {
  final j = Sharing.demoRide(weight: 60).toJson()..['id'] = id;
  return Ride.fromJson(jsonDecode(jsonEncode(j)) as Map<String, dynamic>);
}

const nhot = 'Thay nhớt máy';
MaintItem item(String n) => Maintenance.i.items.firstWhere((i) => i.name == n);
Future<void> go(double km) => Maintenance.i.addKm(VehicleMode.moto, km);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Server v;
  late Phone a, b;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    root = Directory.systemTemp.createTempSync('ht_sync');
    v = Server();
    a = Phone('a');
    b = Phone('b');
  });
  tearDown(() => root.deleteSync(recursive: true));
  Future<void> both() async {
    await a.join(v);
    await b.join(v);
    await a.sync(v);
  }

  Future<void> swap() async {
    await a.sync(v);
    await b.sync(v);
    await a.sync(v);
  }

  test('chuyến đi: gộp, nhiều trang, nguyên vẹn, xóa lan sang', () async {
    await a.edit(() async {
      for (var i = 0; i < 23; i++) {
        await RideStore.save(ride('a$i'));
      }
    });
    await b.edit(() => RideStore.save(ride('b')));
    await both();
    expect((await a.rides).length, 24);
    expect(await b.rides, await a.rides);
    final x = File('${a.dir}/rides/a5.json').readAsStringSync();
    expect(File('${b.dir}/rides/a5.json').readAsStringSync(), x);
    final z = jsonEncode(v.rows['r:a5']!.data).length;
    expect(z, lessThan(x.length ~/ 2)); // có nén
    await b.edit(() => RideStore.delete('a5'));
    await swap();
    await swap();
    expect((await a.rides).contains('a5'), false);
    expect((await a.rides).length, 23);
  });

  test('không đổi gì thì không gửi lại', () async {
    await a.edit(() async {
      await RideStore.save(ride('a'));
      await go(12.3456789);
    });
    await b.edit(() => go(7.7777777));
    await both();
    await swap();
    final n = v.pushed;
    for (var i = 0; i < 3; i++) {
      await swap();
    }
    expect(v.pushed, n);
  });

  test('mất mạng, mất hồi âm: không rơi chuyến', () async {
    await both();
    await a.edit(() => RideStore.save(ride('x')));
    v.down = true;
    await expectLater(a.sync(v), throwsA(isA<CloudError>()));
    v.down = false;
    v.loseReply = true;
    await expectLater(a.sync(v), throwsA(isA<CloudError>()));
    await swap();
    expect(await b.rides, {'x'});
  });

  test('bảo dưỡng: km hai máy cộng lại, đi cùng lúc không mất', () async {
    await a.edit(() => go(100));
    await b.edit(() => go(50));
    await both();
    expect(await a.km(nhot), 150);
    expect(await b.km(nhot), 150);
    await a.edit(() => go(10));
    await b.edit(() => go(5));
    await swap();
    expect(await a.km(nhot), closeTo(165, .01));
    expect(await b.km(nhot), closeTo(165, .01));
  });

  test('bảo dưỡng: RESET lan sang, km sau đó đếm lại từ 0', () async {
    await a.edit(() => go(100));
    await both();
    await b.edit(() => go(20));
    await a.edit(() => Maintenance.i.reset(item(nhot)));
    await swap();
    expect(await a.km(nhot), 0);
    expect(await b.km(nhot), 0);
    expect(await b.km('Thay bugi'), 120);
    await b.edit(() => go(7));
    await swap();
    expect(await a.km(nhot), 7);
    // máy kia sửa mốc sau khi chưa biết đã reset: vẫn giữ lần reset
    await a.edit(() => Maintenance.i.reset(item(nhot)));
    await b.edit(() async {
      item(nhot).everyKm = 2000;
      await Maintenance.i.changed();
    });
    await swap();
    await swap();
    expect(await b.km(nhot), 0);
    expect(await a.view, await b.view);
    await a.open((_) async => expect(item(nhot).everyKm, 2000));
  });

  test('bảo dưỡng: đổi tên, thêm, xóa mục', () async {
    await a.edit(() => go(30));
    await both();
    await b.edit(() => go(3));
    await a.edit(() async {
      item(nhot).name = 'Nhớt';
      await Maintenance.i.changed();
      await Maintenance.i.add(MaintItem(VehicleMode.bike, 'Căng nan', 300));
      await Maintenance.i.remove(item('Thay bugi'));
    });
    await swap();
    expect(await b.km('Nhớt'), 33);
    expect(await a.km('Nhớt'), 33);
    await b.open((_) async {
      final n = Maintenance.i.items.map((i) => i.name);
      expect(n, contains('Căng nan'));
      expect(n, isNot(contains('Thay bugi')));
    });
    // xóa rồi thêm lại cùng tên thì đếm từ 0
    await b.edit(
      () => Maintenance.i.add(MaintItem(VehicleMode.moto, 'Thay bugi', 9000)),
    );
    await swap();
    expect(await a.km('Thay bugi'), 0);
    expect(await a.view, await b.view);
  });

  test('máy mới vào sau: theo mục đã chỉnh, đã bỏ của máy cũ', () async {
    await a.edit(() async {
      await Maintenance.i.remove(item('Thay bugi'));
      item(nhot).everyKm = 1000;
      await Maintenance.i.changed();
    });
    await both();
    await b.open((_) async {
      expect(Maintenance.i.items.any((i) => i.name == 'Thay bugi'), false);
      expect(item(nhot).everyKm, 1000);
    });
    expect(await a.view, await b.view);
  });

  test('máy vào sau đã chỉnh thì không bị bản mặc định đè', () async {
    await b.edit(() async {
      item(nhot).everyKm = 1000;
      await Maintenance.i.changed();
    });
    await both();
    await a.open((_) async => expect(item(nhot).everyKm, 1000));
    expect(await a.view, await b.view);
  });

  test('địa điểm, chỗ ở đã lưu và đã đặt', () async {
    const s1 = Stay('Nhà A', 'hotel', 11.94, 108.44, phone: '1');
    const s2 = Stay('Nhà B', 'hotel', 11.95, 108.45);
    await a.edit(() async {
      AppSettings.i.choosePlace(const FcPlace('Đà Lạt', 11.94, 108.44));
      Trip.live!
        ..toggle(s1)
        ..book(s1);
      await Trip.live!.save();
    });
    await b.edit(() async {
      AppSettings.i.choosePlace(const FcPlace('Nha Trang', 12.24, 109.19));
      Trip.live!.toggle(s2);
      await Trip.live!.save();
    });
    await both();
    expect(await a.view, await b.view);
    await b.open((_) async {
      expect(AppSettings.i.savedPlaces.length, 2);
      expect(AppSettings.i.fcPlace!.name, 'Nha Trang'); // nơi đang xem: riêng
      expect(Trip.live!.saved.length, 2);
      expect(Trip.live!.booked.single.stay.phone, '1');
    });
    await b.edit(() async {
      Trip.live!
        ..toggle(s1)
        ..unbook(s1);
      await Trip.live!.save();
      AppSettings.i.update((x) => x.savedPlaces = []);
    });
    await swap();
    expect(await a.view, await b.view);
    await a.open((_) async {
      expect(Trip.live!.booked, isEmpty);
      expect(AppSettings.i.savedPlaces, isEmpty);
    });
  });

  test('dữ liệu trên máy bị mất: tải lại, không xóa trên mạng', () async {
    await a.edit(() async {
      for (var i = 0; i < 4; i++) {
        await RideStore.save(ride('$i'));
      }
      await go(40);
    });
    await both();
    Directory('${a.dir}/rides').deleteSync(recursive: true);
    await a.sync(v);
    await a.sync(v);
    await b.sync(v);
    expect((await a.rides).length, 4);
    expect((await b.rides).length, 4);
    a.disk['maint.v2'] = '[hỏng';
    await a.open((s) => s.run(v), broken: true);
    await swap();
    expect(await a.km(nhot), 40);
    expect(await b.km(nhot), 40);
  });

  test('mã lạ, dòng hỏng từ mạng không ghi bậy', () async {
    await both();
    final z = {'z': base64Encode(gzip.encode(utf8.encode('{}')))};
    v.rows['r:../../x'] = NetRow('r:../../x', z, 9, ++v.rev);
    v.rows['r:y'] = NetRow('r:y', z, 9, ++v.rev);
    v.rows['zz:1'] = NetRow('zz:1', z, 9, ++v.rev);
    await a.edit(() => RideStore.save(ride('ok')));
    await swap();
    expect(await b.rides, {'ok'});
  });

  test('ngẫu nhiên: ba máy luôn giống nhau, tổng km đúng', () async {
    for (var seed = 0; seed < 12; seed++) {
      final r = Random(seed), s = Server();
      final ps = [for (var i = 0; i < 3; i++) Phone('$seed-$i')];
      var total = 0.0;
      for (final p in ps) {
        await p.join(s);
      }
      for (var n = 0; n < 30; n++) {
        final p = ps[r.nextInt(3)];
        switch (r.nextInt(6)) {
          case 0:
            final k = 1.0 + r.nextInt(50);
            total += k;
            await p.edit(() => go(k));
          case 1:
            await p.edit(() async {
              final i = item('Tra dầu sên (xích)');
              r.nextBool() ? await Maintenance.i.reset(i) : i.everyKm = 400 + n;
              await Maintenance.i.changed();
            });
          case 2:
            await p.edit(() => RideStore.save(ride('n$n')));
          case 3:
            final l = (await p.rides).toList();
            if (l.isNotEmpty) await p.edit(() => RideStore.delete(l.first));
          case 4:
            s.loseReply = r.nextBool();
            try {
              await p.sync(s);
            } on CloudError catch (_) {}
            s.loseReply = false;
          default:
            await p.sync(s);
        }
      }
      for (var k = 0; k < 3; k++) {
        for (final p in ps) {
          await p.sync(s);
        }
      }
      final want = await ps[0].view;
      expect(await ps[1].view, want, reason: 'seed $seed');
      expect(await ps[2].view, want, reason: 'seed $seed');
      expect(await ps[0].km(nhot), closeTo(total, .05), reason: 'seed $seed');
    }
  });
}
