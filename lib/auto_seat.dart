import 'models2.dart';
import 'store.dart';

/// 號碼對應的成員（年紀順序）：1 Sungho、2 Riwoo … 6 Woonhak。
const kSeatOrder = ['Sungho', 'Riwoo', 'Jaehyun', 'Taesan', 'Leehan', 'Woonhak'];

/// 名單上的一個要求：誰要幾號。
class Claim {
  Claim(this.buyer, this.n);
  final String buyer;

  /// 1–6
  final int n;
  String get member => kSeatOrder[n - 1];
}

/// 分好的一個位。
class SeatResult {
  SeatResult(this.buyer, this.member, this.car, {required this.newCar});
  final String buyer;
  final String member;

  /// 第幾車（1 開始）。
  final int car;

  /// 這一車是這次新開的。
  final bool newCar;
}

class SeatPlan {
  final results = <SeatResult>[];

  /// 看不懂的行，或這批車根本沒有那個號碼的位。
  final problems = <String>[];
  int newCars = 0;
}

/// 全形數字轉半形。
String _half(String s) => s.replaceAllMapped(
    RegExp('[０-９]'), (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xFF10 + 0x30));

/// 解讀貼上的名單。每行：前面是名字，最後是想要的號碼（1–6），
/// 例如「小美 146」（要 1、4、6 號）、「riwoomi 2」、「momo 1 4」、「lin，3、5」。
(List<Claim>, List<String>) parseRoster(String text) {
  final claims = <Claim>[];
  final bad = <String>[];
  for (final raw in _half(text).split(RegExp(r'\r?\n'))) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final tokens = line
        .split(RegExp(r'[\s,，、/]+'))
        .where((t) => t.isNotEmpty)
        .toList();
    // 從後面數起，全是 1–6 的那幾段都是號碼（「146」= 1、4、6），前面的是名字。
    final nums = <int>[];
    while (tokens.length > 1 && RegExp(r'^[1-6]+$').hasMatch(tokens.last)) {
      nums.insertAll(0, tokens.removeLast().split('').map(int.parse));
    }
    // 名字和號碼黏在一起（「小美146」）：名字不是數字結尾時，拆開最後的 1–6。
    if (nums.isEmpty && tokens.length == 1) {
      final m = RegExp(r'^(.*\D)([1-6]+)$').firstMatch(tokens.single);
      if (m != null) {
        tokens[0] = m[1]!;
        nums.addAll(m[2]!.split('').map(int.parse));
      }
    }
    if (nums.isEmpty) {
      bad.add('看不懂：$line');
      continue;
    }
    final name = tokens.join(' ');
    for (final n in nums) {
      claims.add(Claim(name, n));
    }
  }
  return (claims, bad);
}

/// 先到先得：每個要求按名單順序，放進第一台還有那個成員空位的車；
/// 全部車都滿了就開下一車（照第 1 車的位和價錢）。
/// [cars] 是這批車（第 1 車在前），會被直接改；[newCar] 負責建新車。
SeatPlan seatClaims(List<Group> cars, List<Claim> claims, Group Function(int no) newCar) {
  final plan = SeatPlan();
  final first = cars.first;
  // 第 1 車還沒有位：先按 1–6 號各開一個。
  if (first.slots.isEmpty) {
    for (final m in kSeatOrder) {
      first.slots.add(Slot(id: '${first.id}-$m', member: m));
    }
  }
  final layout = {for (final s in first.slots) s.member};
  final startCars = cars.length;
  for (final c in claims) {
    if (!layout.contains(c.member)) {
      plan.problems.add('${c.buyer} 要 ${c.n} 號（${c.member}），但這批車沒有這個位');
      continue;
    }
    Slot? seat;
    var carNo = 0;
    for (var k = 0; k < cars.length && seat == null; k++) {
      for (final s in cars[k].slots) {
        if (s.member == c.member && !s.taken) {
          seat = s;
          carNo = k + 1;
          break;
        }
      }
    }
    if (seat == null) {
      cars.add(newCar(cars.length + 1));
      carNo = cars.length;
      seat = cars.last.slots.firstWhere((s) => s.member == c.member);
    }
    seat
      ..buyer = c.buyer
      ..paid = false;
    plan.results.add(SeatResult(c.buyer, c.member, carNo, newCar: carNo > startCars));
  }
  plan.newCars = cars.length - startCars;
  return plan;
}

/// 這批車（第 1 車在前，按開車先後）。
List<Group> familyOf(Store s, Group g) =>
    s.groups.where((x) => x.owner && x.familyKey == g.familyKey).toList();

/// 第 1 車的名字去掉「第 N 車」。
String baseName(String name) => name.replaceFirst(RegExp(r'\s*第\s*\d+\s*車\s*$'), '');

/// 照第 1 車開一台新車：同樣的位和價錢、平台、類別、圖片、備註、截團日期、預估成本。
Group copyCar(Store s, Group first, int no, {required String Function() newId}) {
  final g = Group(
    id: newId(),
    name: '${baseName(first.name)} 第$no車',
    platform: first.platform,
    category: first.category,
    image: first.image,
    note: first.note,
    deadline: first.deadline,
    family: first.familyKey,
    steps: {if (first.steps['開團'] case final d?) '開團': d},
    slots: [
      for (final x in first.slots)
        Slot(id: newId(), member: x.member, price: x.price, ownCost: x.ownCost),
    ],
    costs: [
      for (final c in first.costs)
        CostLine.fromJson({...c.toJson(), 'id': newId()}),
    ],
  );
  g.costMode = first.costMode;
  return g;
}

/// 先試算，不改任何東西：給預覽用。
SeatPlan previewSeats(Store s, Group g, String text) {
  final (claims, bad) = parseRoster(text);
  final copies = [for (final c in familyOf(s, g)) Group.fromJson(c.toJson())];
  var n = 0;
  final plan = seatClaims(copies, claims,
      (no) => copyCar(s, copies.first, no, newId: () => 'preview-${n++}'));
  plan.problems.insertAll(0, bad);
  return plan;
}

/// 真的分車：改現有的車，需要時開新車並存檔。
SeatPlan applySeats(Store s, Group g, String text) {
  final (claims, bad) = parseRoster(text);
  final cars = familyOf(s, g);
  final plan = seatClaims(cars, claims, (no) {
    final c = copyCar(s, cars.first, no, newId: s.newId);
    s.groups.add(c);
    return c;
  });
  plan.problems.insertAll(0, bad);
  for (final c in cars) {
    s.saveGroup(c);
  }
  return plan;
}
