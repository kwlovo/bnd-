import 'package:flutter_test/flutter_test.dart';
import 'package:merch_app/auto_seat.dart';

void main() {
  test('只有電話：電話就是名字（截圖裡的例子）', () {
    final (c, bad) = parseRoster('wms_aaa 36 paid\n5941 1467 16\n5592 6597 6 paid\n6123 4561 2');
    String show(Claim x) => '${x.buyer}|${x.n}|${x.phone}|${x.paid ? '付' : ''}';
    expect(c.map(show).toList(), [
      'wms_aaa|3||付', 'wms_aaa|6||付',
      '59411467|1|59411467|', '59411467|6|59411467|',
      '55926597|6|55926597|付',
      '61234561|2|61234561|',
    ]);
    expect(bad, isEmpty);
  });
}
