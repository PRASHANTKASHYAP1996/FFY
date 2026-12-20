import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/shared/chat_navigation_guards.dart';

void main() {
  test('a replacing chat screen stays "open" after the old one closes', () {
    final t = ActiveChatSessionTracker.instance;
    t.markVisible('a_b'); // old screen
    t.markVisible('a_b'); // new screen replaces it
    t.clearVisible('a_b'); // old screen closes late
    expect(t.isActive('a_b'), isTrue);
    t.clearVisible('a_b');
    expect(t.isActive('a_b'), isFalse);
  });
}
