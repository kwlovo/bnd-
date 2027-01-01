import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/money.dart';
import '../main.dart';
import '../models.dart' show kShipMethods;
import '../auto_seat.dart';
import '../models2.dart';
import '../ui.dart';
import 'buyers_page.dart' show buyerKey, carsOf;
import 'group_page.dart' show SlotPage;
import 'item_form.dart' show today;
import 'pack_picker.dart';
import 'templates_page.dart';

/// 車主的一台車，按草圖分成四個畫面：開車、下單、到貨後、成本。
class GroupFlowPage extends StatefulWidget {
  const GroupFlowPage(this.groupId, {super.key});
  final String groupId;
  @override
  State<GroupFlowPage> createState() => _GroupFlowPageState();
}

class _GroupFlowPageState extends State<GroupFlowPage> {
  Group get g => store.groupOf(widget.groupId)!;
  /// 目前看的是哪一步的畫面，跟著四個進度走：開團、下單、到貨、打包寄出；另有「成本」。
  /// 「打包寄出」那一頁在程式裡叫「寄出」。
  late String view = g.nextStep.isEmpty || g.nextStep == '分好' ? '寄出' : g.nextStep;
  bool samePrice = false;

  /// 按了名字：座位圖只有這個人的位發亮，其他變淡。null = 沒有選人。
  String? focus;
  final postCtl = <String, TextEditingController>{};
  final outCtl = <String, TextEditingController>{};
  final allPrice = TextEditingController();
  final orderAmount = TextEditingController();
  String orderCurrency = 'HKD';
  final priceCtl = <String, TextEditingController>{};
  late final nameCtl = TextEditingController(text: g.name);
  late final noteCtl = TextEditingController(text: g.note);

  /// 到貨時才決定郵寄方式：每位車員先預設平郵、補 $4、實付 $2.4，之後逐個改。
  void _arrive() {
    g.steps['到貨'] = today();
    for (final s in g.slots.where((s) => s.sold && s.postIn == 0 && s.postOut == 0)) {
      s
        ..ship = '平郵'
        ..postIn = 400
        ..postOut = 240;
    }
    view = '到貨';
    _save();
  }

  void _save() {
    g.costMode = 'even';
    // 後面的步驟完成了，前面的也算完成。
    if (g.steps.containsKey('到貨')) g.steps.putIfAbsent('下單', today);
    if (g.steps.containsKey('下單')) g.steps.putIfAbsent('開團', today);
    final sold = g.slots.where((s) => s.sold).toList();
    final arrived = g.steps.containsKey('到貨');
    void setStep(String k, bool done) {
      if (done) {
        g.steps.putIfAbsent(k, today);
      } else {
        g.steps.remove(k);
      }
    }

    setStep('分好', arrived && sold.isNotEmpty && sold.every((s) => s.packed));
    setStep('寄出', arrived && sold.isNotEmpty && sold.every((s) => s.sent));
    store.saveGroup(g);
    setState(() {});
  }

  void _say(String s) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> _copy(String key) async {
    await Clipboard.setData(
        ClipboardData(text: renderTemplate(store.templates[key] ?? '', g)));
    _say('已複製${kTemplateNames[key]}文案');
  }

