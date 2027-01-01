import 'models2.dart';
import 'store.dart';

/// 號碼對應的成員（年紀順序）：1 Sungho、2 Riwoo … 6 Woonhak。
const kSeatOrder = ['Sungho', 'Riwoo', 'Jaehyun', 'Taesan', 'Leehan', 'Woonhak'];

/// 名單上的一個要求：誰要幾號。
class Claim {
  Claim(this.buyer, this.n, {this.phone = '', this.paid = false});
  final String buyer;

  /// 1–6
  final int n;

  /// 電話號碼（沒寫就空白）。
  final String phone;

  /// 名單上寫了 paid：已付款。
  final bool paid;
  String get member => kSeatOrder[n - 1];
}

/// 分好的一個位。
class SeatResult {
  SeatResult(this.buyer, this.member, this.car,
      {required this.newCar, this.phone = '', this.paid = false});
  final String phone;
  final bool paid;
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

/// 解讀貼上的名單。每行：名字、想要的號碼（1–6），可以再加電話號碼和「paid」，例如
/// 「小美 146」（要 1、4、6 號）、「小美 146 paid」（已付款）、「小美 91234567 146」（有電話）。
/// 沒有名字、只有電話的（「5941 1467 16」），電話就是名字。
/// 號碼 = 最後一段只有 1–6、最多 6 個數字的；其他全是數字的是電話（分開幾段寫會接起來）。
(List<Claim>, List<String>) parseRoster(String text) {
  final claims = <Claim>[];
  final bad = <String>[];
  final seatCode = RegExp(r'^[1-6]{1,6}$');
  final digits = RegExp(r'^\+?\d+$');
  final paidWord = RegExp(r'^(paid|已付|已付款|付了)$', caseSensitive: false);
  for (final raw in _half(text).split(RegExp(r'\r?\n'))) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final all = line
        .split(RegExp(r'[\s,，、/]+'))
        .where((t) => t.isNotEmpty)
        .toList();
    final paid = all.any(paidWord.hasMatch);
    final tokens = all.where((t) => !paidWord.hasMatch(t)).toList();

    // 號碼：最後一段像號碼的（至少要留一段做名字或電話）；
    // 前面緊接的單個數字也是號碼（「momo 1 4」）。
    final nums = <int>[];
    var seatAt = -1;
    for (var k = tokens.length - 1; k >= 1; k--) {
      if (seatCode.hasMatch(tokens[k])) {
        seatAt = k;
        break;
      }
    }
    final seatIdx = <int>{};
    if (seatAt >= 0) {
      seatIdx.add(seatAt);
      for (var k = seatAt - 1; k >= 1 && RegExp(r'^[1-6]$').hasMatch(tokens[k]); k--) {
        seatIdx.add(k);
      }
      for (final k in seatIdx.toList()..sort()) {
        nums.addAll(tokens[k].split('').map(int.parse));
      }
    }
    final name = <String>[];
    final phone = StringBuffer();
    for (var k = 0; k < tokens.length; k++) {
      if (seatIdx.contains(k)) continue;
      if (digits.hasMatch(tokens[k])) {
        phone.write(tokens[k]);
      } else {
        name.add(tokens[k]);
      }
    }
    // 名字和號碼黏在一起（「小美146」）：名字不是數字結尾時，拆開最後的 1–6。
    if (nums.isEmpty && name.length == 1 && phone.isEmpty) {
      final m = RegExp(r'^(.*\D)([1-6]{1,6})$').firstMatch(name.single);
      if (m != null) {
        name[0] = m[1]!;
        nums.addAll(m[2]!.split('').map(int.parse));
      }
    }
    // 沒有名字：電話就是名字。
    final who = name.isNotEmpty ? name.join(' ') : phone.toString();
    if (nums.isEmpty || who.isEmpty) {
      bad.add('看不懂：$line');
      continue;
    }
    for (final n in nums) {
      claims.add(Claim(who, n, phone: phone.toString(), paid: paid));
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
      ..phone = c.phone
      ..paid = c.paid
      ..paidDate = c.paid ? DateTime.now().toIso8601String().substring(0, 10) : '';
    plan.results.add(SeatResult(c.buyer, c.member, carNo,
        newCar: carNo > startCars, phone: c.phone, paid: c.paid));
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
