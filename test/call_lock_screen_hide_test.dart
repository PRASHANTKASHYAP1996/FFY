import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/services/call_manager.dart';

void main() {
  bool hide(String state, {bool session = false, bool recent = false}) =>
      CallManager.shouldHideCallOverLockScreen(
        state: state,
        sessionActive: session,
        recentlyAccepted: recent,
      );

  test('an answered call keeps showing over the lock screen', () {
    expect(hide('accepted_opening'), isFalse);
    expect(hide('accepting'), isFalse);
    expect(hide('', session: true), isFalse);
    expect(hide('', recent: true), isFalse);
  });

  test('a ring that ended or was declined brings the lock screen back', () {
    expect(hide('ended'), isTrue);
    expect(hide('dismissed'), isTrue);
    expect(hide(''), isTrue);
  });
}