  Future<void> _pickImage() async {
    final x = await ImagePicker()
        .pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 85);
    if (x == null) return;
    g.image = base64Encode(await x.readAsBytes());
    _save();
  }

  /// 貼上名單：每行「名字 號碼」，先到先得分車，不夠位就開下一車。先預覽，確認才分。
  Future<void> _paste() async {
    // 不自動讀剪貼簿（iPhone 每次都會彈出「貼上」確認），讓用戶自己貼進框裡。
    final text = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(builder: (c, setS) {
        final plan = previewSeats(store, g, text.text);
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(c).bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.8),
            child: ListView(shrinkWrap: true, children: [
              const Text('貼上名單自動分車',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              const Text(
                  '每行一個人：前面是名字，最後的數字是想要的號碼，例如「小美 146」= 要 1、4、6 號。\n'
                  '可以加電話號碼（會記下完整號碼）；寫「paid」= 已付款，例如「小美 91234567 146 paid」。\n'
                  '號碼 = 成員：1 Sungho、2 Riwoo、3 Jaehyun、4 Taesan、5 Leehan、6 Woonhak。\n'
                  '按名單先後先到先得，先填滿第 1 車，那個號碼滿了就放下一車，不夠就自動開新車。',
                  style: TextStyle(fontSize: 12, color: cSub)),
              const SizedBox(height: 8),
              TextField(
                controller: text,
                autofocus: true,
                minLines: 4,
                maxLines: 10,
                decoration: const InputDecoration(hintText: '小美 146 paid\n阿欣 91234567 23\n樂樂 45'),
                onChanged: (_) => setS(() {}),
              ),
              const SizedBox(height: 8),
              if (plan.results.isNotEmpty) ...[
                Text(
                  '分 ${plan.results.length} 個位'
                  '${plan.newCars > 0 ? '，會新開 ${plan.newCars} 台車' : ''}',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                for (final r in plan.results)
                  Text(
                    '${r.buyer}${r.phone.isEmpty ? '' : '（${r.phone}）'} → 第 ${r.car} 車 ${r.member}'
                    '${r.paid ? ' · 已付' : ''}${r.newCar ? '（新開）' : ''}',
                    style: TextStyle(fontSize: 13, color: r.newCar ? cNavy : cInk),
                  ),
              ],
              for (final p in plan.problems)
                Text(p, style: const TextStyle(fontSize: 13, color: cWarn)),
              const SizedBox(height: 12),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: plan.results.isEmpty ? null : () => Navigator.pop(c, true),
                child: Text(plan.results.isEmpty ? '貼上名單後會先預覽' : '照這樣分車'),
              ),
            ]),
          ),
        );
      }),
    );
    if (ok != true) return;
    final plan = applySeats(store, g, text.text);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('分好了 ${plan.results.length} 個位'
            '${plan.newCars > 0 ? '，新開了 ${plan.newCars} 台車' : ''}')));
  }

  /// 座位圖：這批每台車的每個位。灰 = 剩位、粉 = 未付、綠 = 已付、藍 = 已寄。
  Widget _seatMap() {
    final cars = familyOf(store, g);
    if (cars.every((c) => c.slots.isEmpty)) return const SizedBox.shrink();
    Widget seat(Group car, Slot s, double size) {
      final (Color bg, Color fg, Border? border) = s.self
          ? (Colors.white, cNavy, Border.all(color: cNavy))
          : !s.taken
              ? (const Color(0xFFE6E9EE), cSub, null)
              : s.sent
                  ? (cAccent, Colors.white, null)
                  : s.paid
                      ? (cGoodTint, cGood, null)
                      : (const Color(0xFFFBDDE7), const Color(0xFFA02D5C), null);
      final n = kSeatOrder.indexOf(s.member);
      // 選了某人：他的位加粗深藍框發亮，其他位變淡。
      final mine = focus != null && s.sold && buyerKey(s.buyer) == focus;
      final dim = focus != null && !mine;
      return Opacity(
        opacity: dim ? 0.25 : 1,
        child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _seatActions(car, s),
        child: Container(
          width: size,
          height: size,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(8),
              border: mine ? Border.all(color: cNavy, width: 3) : border,
              boxShadow: mine
                  ? const [BoxShadow(color: Color(0x662B55D9), blurRadius: 8)]
                  : null),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(n >= 0 ? '${n + 1}' : s.member.characters.first,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: fg)),
            Text(
              s.self ? '自留' : (s.taken ? s.buyer.replaceFirst(RegExp(r'^@'), '') : s.member),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 9, color: fg),
            ),
          ]),
        ),
      ),
      );
    }

    Widget legend(Color c, String t, {Border? b}) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
              width: 12,
              height: 12,
              decoration:
                  BoxDecoration(color: c, borderRadius: BorderRadius.circular(3), border: b)),
          const SizedBox(width: 4),
          Text(t, style: const TextStyle(fontSize: 11, color: cSub)),
        ]);

    return Card2(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('座位圖', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        // 最上面：還剩哪些號碼。
        Builder(builder: (_) {
          final left = [
            for (final (k, car) in cars.indexed)
              if (car.slots.any((s) => !s.taken))
                '第${k + 1}車 ${[
                  for (final s in car.slots)
                    if (!s.taken) kSeatOrder.contains(s.member) ? '${kSeatOrder.indexOf(s.member) + 1}' : s.member,
                ].join('、')} 號',
          ];
          return Text(left.isEmpty ? '全部坐滿' : '還剩：${left.join('；')}',
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: left.isEmpty ? cGood : cNavy));
        }),
        const SizedBox(height: 4),
        Wrap(spacing: 10, runSpacing: 4, children: [
          legend(const Color(0xFFE6E9EE), '剩位'),
          legend(const Color(0xFFFBDDE7), '未付'),
          legend(cGoodTint, '已付'),
          legend(cAccent, '已寄'),
          legend(Colors.white, '自留', b: Border.all(color: cNavy)),
        ]),
        for (final (k, car) in cars.indexed) ...[
          const SizedBox(height: 8),
          Row(children: [
            Text('第 ${k + 1} 車',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: car.id == g.id ? cAccent : cSub)),
            const SizedBox(width: 6),
            Text('${car.slots.where((s) => s.taken).length}/${car.slots.length}',
                style: const TextStyle(fontSize: 11, color: cSub)),
            if (car.id != g.id)
              const Text('  點座位去那一車', style: TextStyle(fontSize: 11, color: cSub)),
          ]),
          const SizedBox(height: 4),
          // 一行剛好放 6 個位，位多的話換行。
          LayoutBuilder(builder: (context, box) {
            final w = ((box.maxWidth - 4 * 5) / 6).clamp(40.0, 64.0);
            return Wrap(spacing: 4, runSpacing: 4, children: [
              for (final s in car.slots) seat(car, s, w),
            ]);
          }),
        ],
        // 按名字看那個人坐哪幾車、哪幾號。
        Builder(builder: (_) {
          final names = <String, String>{};
          for (final car in cars) {
            for (final s in car.slots.where((s) => s.sold)) {
              names.putIfAbsent(buyerKey(s.buyer), () => s.buyer);
            }
          }
          if (names.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('按名字，座位圖會亮起他的位：', style: TextStyle(fontSize: 12, color: cSub)),
              ),
              for (final b in names.values)
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  showCheckmark: false,
                  label: Text(b, style: const TextStyle(fontSize: 12)),
                  selected: focus == buyerKey(b),
                  // 再按一次取消。
                  onSelected: (_) => setState(
                      () => focus = focus == buyerKey(b) ? null : buyerKey(b)),
                ),
            ]),
          );
        }),
      ]),
    );
  }

  /// 某人在這批車的全部位，例如「第1車 1、4、6號；第2車 4號」。
  String _seatsOf(String buyer) {
    final key = buyerKey(buyer);
    final parts = <String>[];
    for (final (k, car) in familyOf(store, g).indexed) {
      final nums = [
        for (final s in car.slots)
          if (s.taken && !s.self && buyerKey(s.buyer) == key)
            kSeatOrder.contains(s.member) ? '${kSeatOrder.indexOf(s.member) + 1}' : s.member,
      ];
      if (nums.isNotEmpty) parts.add('第${k + 1}車 ${nums.join('、')}號');
    }
    return parts.join('；');
  }

  /// 按座位圖的一格：改狀態（未付／已付／已寄／剩位），看這個人坐哪裡，或打開那個位改資料。
  Future<void> _seatActions(Group car, Slot s) async {
    final n = kSeatOrder.indexOf(s.member);
    final label = '${car.id == g.id ? '' : '${baseName(car.name)} '}${n >= 0 ? '${n + 1}號 ' : ''}${s.member}';
    final act = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(s.taken && !s.self ? '${s.buyer} · $label' : label,
                style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: s.taken && !s.self
                ? Text('${s.phone.isEmpty ? '' : '電話 ${s.phone}\n'}${s.buyer} 的位：${_seatsOf(s.buyer)}')
                : null,
          ),
          if (s.taken && !s.self) ...[
            for (final (k, t) in const [('unpaid', '未付'), ('paid', '已付'), ('sent', '已寄')])
              ListTile(
                leading: Icon(
                    (k == 'sent' && s.sent) ||
                            (k == 'paid' && s.paid && !s.sent) ||
                            (k == 'unpaid' && !s.paid && !s.sent)
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked),
                title: Text(t),
                onTap: () => Navigator.pop(c, k),
              ),
            ListTile(
              leading: const Icon(Icons.event_seat_outlined),
              title: const Text('改成剩位（拿走這個人）'),
              onTap: () => Navigator.pop(c, 'free'),
            ),
          ],
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: Text(s.taken ? '打開這個位改資料' : '填這個位的車員'),
            onTap: () => Navigator.pop(c, 'edit'),
          ),
        ]),
      ),
    );
    if (act == null || !mounted) return;
    if (act == 'edit') {
      if (car.id == g.id) {
        await _slot(s);
      } else {
        await Navigator.push(
            context, MaterialPageRoute(builder: (_) => SlotPage(car.id, s.id)));
      }
      setState(() {});
      return;
    }
    if (act == 'free' &&
        !await confirm(context, '改成剩位？', '${s.buyer} 會從 $label 拿走。', ok: '改成剩位')) {
      return;
    }
    switch (act) {
      case 'unpaid':
        s
          ..paid = false
          ..sent = false;
      case 'paid':
        s
          ..paid = true
          ..paidDate = s.paidDate.isEmpty ? today() : s.paidDate
          ..sent = false;
      case 'sent':
        s
          ..paid = true
          ..paidDate = s.paidDate.isEmpty ? today() : s.paidDate
          ..sent = true
          ..sentDate = today();
      case 'free':
        s
          ..buyer = ''
          ..paid = false
          ..sent = false;
    }
    store.saveGroup(car);
    setState(() {});
  }

  /// 全部車員（這批所有車，在同一頁）：幾張 × 單價 = 要收多少，付了沒有。
  Widget _people() {
    final cars = familyOf(store, g);
    // 按第一次出現的先後（即名單次序）。
    final order = <String>[];
    final seats = <String, List<(int, Slot)>>{};
    for (final (k, car) in cars.indexed) {
      for (final s in car.slots.where((s) => s.sold)) {
        final key = buyerKey(s.buyer);
        if (!seats.containsKey(key)) order.add(key);
        seats.putIfAbsent(key, () => []).add((k + 1, s));
      }
    }
    if (order.isEmpty) return const SizedBox.shrink();
    final all = [for (final v in seats.values) ...v.map((x) => x.$2)];
    final owe = all.where((s) => !s.paid).fold<int>(0, (a, s) => a + s.price);
    final paidPeople = order.where((k) => seats[k]!.every((x) => x.$2.paid)).length;
    final total = all.fold<int>(0, (a, s) => a + s.price);
    return Card2(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('全部車員（${cars.length} 車 · ${order.length} 人 · ${all.length} 張）',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text(
          owe == 0
              ? '全部已付款 · 共 HK\$ ${fmt(total)}'
              : '已付 $paidPeople 人 · 未付 ${order.length - paidPeople} 人 · '
                  '還要收 HK\$ ${fmt(owe)}（共 HK\$ ${fmt(total)}）',
          style: TextStyle(
              fontSize: 13, fontWeight: FontWeight.w700, color: owe == 0 ? cGood : cWarn),
        ),
        const SizedBox(height: 6),
        for (final key in order)
          Builder(builder: (_) {
            final list = seats[key]!;
            final first = list.first.$2;
            final phone = list.map((x) => x.$2.phone).firstWhere((p) => p.isNotEmpty,
                orElse: () => '');
            final prices = {for (final x in list) x.$2.price};
            final sum = list.fold<int>(0, (a, x) => a + x.$2.price);
            final allPaid = list.every((x) => x.$2.paid);
            final somePaid = list.any((x) => x.$2.paid);
            // 例如「1車 1、4、6號 · 2車 4號」。
            final where = <int, List<String>>{};
            for (final (car, s) in list) {
              final n = kSeatOrder.indexOf(s.member);
              where.putIfAbsent(car, () => []).add(n >= 0 ? '${n + 1}' : s.member);
            }
            return InkWell(
              onTap: () => setState(() => focus = focus == key ? null : key),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  border: const Border(top: BorderSide(color: Color(0xFFEBEEF3))),
                  color: focus == key ? cAccentTint : null,
                ),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(first.buyer,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                      if (phone.isNotEmpty)
                        Text(phone, style: const TextStyle(fontSize: 12, color: cSub)),
                      Text(
                        [
                          for (final e in where.entries)
                            '${cars.length > 1 ? '${e.key}車 ' : ''}${e.value.join('、')}號',
                        ].join(' · '),
                        style: const TextStyle(fontSize: 12, color: cSub),
                      ),
                    ]),
                  ),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(
                      prices.length == 1
                          ? '${list.length} 張 × \$${fmt(prices.first)}'
                          : '${list.length} 張',
                      style: const TextStyle(fontSize: 12, color: cSub),
                    ),
                    Text('HK\$ ${fmt(sum)}',
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  ]),
                  const SizedBox(width: 8),
                  // 點一下：這個人全部位一起標為已付／未付。
                  GestureDetector(
                    onTap: () {
                      final to = !allPaid;
                      final touched = <Group>{};
                      for (final (car, s) in list) {
                        s.paid = to;
                        s.paidDate = to ? (s.paidDate.isEmpty ? today() : s.paidDate) : '';
                        if (!to) s.sent = false;
                        touched.add(cars[car - 1]);
                      }
                      for (final c in touched) {
                        store.saveGroup(c);
                      }
                      setState(() {});
                    },
                    child: allPaid
                        ? const Tag('已付', fg: cGood, bg: cGoodTint)
                        : somePaid
                            ? const Tag('部分已付', fg: cWarn, bg: cWarnTint)
                            : const Tag('未付', fg: Color(0xFFA02D5C), bg: Color(0xFFFBDDE7)),
                  ),
                ]),
              ),
            );
          }),
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text('點名字：座位圖亮起他的位；點「未付／已付」：他全部的位一起改。',
              style: TextStyle(fontSize: 11, color: cSub)),
        ),
      ]),
    );
  }

  Future<void> _slot(Slot? s) async {
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => SlotPage(g.id, s?.id)));
    if (store.groupOf(widget.groupId) == null) return;
    priceCtl.clear();
    _save();
  }

  bool _noPost(Slot s) => s.ship == '順豐' || s.ship == '面交' || s.postIn == 0;
  bool _paidOk(Slot s) => _noPost(s) || s.postInPaid;

  CostLine? _line(String name) {
    for (final c in g.costs) {
      if (c.name == name) return c;
    }
    return null;
  }

  /// 加或改一項成本。由預估改為實際時保留預估值來比較。
  Future<void> _cost(CostLine? line, {String name = '', String stage = '下單'}) async {
    final nameC = TextEditingController(text: line?.name ?? name);
    final amount = TextEditingController(text: line == null ? '' : fmt(line.minor));
    final date =
        TextEditingController(text: line?.date.isNotEmpty == true ? line!.date : today());
    var st = line?.stage ?? stage;
    var currency = line?.currency ?? 'HKD';
    var actual = line?.actual ?? false;
    final r = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: Text(line == null ? '加一項成本' : '改成本'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: nameC, decoration: const InputDecoration(labelText: '名稱')),
              const SizedBox(height: 8),
              PickField(
                value: st,
                label: '階段',
                options: kCostStages,
                onChanged: (v) => st = v,
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: amount,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: '金額'),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 100,
                  child: PickField(
                    value: currency,
                    options: store.rates.keys.toList(),
                    onChanged: (v) => currency = v,
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('預估')),
                  ButtonSegment(value: true, label: Text('實際')),
                ],
                selected: {actual},
                showSelectedIcon: false,
                onSelectionChanged: (v) => setD(() => actual = v.first),
              ),
              const SizedBox(height: 8),
              TextField(controller: date, decoration: const InputDecoration(labelText: '日期')),
            ]),
          ),
          actions: [
            if (line != null)
              TextButton(onPressed: () => Navigator.pop(c, 'delete'), child: const Text('刪除')),
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: const Text('儲存')),
          ],
        ),
      ),
    );
    if (r == 'delete') {
      g.costs.remove(line);
    } else if (r == 'save') {
      final minor = parseCents(amount.text);
      if (minor == null || nameC.text.trim().isEmpty) return;
      final rate = currency == line?.currency ? line!.rate : (store.rates[currency] ?? 1);
      if (line == null) {
        g.costs.add(CostLine(
            id: store.newId(),
            stage: st,
            name: nameC.text.trim(),
            minor: minor,
            currency: currency,
            rate: rate,
            actual: actual,
            date: date.text.trim()));
      } else {
        if (!line.actual && actual) line.estHkd = line.hkd;
        line
          ..name = nameC.text.trim()
          ..stage = st
          ..minor = minor
          ..currency = currency
          ..rate = rate
          ..actual = actual
          ..date = date.text.trim();
      }
    } else {
      return;
    }
    _save();
  }

  /// 打包這位車員的包裹：選用料，成本自動算，包材庫存自動扣。
  Future<void> _pack(Slot s) async {
    final uses = [for (final u in s.uses) u.copy()];
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, setS) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(c).viewInsets.bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('${s.buyer} 的包裹用了什麼',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Flexible(
                  child: SingleChildScrollView(
                    child: PackPicker(uses: uses, onChanged: () => setS(() {})),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration:
                      BoxDecoration(color: cAccent, borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    const Expanded(
                      child: Text('這個包裹的包材（計入郵包那一格）',
                          style: TextStyle(fontSize: 13, color: Colors.white)),
                    ),
                    Text('HK\$ ${fmt(store.packCostOf(uses))}',
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
                  ]),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  style: FilledButton.styleFrom(
                      backgroundColor: cNavy, minimumSize: const Size.fromHeight(48)),
                  child: Text('${s.buyer} 打包完成'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (ok != true) return;
    store.consume(s.uses, -1);
    store.consume(uses, 1);
    s
      ..uses = uses
      ..pack = store.packCostOf(uses)
      ..packed = true;
    _save();
  }

  Widget _pill(String t, Color fg, Color bg, VoidCallback? onTap) => Material(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: SizedBox(
            height: 44,
            child: Center(
              child: FittedBox(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(t,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: fg)),
                ),
              ),
            ),
          ),
        ),
      );

  /// 補郵費 → 打包 → 寄出。下一步是亮藍，做完變綠，點綠色可取消。
  Widget _pipeline(Slot s) {
    const grey = Color(0xFFEBEEF3);
    final next = !_paidOk(s) ? 0 : (!s.packed ? 1 : (!s.sent ? 2 : 3));
    final face = s.ship == '面交';
    Widget todo(String t, int k, VoidCallback f) =>
        next == k ? _pill(t, Colors.white, cAccent, f) : _pill(t, cSub, grey, f);
    return Row(children: [
      Expanded(
        child: _noPost(s)
            ? _pill(s.ship == '順豐' ? '到付' : '不用補', cSub, grey, null)
            : s.postInPaid
                // 已補是在「到貨」那頁按的，這裡只顯示、不能取消。
                ? _pill('已補 \$${fmt(s.postIn)}', cGood, cGoodTint, null)
                : todo('標為已補 \$${fmt(s.postIn)}', 0, () {
                    s.postInPaid = true;
                    _save();
                  }),
      ),
      const SizedBox(width: 6),
      Expanded(
        child: s.packed
            ? _pill('已打包 \$${fmt(s.pack)}', cGood, cGoodTint, () => _pack(s))
            : todo('打包', 1, () => _pack(s)),
      ),
      const SizedBox(width: 6),
      Expanded(
        child: s.sent
            ? _pill(
                face
                    ? '已交收'
                    : '已寄 ${s.sentDate.length >= 10 ? s.sentDate.substring(5).replaceAll('-', '/') : ''}',
                cGood,
                cGoodTint, () {
                s.sent = false;
                _save();
              })
            : todo(face ? '已交收' : '寄出', 2, () {
                s
                  ..sent = true
                  ..sentDate = today();
                _save();
              }),
      ),
    ]);
  }

  Widget _stepper() {
    final soldN = g.slots.where((s) => s.sold).length;
    final sentN = g.slots.where((s) => s.sold && s.sent).length;
    return Row(children: [
      // 打包和寄出合成一步，所以這裡不列「分好」。
      for (final s in kSteps.where((s) => s != '分好'))
        Expanded(
          // 點任何一步，下面就顯示那一步的畫面。正在看的那一步是深藍。
          child: InkWell(
          onTap: () => setState(() => view = s),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
            child: Column(children: [
              Container(
                height: 8,
                decoration: BoxDecoration(
                  color: view == s
                      ? cNavy
                      : g.steps.containsKey(s)
                          ? cAccent
                          : const Color(0xFFD5DAE3),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                s == '寄出' ? '打包寄出 $sentN/$soldN' : s,
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: g.steps.containsKey(s) ? FontWeight.w700 : FontWeight.w400),
              ),
              if (g.steps[s] != null && s != '寄出')
                Text(g.steps[s]!.substring(5).replaceAll('-', '/'),
                    style: const TextStyle(fontSize: 10, color: cSub)),
            ]),
          ),
          ),
        ),
    ]);
  }

  /// 每位車員在這一步要做的事。到貨：選郵寄方式和補郵費；打包、寄出：三步進度。
  Widget _stageBody(Slot s, String stage) {
    if (stage == '到貨') {
      final ctl = postCtl.putIfAbsent(
          s.id, () => TextEditingController(text: s.postIn == 0 ? '' : fmt(s.postIn)));
      final quick = switch (s.ship) {
        '平郵' => const ['4', '5', '8.5'],
        '易寄取' => const ['10', '13'],
        _ => const <String>[],
      };
      void setIn(String v) {
        s.postIn = parseCents(v) ?? 0;
        ctl.text = v;
        _save();
      }

      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 6, children: [
          for (final m in kShipMethods)
            ChoiceChip(
              label: Text(m),
              selected: s.ship == m,
              showCheckmark: false,
              onSelected: (_) {
                s.ship = m;
                final (i, o) = switch (m) {
                  '平郵' => (400, 240),
                  '易寄取' => (1000, 1000),
                  _ => (0, 0),
                };
                s
                  ..postIn = i
                  ..postOut = o
                  ..postInPaid = false;
                postCtl.remove(s.id);
                outCtl.remove(s.id);
                _save();
              },
            ),
        ]),
        if (s.ship == '順豐')
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('順豐到付，不用補郵費。', style: TextStyle(fontSize: 12, color: cSub)),
          )
        else if (s.ship == '面交')
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('面交，不用補郵費。', style: TextStyle(fontSize: 12, color: cSub)),
          )
        else ...[
          const SizedBox(height: 6),
          Row(children: [
            SizedBox(
              width: 104,
              child: TextField(
                controller: ctl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(prefixText: '補 \$ '),
                onChanged: (v) {
                  s.postIn = parseCents(v) ?? 0;
                  _save();
                },
              ),
            ),
            const SizedBox(width: 6),
            for (final q in quick)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: ActionChip(label: Text('\$$q'), onPressed: () => setIn(q)),
              ),
            ActionChip(label: const Text('包郵'), onPressed: () => setIn('')),
          ]),
          const SizedBox(height: 8),
          s.postIn == 0
              ? _pill('包郵，不用補', cSub, const Color(0xFFEBEEF3), null)
              : s.postInPaid
                  ? _pill('已補 \$${fmt(s.postIn)}（點一下取消）', cGood, cGoodTint, () {
                      s.postInPaid = false;
                      _save();
                    })
                  : _pill('標為已補 \$${fmt(s.postIn)}', Colors.white, cAccent, () {
                      s.postInPaid = true;
                      _save();
                    }),
        ],
      ]);
    }
    if (stage == '寄出' && (s.ship == '平郵' || s.ship == '易寄取')) {
      // 實付郵費用選的：平郵 2.4／4.3／8.5，易寄取 10／13，特殊情況選「其他」自己填。
      final presets = s.ship == '平郵' ? const [240, 430, 850] : const [1000, 1300];
      final now = '${s.postOut}';
      return Column(children: [
        _pipeline(s),
        const SizedBox(height: 8),
        Row(children: [
          const Expanded(
            child: Text('實付郵費（用來算郵費差價）', style: TextStyle(fontSize: 12, color: cSub)),
          ),
          SizedBox(
            width: 124,
            child: PickField(
              value: now,
              label: '實付郵費',
              options: [for (final p in presets) '$p', '其他'],
              labels: {
                for (final p in presets) '$p': 'HK\$ ${fmt(p)}',
                now: s.postOut == 0 ? '未填' : 'HK\$ ${fmt(s.postOut)}',
                '其他': '其他',
              },
              onChanged: (v) async {
                if (v != '其他') {
                  s.postOut = int.parse(v);
                  _save();
                  return;
                }
                final ctl = TextEditingController();
                final typed = await showDialog<String>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('實付郵費'),
                    content: TextField(
                      controller: ctl,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(prefixText: 'HK\$ '),
                    ),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
                      FilledButton(
                          onPressed: () => Navigator.pop(c, ctl.text),
                          child: const Text('確定')),
                    ],
                  ),
                );
                final cents = typed == null ? null : parseCents(typed);
                if (cents != null) s.postOut = cents;
                _save();
              },
            ),
          ),
        ]),
      ]);
    }
    return _pipeline(s);
  }

  Widget _big(String label, VoidCallback onTap, {Color color = cAccent}) => FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
            backgroundColor: color, minimumSize: const Size.fromHeight(48)),
        child: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      );

  Widget _tile(String label, String value, {String? sub, VoidCallback? onTap}) => Expanded(
        child: Card2(
          onTap: onTap,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label,
                style: TextStyle(
                    fontSize: 12,
                    color: onTap == null ? cSub : cAccent,
                    fontWeight: onTap == null ? FontWeight.w400 : FontWeight.w700)),
            FittedBox(
              child: Text(value,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
            if (sub != null) Text(sub, style: const TextStyle(fontSize: 11, color: cSub)),
          ]),
        ),
      );

  // ---------- 開車：圖片、定價 ----------

  List<Widget> _openView(List<int> costs) {
    final total = g.margin + g.marginIfFull;
    return [
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        InkWell(
          onTap: _pickImage,
          borderRadius: BorderRadius.circular(10),
          child: g.image != null
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.memory(base64Decode(g.image!),
                      width: 66, height: 66, fit: BoxFit.cover, gaplessPlayback: true),
                )
              : Container(
                  width: 66,
                  height: 66,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: cSub, width: 1.5),
                  ),
                  child: const Text('+ 圖片', style: TextStyle(fontSize: 12, color: cSub)),
                ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const FieldLabel('團名'),
            TextField(
              controller: nameCtl,
              onChanged: (v) {
                if (v.trim().isEmpty) return;
                g.name = v.trim();
                store.saveGroup(g);
              },
            ),
          ]),
        ),
      ]),
      const FieldLabel('截團日期（到了還沒下單會提醒你）'),
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () async {
              final now = DateTime.now();
              final d = await showDatePicker(
                context: context,
                initialDate: DateTime.tryParse(g.deadline) ?? now,
                firstDate: DateTime(now.year - 1),
                lastDate: DateTime(now.year + 2),
              );
              if (d == null) return;
              g.deadline = d.toIso8601String().substring(0, 10);
              _save();
            },
            icon: const Icon(Icons.event),
            label: Text(g.deadline.isEmpty ? '設定截團日期' : g.deadline),
          ),
        ),
        if (g.deadline.isNotEmpty)
          IconButton(
            tooltip: '清除截團日期',
            onPressed: () {
              g.deadline = '';
              _save();
            },
            icon: const Icon(Icons.close),
          ),
      ]),
      const FieldLabel('備註'),
      TextField(
        controller: noteCtl,
        maxLines: 3,
        minLines: 1,
        decoration: const InputDecoration(hintText: '例如：截團後記得下單、要問車員什麼'),
        onChanged: (v) {
          g.note = v;
          store.saveGroup(g);
        },
      ),
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const FieldLabel('下單平台'),
            PickField(
              value: kOrderPlatforms.contains(g.platform) ? g.platform : '其他',
              options: kOrderPlatforms,
              onChanged: (v) {
                g.platform = v;
                _save();
              },
            ),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const FieldLabel('位數'),
            Container(
              height: 48,
              alignment: Alignment.centerLeft,
              child: Text('${g.slots.length} 位',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ]),
        ),
      ]),
      const SizedBox(height: 12),
      Card2(
        onTap: () => setState(() => view = '成本'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: const [
            Expanded(
              child:
                  Text('預估成本', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            ),
            Text('逐項填 ›',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: cAccent)),
          ]),
          const SizedBox(height: 4),
          Row(children: [
            Expanded(
              child: Text('合計 HK\$ ${fmt(g.totalCost)}',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            ),
            Text('每位成本 HK\$ ${costs.isEmpty ? '0' : fmt(costs.first)}',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ]),
          const Text('成本永遠每位平均分。郵費和包材另計。',
              style: TextStyle(fontSize: 12, color: cSub)),
        ]),
      ),
      const SizedBox(height: 12),
      Row(children: [
        const Text('全款價',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: cSub)),
        const SizedBox(width: 10),
        Expanded(
          child: SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('全部一樣')),
              ButtonSegment(value: false, label: Text('自己輸入')),
            ],
            selected: {samePrice},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => samePrice = v.first),
          ),
        ),
      ]),
      if (samePrice)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: TextField(
            controller: allPrice,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(prefixText: 'HK\$ ', hintText: '每個位的全款價'),
            onChanged: (v) {
              final p = parseCents(v);
              if (p == null) return;
              // 全部一樣：這批每台車的每個位都用這個價。
              for (final car in familyOf(store, g)) {
                for (final s in car.slots) {
                  s.price = p;
                }
                if (car.id != g.id) store.saveGroup(car);
              }
              priceCtl.clear();
              _save();
            },
          ),
        ),
      const SizedBox(height: 8),
      _seatMap(),
      const SizedBox(height: 8),
      _people(),
      const SizedBox(height: 8),
      if (familyOf(store, g).length > 1)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text('這一車（第 ${familyOf(store, g).indexWhere((c) => c.id == g.id) + 1} 車）的位',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: cSub)),
        ),
      Card2(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Column(children: [
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Expanded(
                child: Text('位（點名字改成員、車員）',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: cSub)),
              ),
              SizedBox(
                width: 96,
                child: Text('全款價 HK\$',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: cSub)),
              ),
              SizedBox(
                width: 56,
                child: Text('每位差價',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: cSub)),
              ),
            ]),
          ),
          for (var k = 0; k < g.slots.length; k++)
            Builder(builder: (_) {
              final s = g.slots[k];
              final ctl = priceCtl.putIfAbsent(
                  s.id, () => TextEditingController(text: s.price == 0 ? '' : fmt(s.price)));
              return Container(
                decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: Color(0xFFEBEEF3)))),
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => _slot(s),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(s.member,
                              style: const TextStyle(
                                  fontSize: 14, fontWeight: FontWeight.w700)),
                          Row(children: [
                            Flexible(
                              child: Text(
                                  s.self ? '我自留' : (s.buyer.isEmpty ? '剩位' : s.buyer),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12, color: cSub)),
                            ),
                            // 有車員的位直接看到付了沒有，點一下切換。
                            if (s.sold) ...[
                              const SizedBox(width: 6),
                              GestureDetector(
                                onTap: () {
                                  s.paid = !s.paid;
                                  s.paidDate = s.paid ? today() : '';
                                  _save();
                                },
                                child: s.paid
                                    ? const Tag('已付', fg: cGood, bg: cGoodTint)
                                    : const Tag('未付', fg: cWarn, bg: cWarnTint),
                              ),
                            ],
                          ]),
                        ]),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 96,
                    child: s.self
                        ? const Text('—', style: TextStyle(color: cSub))
                        : TextField(
                            controller: ctl,
                            enabled: !samePrice,
                            keyboardType:
                                const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (v) {
                              s.price = parseCents(v) ?? 0;
                              _save();
                            },
                          ),
                  ),
                  SizedBox(
                    width: 56,
                    child: Text(
                      s.self
                          ? '不計'
                          : '${s.price - costs[k] >= 0 ? '+' : ''}${fmt(s.price - costs[k])}',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: s.self ? cSub : (s.price - costs[k] >= 0 ? cGood : cWarn)),
                    ),
                  ),
                ]),
              );
            }),
        ]),
      ),
      const SizedBox(height: 8),
      // 手機上放不下一行時自動換行，不會擠爆。
      Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        OutlinedButton.icon(
          onPressed: () => _slot(null),
          icon: const Icon(Icons.add),
          label: const Text('加一個位'),
        ),
        if (g.slots.isEmpty) ...[
          OutlinedButton(
            onPressed: () {
              for (final m in store.members.where((m) => m != '團體')) {
                g.slots.add(Slot(id: store.newId(), member: m));
              }
              _save();
            },
            child: const Text('每位成員各一個'),
          ),
        ],
        Text('全部賣出差價 ${total >= 0 ? '+' : ''}${fmt(total)}',
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.w700, color: total >= 0 ? cGood : cWarn)),
      ]),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
        onPressed: _paste,
        icon: const Icon(Icons.content_paste),
        label: const Text('貼上名單自動分車'),
      ),
      const SizedBox(height: 16),
      _big(g.steps.containsKey('開團') ? '複製開車文案' : '開車並複製開車文案', () {
        g.steps.putIfAbsent('開團', today);
        _save();
        _copy('open');
      }),
    ];
  }

  // ---------- 下單 ----------

  List<Widget> _orderView(List<int> costs) {
    final unpaid = g.slots.where((s) => s.sold && !s.paid).toList();
    final free = g.slots.where((s) => !s.taken).length;
    final line = _line('下單價格');
    return [
      if (unpaid.isNotEmpty || free > 0)
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: cWarnTint, borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              [
                if (unpaid.isNotEmpty)
                  '還有 ${unpaid.length} 人未付：${unpaid.map((s) => '${s.buyer}（${s.member} 位 \$${fmt(s.price)}）').join('、')}。',
                if (free > 0) '剩位 $free 個。',
              ].join(''),
              style: const TextStyle(fontSize: 13, color: cWarn, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              if (unpaid.isNotEmpty)
                OutlinedButton(onPressed: () => _copy('dun'), child: const Text('複製催款訊息')),
              if (free > 0)
                OutlinedButton(onPressed: () => _copy('left'), child: const Text('複製剩位文案')),
            ]),
          ]),
        ),
      const FieldLabel('位和付款（點「未付」可直接標為已付）'),
      Card2(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        child: Column(children: [
          for (var k = 0; k < g.slots.length; k++)
            Builder(builder: (_) {
              final s = g.slots[k];
              return InkWell(
                onTap: () => _slot(s),
                child: Container(
                  decoration: BoxDecoration(
                      border: k == 0
                          ? null
                          : const Border(top: BorderSide(color: Color(0xFFEBEEF3)))),
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(children: [
                    SizedBox(
                      width: 76,
                      child: Text(s.member,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    ),
                    Expanded(
                      child: Text(
                        s.self ? '我自留' : (s.buyer.isEmpty ? '剩位' : '${s.buyer} · ${s.source}${carsOf(s.buyer) > 1 ? ' · 也在另外 ${carsOf(s.buyer) - 1} 台車' : ''}'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13, color: s.taken ? cInk : cAccent),
                      ),
                    ),
                    Text(s.self ? '成本 \$${fmt(costs[k])}' : '\$${fmt(s.price)}',
                        style: const TextStyle(fontSize: 13)),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 48,
                      child: !s.sold
                          ? const SizedBox()
                          : InkWell(
                              onTap: () {
                                s.paid = !s.paid;
                                if (s.paid) s.paidDate = today();
                                _save();
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                child: s.paid
                                    ? const Tag('已付', fg: cGood, bg: cGoodTint)
                                    : const Tag('未付', fg: cWarn, bg: cWarnTint),
                              ),
                            ),
                    ),
                  ]),
                ),
              );
            }),
        ]),
      ),
      const SizedBox(height: 12),
      Card2(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('實際下單價格（含代購費）',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: TextField(
                controller: orderAmount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  hintText: line == null
                      ? '只填一個總數'
                      : '目前 ${line.currency} ${fmt(line.minor)}（${line.actual ? '實際' : '預估'}）',
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 100,
              child: PickField(
                value: orderCurrency,
                options: store.rates.keys.toList(),
                onChanged: (v) => orderCurrency = v,
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () {
                final minor = parseCents(orderAmount.text);
                if (minor == null) return;
                final rate = store.rates[orderCurrency] ?? 1;
                if (line == null) {
                  g.costs.add(CostLine(
                      id: store.newId(),
                      stage: '下單',
                      name: '下單價格',
                      minor: minor,
                      currency: orderCurrency,
                      rate: rate,
                      actual: true,
                      date: today()));
                } else {
                  if (!line.actual) line.estHkd = line.hkd;
                  line
                    ..minor = minor
                    ..currency = orderCurrency
                    ..rate = rate
                    ..actual = true
                    ..date = today();
                }
                orderAmount.clear();
                _save();
                _say('已記下實際下單價格');
              },
              child: const Text('記下'),
            ),
          ]),
          const SizedBox(height: 6),
          const Text('會自動記入記帳。其他費用到「成本」那一頁加。',
              style: TextStyle(fontSize: 12, color: cSub)),
        ]),
      ),
      const SizedBox(height: 12),
      Row(children: [
        _tile('總成本 ›', 'HK\$ ${fmt(g.totalCost)}',
            sub: '實際 ${g.actualCount} 項 · 預估 ${g.estCount} 項',
            onTap: () => setState(() => view = '成本')),
        const SizedBox(width: 8),
        _tile('每位成本', 'HK\$ ${costs.isEmpty ? '0' : fmt(costs.first)}'),
      ]),
      const SizedBox(height: 16),
      if (!g.steps.containsKey('下單'))
        _big('已下單', () {
          g.steps['下單'] = today();
          _save();
        })
      else if (!g.steps.containsKey('到貨'))
        _big('已到貨', _arrive)
      else
        const Text('已下單、已到貨。點上面的「到貨」處理每位車員的郵寄方式。',
            style: TextStyle(fontSize: 13, color: cSub)),
    ];
  }

  // ---------- 到貨後：逐個車員 ----------

  List<Widget> _stageView(String stage) {
    if (!g.steps.containsKey('到貨')) {
      return [
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Text('到貨之後才決定郵寄方式。到貨後這裡會列出每位車員，逐個補郵費、打包、寄出。',
              style: TextStyle(fontSize: 14, color: cSub)),
        ),
        _big('已到貨', _arrive),
      ];
    }
    final sold = g.slots.where((s) => s.sold).toList();
    // 還沒做這一步的車員排在前面。
    bool doneHere(Slot s) => stage == '到貨' ? _paidOk(s) : s.sent;
    final shown = [...sold.where((s) => !doneHere(s)), ...sold.where(doneHere)];
    final selfN = g.slots.where((s) => s.self).length;
    return [
      if (stage == '到貨')
      Row(children: [
        Expanded(
          child: FilledButton(onPressed: () => _copy('arrive'), child: const Text('複製到貨通知')),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton(
            onPressed: () => _cost(_line('國際運費'), name: '國際運費', stage: '運回來'),
            child: const Text('填實際運費'),
          ),
        ),
      ]),
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          switch (stage) {
            '到貨' => '逐個車員選郵寄方式和補郵費，補了就標為已補。',
            _ => '誰補了郵費就先打包、寄出誰，不用等全部人。做一個按一個。',
          },
          style: const TextStyle(fontSize: 13, color: cSub),
        ),
      ),
      if (shown.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Text('還沒有車員。到「下單」那一步點位來填車員。', style: TextStyle(color: cSub)),
        ),
      for (final s in shown)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Card2(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(children: [
              InkWell(
                onTap: () => _slot(s),
                child: Row(children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(
                            text: s.buyer,
                            style:
                                const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                        TextSpan(
                            text: '  ${s.member} 位 · ${s.source}',
                            style: const TextStyle(fontSize: 12, color: cSub)),
                        if (carsOf(s.buyer) > 1)
                          TextSpan(
                              text: '  也在另外 ${carsOf(s.buyer) - 1} 台車',
                              style: const TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.w700, color: cNavy)),
                      ]),
                    ),
                  ),
                  Text(
                    '${s.ship}${s.ship == '順豐' ? ' · 到付' : (s.postIn > 0 ? ' · \$${fmt(s.postIn)}' : ' · 免郵費')} ›',
                    style: const TextStyle(fontSize: 12, color: cAccent),
                  ),
                ]),
              ),
              const SizedBox(height: 8),
              _stageBody(s, stage),
            ]),
          ),
        ),
      const SizedBox(height: 12),
      if (stage == '到貨')
        _big('下一步：打包寄出', () => setState(() => view = '寄出')),
      if (selfN > 0)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('自留的 $selfN 個位已自動加入庫存。',
              style: const TextStyle(fontSize: 12, color: cSub)),
        ),
      if (g.steps.containsKey('寄出')) ...[
        const SizedBox(height: 8),
        OutlinedButton(onPressed: () => _copy('sent'), child: const Text('複製寄出通知')),
      ],
    ];
  }

  // ---------- 成本清單 ----------

  List<Widget> _costView(List<int> costs) {
    final over = [
      for (final c in g.costs)
        if (c.actual && c.estHkd != null && c.hkd > c.estHkd!) c,
    ];
    return [
      for (final c in over)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration:
                BoxDecoration(color: cWarnTint, borderRadius: BorderRadius.circular(12)),
            child: Text(
              '${c.name}比預估高 HK\$ ${fmt(c.hkd - c.estHkd!)}（預估 ${fmt(c.estHkd!)} → 實際 ${fmt(c.hkd)}），差價已重新計算。',
              style: const TextStyle(fontSize: 13, color: cWarn, fontWeight: FontWeight.w500),
            ),
          ),
        ),
      if (g.costs.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text('還沒有成本。先加預估，之後逐項改成實際。', style: TextStyle(color: cSub)),
        ),
      for (final st in kCostStages)
        if (g.costs.any((c) => c.stage == st)) ...[
          FieldLabel(st),
          for (final c in g.costs.where((c) => c.stage == st))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Card2(
                onTap: () => _cost(c),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.name,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                      if (c.currency != 'HKD' || (c.actual && c.estHkd != null))
                        Text(
                          [
                            if (c.currency != 'HKD') '${c.currency} ${fmt(c.minor)}',
                            if (c.actual && c.estHkd != null) '預估 \$${fmt(c.estHkd!)}',
                          ].join(' · '),
                          style: const TextStyle(fontSize: 12, color: cSub),
                        ),
                    ]),
                  ),
                  c.actual
                      ? const Tag('實際', fg: cGood, bg: cGoodTint)
                      : const Tag('預估', fg: cSub, bg: Colors.white, dashed: true),
                  const SizedBox(width: 8),
                  Text('HK\$ ${fmt(c.hkd)}',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
        ],
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: () => _cost(null),
          icon: const Icon(Icons.add),
          label: const Text('加一項成本'),
        ),
      ),
      const SizedBox(height: 8),
      const Text('郵費差價和包材不入每位成本，另開「郵包」一格計算，結算時再和車位差價合計。',
          style: TextStyle(fontSize: 12, color: cSub)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final costs = g.slotCosts();
    final body = switch (view) {
      '開團' => _openView(costs),
      '下單' => _orderView(costs),
      '到貨' || '打包' || '寄出' => _stageView(view),
      _ => _costView(costs),
    };
    String signed(int c) => '${c >= 0 ? '+' : '−'}HK\$ ${fmt(c.abs())}';
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          if (g.image != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(base64Decode(g.image!),
                  width: 36, height: 36, fit: BoxFit.cover, gaplessPlayback: true),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(child: Text(g.name, overflow: TextOverflow.ellipsis)),
        ]),
        actions: [
          IconButton(
            tooltip: '編輯文案模板',
            icon: const Icon(Icons.edit_note),
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => TemplatesPage(sample: g))),
          ),
          IconButton(
            tooltip: '刪除這台車',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              if (await confirm(context, '刪除這台車？', '「${g.name}」和它的帳會被刪除，已入庫存的周邊會保留。',
                  ok: '刪除')) {
                store.deleteGroup(g);
                if (context.mounted) Navigator.pop(context);
              }
            },
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        // 截團快到或已過還沒下單，每一頁頂部都提醒；有備註也一直顯示。
        if (deadlineText(g) case final t?)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Tag(t, fg: cWarn, bg: cWarnTint),
          ),
        if (g.note.trim().isNotEmpty && view != '開團')
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('備註：${g.note.trim()}',
                style: const TextStyle(fontSize: 13, color: cInk)),
          ),
        _stepper(),
        const SizedBox(height: 6),
        if (view == '成本')
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('成本清單（點上面任何一步返回）',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          ),
        ...body,
      ]),
      // 底部深藍的結算條：車位差價、郵包、合計利潤。
      bottomNavigationBar: SafeArea(
        child: Container(
          color: cNavy,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: DefaultTextStyle(
            style: const TextStyle(color: Colors.white),
            child: Row(children: [
              for (final e in {
                '車位差價': signed(g.margin),
                '郵包': signed(g.postNet),
                '合計利潤': signed(g.margin + g.postNet),
              }.entries)
                Expanded(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(e.key, style: const TextStyle(fontSize: 12)),
                    FittedBox(
                      child: Text(e.value,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                  ]),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
