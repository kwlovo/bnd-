import 'package:flutter_test/flutter_test.dart';
import 'package:merch_app/auto_seat.dart';
import 'package:merch_app/models2.dart';
import 'package:merch_app/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('paid = 已付款；其他數字是電話號碼，要記完整', () {
    final (c, bad) = parseRoster(
        '小美 146 paid\n阿欣 91234567 23\n樂樂 45 9123 4567 PAID\n小明 61234567 5\nuser2024 6');
    String show(Claim x) => '${x.buyer}|${x.n}|${x.phone}|${x.paid ? '付' : ''}';
    expect(c.map(show).toList(), [
      '小美|1||付', '小美|4||付', '小美|6||付',
      '阿欣|2|91234567|', '阿欣|3|91234567|',
      '樂樂|4|91234567|付', '樂樂|5|91234567|付',
      '小明|5|61234567|',
      'user2024|6||',
    ]);
    expect(bad, isEmpty);
  });

  test('分車時寫入電話和已付', () {
    SharedPreferences.setMockInitialValues({});
    final s = Store();
    final g = Group(id: 'g', name: '團');
    s.groups.add(g);
    applySeats(s, g, '小美 1 paid\n阿欣 91234567 2');
    final a = g.slots.firstWhere((x) => x.member == 'Sungho');
    final b = g.slots.firstWhere((x) => x.member == 'Riwoo');
    expect([a.buyer, a.paid, a.phone], ['小美', true, '']);
    expect([b.buyer, b.paid, b.phone], ['阿欣', false, '91234567']);
  });
}
