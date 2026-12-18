import 'package:flutter_test/flutter_test.dart';
import 'package:hanh_trinh/maintenance.dart';
import 'package:hanh_trinh/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  test('cộng km đúng loại xe, reset về 0, nhắc khi đến hạn', () async {
    final m = Maintenance.i..items = Maintenance.defaults();
    final oil = m.of(VehicleMode.moto).firstWhere((x) => x.name == 'Thay nhớt máy');
    final bikeChain = m.of(VehicleMode.bike).first;
    await m.addKm(VehicleMode.moto, 1600);
    expect(oil.km, 1600);
    expect(bikeChain.km, 0);
    expect(m.due(oil), isTrue);
    expect(m.reminder(VehicleMode.moto), contains('thay nhớt máy'));
    expect(m.reminder(VehicleMode.bike), isEmpty);
    await m.reset(oil);
    expect(oil.km, 0);
    expect(oil.lastRunKm, 1600);
    expect(m.reminder(VehicleMode.moto), isNot(contains('thay nhớt máy')));
  });
}
