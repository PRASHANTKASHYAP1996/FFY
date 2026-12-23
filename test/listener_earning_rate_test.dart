import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/shared/earnings_hold.dart';

void main() {
  test('listener earns 60% of the caller price at every level', () {
    expect(listenerEarningPerMinute(5), 3);
    expect(listenerEarningPerMinute(10), 6);
    expect(listenerEarningPerMinute(20), 12);
    expect(listenerEarningPerMinute(50), 30);
    expect(listenerEarningPerMinute(100), 60);
  });
}
