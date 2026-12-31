import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/chores.dart';
import 'package:hanh_trinh/cloud.dart';
import 'package:hanh_trinh/maintenance.dart';
import 'package:hanh_trinh/models.dart';
import 'package:hanh_trinh/screens/chore_ask.dart';
import 'package:hanh_trinh/sync.dart';
import 'package:hanh_trinh/sync_parts.dart';
import 'package:shared_preferences/shared_preferences.dart';

int clock = DateTime(2026, 12, 31).millisecondsSinceEpoch;

/// Máy chủ giả: hai app chung một bảng, cùng luật với app_sync_push
class Server implements Remote, ChoreRemote {
  final ride = <String, NetRow>{}, todo = <String, NetRow>{};
  int rev = 2, sent = 0; // 1 và 2: việc riêng có sẵn
  bool down = false, loseReply = false;
  List<List<NetRow>>? held; // giữ lại, để hai máy gửi mà chưa thấy nhau
  void Function()? afterPull; // chen việc khác vào ngay sau khi máy vừa hỏi
  Future<void> Function()? beforePush; // chen việc khác vào đúng lúc sắp gửi

  Future<List<NetRow>> _pull(Map<String, NetRow> m, int after, int n) async {
    if (down) throw const CloudError(CloudFail.net);
    final l = m.values.where((r) => r.rev > after).toList()
      ..sort((a, b) => a.rev.compareTo(b.rev));
    return l.take(n).toList();
  }

  void _put(Map<String, NetRow> m, List<NetRow> l) {
    for (final r in l) {
      expect(r.id.length, inInclusiveRange(1, 100));
      final t = min(r.mtime, ++clock);
      rev++;
      if (m[r.id] != null && t <= m[r.id]!.mtime) continue;
      m[r.id] = NetRow(
        r.id,
        r.data == null ? null : jsonDecode(jsonEncode(r.data)),
        t,
        rev,
      );
    }
  }

  @override
  Future<List<NetRow>> pull(int after, int limit) => _pull(ride, after, limit);
  @override
  Future<void> push(List<NetRow> rows) async {
    if (down) throw const CloudError(CloudFail.net);
    _put(ride, rows);
  }

  // cố ý trả cả việc riêng của người dùng: phần mới vẫn không được đụng tới
  @override
  Future<List<NetRow>> pullChores(int after, int limit) async {
    final l = await _pull(todo, after, limit);
    afterPull?.call();
    afterPull = null;
    return l;
  }

  @override
  Future<void> pushChores(List<NetRow> rows) async {
    final f = beforePush;
    beforePush = null;
    await f?.call();
    if (down) throw const CloudError(CloudFail.net);
    expect(rows.every((r) => r.id.startsWith('xd:bd:')), true);
    sent += rows.length;
    if (held != null) return held!.add(rows);
    _put(todo, rows);
    if (loseReply) {
      loseReply = false;
      throw const CloudError(CloudFail.net);
    }
  }

  void pushChoresNow(List<NetRow> rows) => _put(todo, rows);

  // ---- phía app Nhắc việc
  Map<String, NetRow> get shown => {
    for (final e in todo.entries)
      if (e.key.startsWith('xd:') && e.value.data != null) e.key: e.value,
  };
  NetRow get one => shown.values.single;

  /// Nút Xong
  void done(String id) =>
      _put(todo, [NetRow(id, null, max(++clock, todo[id]!.mtime + 1))]);
}

/// Một điện thoại, mỗi lần dùng là một lần mở app
class Phone {
  Map<String, Object> disk = {};

  Future<T> open<T>(Future<T> Function(Sync s, Chores c) f) async {
    SharedPreferences.setMockInitialValues(disk);
    Maintenance.i.items = Maintenance.defaults();
    await Maintenance.i.load();
    final s = Sync([await MaintPart.open()], now: () => ++clock);
    await s.load();
    final c = Chores(now: () => ++clock);
    await c.load();
    final r = await f(s, c);
    await Future<void>.delayed(Duration.zero);
    final p = await SharedPreferences.getInstance();
    disk = {for (final k in p.getKeys()) k: p.get(k)!};
    return r;
  }

  // đúng thứ tự trong Link
  static Future<void> _run(Server v, Sync s, Chores c) async {
    final got = await c.pull(v, 'toi');
    await s.run(v);
    await c.settle(v, got);
  }

  Future<void> join(Server v) => open((s, c) async {
    await s.join('toi');
    await _run(v, s, c);
  });
  Future<void> sync(Server v) => open((s, c) => _run(v, s, c));
  Future<void> edit(Future<void> Function() f) => open((s, c) async {
    await f();
    await s.track();
  });
  Future<List<String>> get asking =>
      open((s, c) async => [for (final i in c.asking) i.name]);
  Future<void> notYet() => open((s, c) => c.notYet(c.asking.single));
  Future<void> reset(String n) => edit(() => Maintenance.i.reset(item(n)));
  Future<double> km(String n) => open((s, c) async => item(n).km);
}

