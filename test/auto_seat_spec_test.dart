import 'package:flutter_test/flutter_test.dart';
import 'package:merch_app/auto_seat.dart';
import 'package:merch_app/models2.dart';
import 'package:merch_app/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('「小美 146」= 1、4、6 號；黏在一起也看得懂', () {
    final (c, bad) = parseRoster('小美 146\n阿欣23\nuser2024 6\nabc');
    expect([for (final x in c) '${x.buyer}${x.n}'],
        ['小美1', '小美4', '小美6', '阿欣2', '阿欣3', 'user20246']);
    expect(bad, ['看不懂：abc']);
  });

  test('例子：小美 146、阿欣 23、樂樂 45 → 第 1 車坐滿，樂樂的 4 號去第 2 車', () {
    SharedPreferences.setMockInitialValues({});
    final s = Store();
    final g = Group(id: 'g', name: '團');
    s.groups.add(g);
    final plan = applySeats(s, g, '小美 146\n阿欣 23\n樂樂 45');
    final cars = familyOf(s, g);
    expect(cars.length, 2);
    expect(cars[0].slots.every((x) => x.taken), true);
    expect([for (final m in kSeatOrder) cars[0].slots.firstWhere((x) => x.member == m).buyer],
        ['小美', '阿欣', '阿欣', '小美', '樂樂', '小美']);
    expect(cars[1].slots.firstWhere((x) => x.member == 'Taesan').buyer, '樂樂');
    expect(plan.newCars, 1);

    // 再貼新的人，舊的位不變。
    applySeats(s, g, '新人 1');
    expect(cars[0].slots.firstWhere((x) => x.member == 'Sungho').buyer, '小美');
    expect(familyOf(s, g)[1].slots.firstWhere((x) => x.member == 'Sungho').buyer, '新人');
  });
}
