import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/screens/learn_screen.dart';
import 'package:hanh_trinh/tracker.dart';

/// Màn "Học đường trước": nút quay lại lùi từng bước trong trang, chuyển sang dẫn đường, khoá khi đang ghi.
void main() {
  const codec = StandardMethodCodec();
  var webMoves = true;
  final calls = <String>[];
  Map? params;
  int? id;

  Future<void> fromWeb(WidgetTester t, String m, [Object? a]) async {
    t.binding.defaultBinaryMessenger.handlePlatformMessage(
      'xedap/learn/$id',
      codec.encodeMethodCall(MethodCall(m, a)),
      (_) {},
    );
    await t.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester t,
    void Function(LearnGoal?) done, {
    bool saved = false,
  }) async {
    final m = t.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(SystemChannels.platform_views, (c) async {
      if (c.method == 'create') {
        final a = c.arguments as Map;
        id = a['id'] as int;
        params = const StandardMessageCodec().decodeMessage(
          ByteData.sublistView(a['params'] as Uint8List),
        ) as Map;
        m.setMockMethodCallHandler(MethodChannel('xedap/learn/$id'), (c) async {
          calls.add(c.method);
          return c.method == 'back' ? webMoves : null;
        });
        return 1;
      }
      if (c.method == 'resize') return {'width': 100.0, 'height': 100.0};
      return null;
    });
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () async => done(
              await Navigator.of(c).push<LearnGoal>(
                MaterialPageRoute(builder: (_) => LearnScreen(saved: saved)),
              ),
            ),
            child: const Text('mở'),
          ),
        ),
      ),
    );
    await t.tap(find.text('mở'));
    await t.pumpAndSettle();
  }

  testWidgets('Quay lại: lùi trong trang trước, ở màn đầu mới đóng', (t) async {
    calls.clear();
    webMoves = true;
    await open(t, (_) {}, saved: true);
    expect(params!['saved'], true);
    expect(params!['kg'], isA<double>());
    expect(params!['chu'], 1.0);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byType(LearnScreen), findsOneWidget);
    webMoves = false;
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byType(LearnScreen), findsNothing);
    expect(calls, ['back', 'back']);
  });

  testWidgets('Đi thật: đóng màn và trả điểm đến', (t) async {
    LearnGoal? got;
    await open(t, (g) => got = g);
    await fromWeb(t, 'nav', {'name': 'Hồ Ea Kao', 'lat': 12.63, 'lng': 108.06});
    expect(find.byType(LearnScreen), findsNothing);
    expect(got!.name, 'Hồ Ea Kao');
    expect(got!.dest.latitude, 12.63);
    expect(got!.dest.longitude, 108.06);
  });

  testWidgets('Nút về Hành Trình trong trang đóng màn', (t) async {
    await open(t, (_) {});
    await fromWeb(t, 'close');
    expect(find.byType(LearnScreen), findsNothing);
  });

  testWidgets('Đang ghi chuyến thật thì không mở', (t) async {
    Tracker.i.state = TrackState.running;
    addTearDown(() => Tracker.i.state = TrackState.idle);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => openLearn(c),
              child: const Text('mở'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('mở'));
    await t.pump();
    expect(find.byType(LearnScreen), findsNothing);
    expect(find.textContaining('Đang ghi chuyến thật'), findsOneWidget);
    await t.pumpAndSettle();
  });
}