const sen = 'Tra dầu sên (xích)';
MaintItem item(String n, [VehicleMode m = VehicleMode.bike]) =>
    Maintenance.i.items.firstWhere((i) => i.mode == m && i.name == n);
Future<void> go(double km) => Maintenance.i.addKm(VehicleMode.bike, km);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Server v;
  late Phone a, b;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    v = Server();
    a = Phone();
    b = Phone();
    v.todo['viec-rieng'] = NetRow('viec-rieng', {'text': 'Uống thuốc'}, 7, 1);
    v.todo['xd:khac'] = const NetRow('xd:khac', {'text': 'Khác'}, 7, 2);
  });
  // việc riêng của người dùng không bao giờ bị đụng tới
  tearDown(() {
    expect(v.todo['viec-rieng']!.data, {'text': 'Uống thuốc'});
    expect(v.todo['viec-rieng']!.mtime, 7);
    expect(v.todo['xd:khac']!.mtime, 7);
  });

  Map<String, NetRow> rows() => {...v.shown}..remove('xd:khac');
  NetRow one() => rows().values.single;
  Future<void> both() async {
    await a.join(v);
    await b.join(v);
  }

  Future<void> swap() async {
    for (final p in [a, b, a, b]) {
      await p.sync(v);
    }
  }

  test('tới mốc mới gửi, đúng dạng dữ liệu, sắp tới mốc thì chưa', () async {
    await both();
    await a.edit(() => go(195));
    await swap();
    expect(rows(), isEmpty);
    await a.edit(() => go(8.2));
    await a.sync(v);
    final r = one();
    expect(r.id, matches(RegExp(r'^xd:bd:[0-9a-f]{20}:\d+-200$')));
    expect(
      {...r.data!}
        ..remove('created')
        ..remove('date'),
      {
        'kind': 'task',
        'text': sen,
        'repeat': 'none',
        'xe': 'bike',
        'km': 203,
        'kmDue': 200,
      },
    );
    expect(r.data!['date'], matches(RegExp(r'^\d{4}-\d\d-\d\d$')));
    expect(r.data!['created'], isA<int>());
  });

  test('hai máy cùng gửi lúc chưa biết nhau: vẫn một dòng', () async {
    await a.edit(() => go(150));
    await both();
    await b.edit(() => go(60));
    v.held = [];
    await b.sync(v);
    await a.sync(v);
    final two = v.held!;
    v.held = null;
    expect(two.length, 2, reason: 'cả hai máy đều gửi');
    expect(two[0].single.id, two[1].single.id);
    two.forEach(v.pushChoresNow);
    await a.sync(v);
    await swap();
    expect(one().data!['km'], 210);
    final n = v.sent;
    for (var i = 0; i < 3; i++) {
      await swap();
    }
    expect(v.sent, n, reason: 'không đổi gì thì không gửi lại');
  });

  test('đi thêm: cùng mã, cập nhật km', () async {
    await both();
    await a.edit(() => go(203));
    await swap();
    final id = one().id, day = one().data!['created'];
    await b.edit(() => go(30));
    await swap();
    expect((one().id, one().data!['km']), (id, 233));
    expect(one().data!['created'], day);
  });

  test(
    'bấm Xong: cả hai máy hỏi; "Đếm lại từ 0" về 0, lần sau mã mới',
    () async {
      await both();
      await a.edit(() => go(203));
      await swap();
      expect(await a.asking, isEmpty);
      final id = one().id;
      v.done(id);
      await swap();
      expect(await a.asking, [sen]);
      expect(await b.asking, [sen]);
      expect(rows(), isEmpty);
      // chưa trả lời mà đi thêm: không tự gửi lại
      await b.edit(() => go(5));
      await swap();
      expect(rows(), isEmpty);
      await a.reset(sen);
      expect(await a.asking, isEmpty);
      await swap();
      expect(await b.asking, isEmpty);
      expect(await b.km(sen), 0);
      expect(rows(), isEmpty);
      await a.edit(() => go(201));
      await swap();
      expect(one().id, isNot(id));
      expect(await b.asking, isEmpty);
    },
  );

  test('"Chưa làm": việc hiện lại, bấm Xong lần nữa thì hỏi lại', () async {
    await both();
    await a.edit(() => go(203));
    await swap();
    final id = one().id;
    v.done(id);
    await swap();
    v.down = true;
    await a.notYet(); // đang mất mạng: để dành
    await expectLater(a.sync(v), throwsA(isA<CloudError>()));
    expect(await a.asking, isEmpty);
    v.down = false;
    await a.sync(v);
    expect(one().id, id);
    expect(one().data!['text'], sen);
    await swap();
    expect(await b.asking, isEmpty); // máy kia thôi hỏi
    v.done(id);
    await swap();
    expect(await a.asking, [sen]);
    expect(await b.asking, [sen]);
  });

  test('tự RESET, tắt, đổi mốc, xóa: dòng mất, không máy nào hỏi', () async {
    Future<void> check(Future<void> Function(MaintItem i) f) async {
      v = Server()
        ..todo.addAll(v.todo..removeWhere((k, _) => k.contains(':bd:')));
      a = Phone();
      b = Phone();
      await both();
      await a.edit(() => go(203));
      await swap();
      expect(rows().length, 1);
      await b.edit(() => f(item(sen)));
      // máy A nhận về sau khi máy B gửi, và cả khi chen giữa
      await b.sync(v);
      expect(rows(), isEmpty);
      await a.sync(v);
      expect(await a.asking, isEmpty);
      expect(await b.asking, isEmpty);
      await swap();
      expect(rows(), isEmpty);
      expect(await a.asking, isEmpty);
    }

    await check(Maintenance.i.reset);
    await check(Maintenance.i.remove);
    await check((i) {
      i.everyKm = 300;
      return Maintenance.i.changed();
    });
    // đổi lên 300 rồi đi tới 300: việc mới, không bị hiểu là đã Xong
    await a.edit(() => go(100));
    await swap();
    expect(one().data!['kmDue'], 300);
    await check((i) {
      i.enabled = false;
      return Maintenance.i.changed();
    });
    // bật lại: vẫn quá mốc nên gửi lại, không hỏi
    for (final p in [a, b]) {
      await p.edit(() async {
        item(sen).enabled = true;
        await Maintenance.i.changed();
      });
      await p.sync(v);
      expect(await p.asking, isEmpty);
    }
    await swap();
    expect(rows().length, 1);
    expect(await a.asking, isEmpty);
  });

  test('bấm Xong đúng lúc đang gửi km mới: Xong vẫn thắng', () async {
    await both();
    await a.edit(() => go(203));
    await swap();
    final id = one().id;
    await a.edit(() => go(10));
    v.beforePush = () async => v.done(id);
    await a.sync(v);
    expect(rows(), isEmpty);
    await a.sync(v);
    expect(await a.asking, [sen]);
  });

  test('bấm Xong ngay sau khi máy vừa hỏi máy chủ: Xong vẫn thắng', () async {
    await both();
    await a.edit(() => go(203));
    await swap();
    final id = one().id;
    // máy A chưa biết đã Xong mà gửi km mới
    await a.edit(() => go(10));
    v.afterPull = () => v.done(id);
    await a.sync(v);
    expect(rows(), isEmpty);
    await a.sync(v);
    expect(await a.asking, [sen]);

    // máy B chưa biết dòng này từng có mà gửi lần đầu
    v.todo.remove(id);
    b = Phone();
    v.afterPull = () {
      v.pushChoresNow([
        NetRow(id, const {'text': sen, 'km': 203}, 1),
      ]);
      v.done(id);
    };
    await b.join(v);
    expect(rows(), isEmpty);
    await b.sync(v);
    expect(await b.asking, [sen]);
  });

  test('tắt rồi bật lại ngay: gửi lại, không hỏi', () async {
    await a.join(v);
    await a.edit(() => go(203));
    await a.sync(v);
    for (final on in [false, true]) {
      await a.edit(() async {
        item(sen).enabled = on;
        await Maintenance.i.changed();
      });
      await a.sync(v);
      expect(rows().length, on ? 1 : 0);
      expect(await a.asking, isEmpty);
    }
  });

  test(
    'mất mạng, mất hồi âm: để dành, không gửi trùng, không hỏi nhầm',
    () async {
      await both();
      v.down = true;
      await a.edit(() => go(203));
      await expectLater(a.sync(v), throwsA(isA<CloudError>()));
      v
        ..down = false
        ..loseReply = true;
      await expectLater(a.sync(v), throwsA(isA<CloudError>()));
      await swap();
      expect(rows().length, 1);
      await a.reset(sen);
      v.loseReply = true;
      await expectLater(a.sync(v), throwsA(isA<CloudError>()));
      await swap();
      expect(rows(), isEmpty);
      expect(await a.asking, isEmpty);
      expect(await b.asking, isEmpty);
    },
  );

  test('đổi tài khoản: quên mốc cũ, gửi lại cho tài khoản mới', () async {
    await a.join(v);
    await a.edit(() => go(203));
    await a.sync(v);
    final w = Server();
    await a.open((s, c) async {
      await s.join('khac');
      final got = await c.pull(w, 'khac');
      await s.run(w);
      await c.settle(w, got);
    });
    expect(w.shown.length, 1);
    // vừa đăng xuất giữa chừng: không ghi
    await a.edit(() => go(5));
    await a.open((s, c) async => c.settle(w, [], mine: () => false));
    expect(w.one.data!['km'], 203);
  });

  test('mã dài, tên rất dài vẫn trong 100 ký tự', () {
    final i = MaintItem(
      VehicleMode.moto,
      'Rửa xe ${'thật kỹ ' * 40}',
      99999999,
      resetAt: DateTime(2199),
    );
    expect(Chores.idOf(i).length, lessThan(60));
    expect(Chores.idOf(i), Chores.idOf(MaintItem.fromJson(i.toJson())));
  });

  test('đường gửi thật từ chối dòng không phải của xe', () {
    final c = Cloud(url: 'http://127.0.0.1:1', anon: 'x');
    expect(
      () => c.pushChores([const NetRow('viec-rieng', null, 1)]),
      throwsArgumentError,
    );
  });

  test('câu hỏi theo tên mục', () {
    expect(choreQuestion(sen), 'Đã tra dầu sên xong?');
    expect(choreQuestion('Kiểm tra phanh'), 'Đã kiểm tra phanh xong?');
    expect(choreQuestion('Thay lốp Michelin'), 'Đã thay lốp Michelin xong?');
    expect(choreQuestion('Dầu phanh'), 'Đã làm xong "Dầu phanh"?');
    expect(choreQuestion('(xích)'), 'Đã làm xong "(xích)"?');
    for (final i in Maintenance.defaults()) {
      expect(choreQuestion(i.name), isNot(contains('"')), reason: i.name);
    }
  });

  test('ngẫu nhiên ba máy: việc hiện ra luôn khớp với km', () async {
    final seeds = int.parse(Platform.environment['SEEDS'] ?? '25');
    for (var seed = 0; seed < seeds; seed++) {
      final r = Random(seed), s = Server();
      final ps = [Phone(), Phone(), Phone()];
      for (final p in ps) {
        await p.join(s);
      }
      final asked = <String>{}; // đã bấm Xong thật bên Nhắc việc
      for (var n = 0; n < 40; n++) {
        final p = ps[r.nextInt(3)];
        switch (r.nextInt(9)) {
          case 0 || 1:
            await p.edit(() => go(20.0 + r.nextInt(120) + r.nextDouble()));
          case 2:
            final l = s.shown.keys.toList();
            if (l.isNotEmpty) {
              final id = l[r.nextInt(l.length)];
              asked.add(id);
              // có lúc bấm Xong rơi đúng lúc máy đang gửi
              void late() {
                if (s.shown.containsKey(id)) s.done(id);
              }

              switch (r.nextInt(3)) {
                case 0:
                  s.done(id);
                case 1:
                  s.beforePush = () async => late();
                default:
                  s.afterPull = late;
              }
            }
          case 3:
            await p.open((_, c) async {
              if (c.asking.isEmpty) return;
              final i = c.asking.first;
              // chỉ hỏi về việc người dùng đã bấm Xong thật
              expect(asked, contains(Chores.idOf(i)), reason: 'seed $seed');
              r.nextBool() ? await Maintenance.i.reset(i) : await c.notYet(i);
            });
          case 4:
            await p.edit(() => Maintenance.i.reset(item(sen)));
          case 5:
            await p.edit(() async {
              final i = item('Kiểm tra phanh');
              r.nextBool() ? i.enabled = !i.enabled : i.everyKm = 300 + n;
              await Maintenance.i.changed();
            });
          case 6:
            s.loseReply = r.nextInt(4) == 0;
            try {
              await p.sync(s);
            } on CloudError catch (_) {}
            s.loseReply = false;
          default:
            await p.sync(s);
        }
      }
      for (var k = 0; k < 4; k++) {
        for (final p in ps) {
          await p.sync(s);
        }
      }
      // mỗi mục tới mốc: hoặc đang hiện bên Nhắc việc, hoặc đang chờ trả lời
      for (final p in ps) {
        await p.open((_, c) async {
          final due = {
            for (final i in Maintenance.i.items)
              if (i.enabled && i.km >= i.everyKm - .0004) Chores.idOf(i),
          };
          final ask = {for (final i in c.asking) Chores.idOf(i)};
          expect({...s.shown.keys, ...ask}, due, reason: 'seed $seed');
          expect(ask.intersection(s.shown.keys.toSet()), isEmpty);
        });
      }
    }
  });
}
