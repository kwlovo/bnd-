import 'package:flutter_test/flutter_test.dart';
import 'package:merch_app/auto_seat.dart';
import 'package:merch_app/models2.dart';
import 'package:merch_app/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('解讀名單：名字在前，號碼在後，可以多個號碼', () {
    final (c, bad) = parseRoster('riwoomi 2\n@momo 1 4\nlin，３、5\n\nabc\nuser2024 6');
    expect([for (final x in c) '${x.buyer}:${x.n}'],
        ['riwoomi:2', '@momo:1', '@momo:4', 'lin:3', 'lin:5', 'user2024:6']);
    expect(bad, ['看不懂：abc']);
  });

  test('先到先得：先填滿第 1 車，同號碼滿了就開第 2 車，照第 1 車的價錢', () {
    SharedPreferences.setMockInitialValues({});
    final s = Store();
    final g = Group(id: 'g1', name: 'BND 小卡 第1車', slots: [
      for (final m in kSeatOrder) Slot(id: m, member: m, price: 8000),
    ]);
    s.groups.add(g);

    final pre = previewSeats(s, g, 'a 2\nb 2\nc 1\nd 2');
    expect(pre.newCars, 2);
    expect(s.groups.length, 1, reason: '預覽不改任何東西');
    expect(g.slots.every((x) => x.buyer.isEmpty), true);

    final plan = applySeats(s, g, 'a 2\nb 2\nc 1\nd 2');
    expect([for (final r in plan.results) '${r.buyer}${r.car}${r.newCar ? '新' : ''}'],
        ['a1', 'b2新', 'c1', 'd3新']);
    final fam = familyOf(s, g);
    expect(fam.map((x) => x.name), ['BND 小卡 第1車', 'BND 小卡 第2車', 'BND 小卡 第3車']);
    expect(fam[1].slots.length, 6);
    expect(fam[1].slots.firstWhere((x) => x.member == 'Riwoo').buyer, 'b');
    expect(fam[1].slots.every((x) => x.price == 8000), true);

    // 再貼一次：1 號第 1 車已被 c 拿走，所以 e 去第 2 車，不用再開。
    final p2 = applySeats(s, fam[2], 'e 1');
    expect(p2.results.single.car, 2);
    expect(p2.newCars, 0);
  });

  test('第 1 車還沒有位：自動按 1–6 號開位', () {
    SharedPreferences.setMockInitialValues({});
    final s = Store();
    final g = Group(id: 'g', name: 'X');
    s.groups.add(g);
    applySeats(s, g, 'a 6');
    expect(g.slots.length, 6);
    expect(g.slots.firstWhere((x) => x.member == 'Woonhak').buyer, 'a');
  });
}
