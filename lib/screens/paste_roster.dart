import 'dart:async';

import 'package:flutter/material.dart';

import '../auto_seat.dart';
import '../main.dart';
import '../ui.dart';

/// 貼上名單自動分車（整頁，不用彈出框，iPhone 鍵盤比較穩定）。先預覽，按確認才分。
/// 返回分好的結果；取消返回 null。
class PasteRosterPage extends StatefulWidget {
  const PasteRosterPage(this.groupId, {super.key});
  final String groupId;
  @override
  State<PasteRosterPage> createState() => _PasteRosterPageState();
}

class _PasteRosterPageState extends State<PasteRosterPage> {
  final text = TextEditingController();
  Timer? _wait;
  SeatPlan? plan;

  @override
  void initState() {
    super.initState();
    text.addListener(_changed);
  }

  /// 打字時不要每個字都重畫：中文輸入法選字中不更新，停手 0.3 秒才更新預覽。
  void _changed() {
    if (text.value.composing.isValid) return;
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      final g = store.groupOf(widget.groupId);
      if (g == null) return;
      setState(() => plan = text.text.trim().isEmpty ? null : previewSeats(store, g, text.text));
    });
  }

  @override
  void dispose() {
    _wait?.cancel();
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = plan;
    return Scaffold(
      appBar: AppBar(title: const Text('貼上名單自動分車')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          const Text(
              '每行一個人：名字、想要的號碼，例如「小美 146」= 要 1、4、6 號。\n'
              '可以加電話號碼；沒有名字只寫電話的，電話就是名字，例如「5941 1467 16」。\n'
              '寫「paid」= 已付款。\n'
              '號碼 = 成員：1 Sungho、2 Riwoo、3 Jaehyun、4 Taesan、5 Leehan、6 Woonhak。\n'
              '按名單先後先到先得，先填滿第 1 車，那個號碼滿了就放下一車，不夠就自動開新車。',
              style: TextStyle(fontSize: 12, color: cSub)),
          const SizedBox(height: 8),
          TextField(
            controller: text,
            minLines: 6,
            maxLines: 14,
            keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(
                hintText: '點這裡貼上名單\n\n小美 146 paid\n5941 1467 16\n阿欣 91234567 23'),
          ),
          const SizedBox(height: 8),
          if (p != null) ...[
            if (p.results.isNotEmpty)
              Text(
                '分 ${p.results.length} 個位${p.newCars > 0 ? '，會新開 ${p.newCars} 台車' : ''}',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            const SizedBox(height: 4),
            for (final r in p.results)
              Text(
                '${r.buyer}${r.phone.isEmpty || r.phone == r.buyer ? '' : '（${r.phone}）'}'
                ' → 第 ${r.car} 車 ${r.member}${r.paid ? ' · 已付' : ''}${r.newCar ? '（新開）' : ''}',
                style: TextStyle(fontSize: 13, color: r.newCar ? cNavy : cInk),
              ),
            for (final x in p.problems)
              Text(x, style: const TextStyle(fontSize: 13, color: cWarn)),
          ],
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: p == null || p.results.isEmpty
                ? null
                : () {
                    final g = store.groupOf(widget.groupId);
                    if (g == null) return;
                    Navigator.pop(context, applySeats(store, g, text.text));
                  },
            child: Text(p == null || p.results.isEmpty ? '貼上名單後會先預覽' : '照這樣分車'),
          ),
        ],
      ),
    );
  }
}
