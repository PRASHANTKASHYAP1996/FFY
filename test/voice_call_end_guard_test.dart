import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/screens/voice_call_screen.dart';

void main() {
  test('End call ignores taps for 1 second, then works', () {
    final opened = DateTime(2026, 1, 1, 10, 0, 0);
    final allowedAt = opened.add(VoiceCallScreen.endTapGuard);
    expect(VoiceCallScreen.endTapGuard, const Duration(seconds: 1));
    expect(
      VoiceCallScreen.endTapAllowed(
          opened.add(const Duration(milliseconds: 400)), allowedAt),
      isFalse,
    );
    expect(VoiceCallScreen.endTapAllowed(allowedAt, allowedAt), isTrue);
    expect(
      VoiceCallScreen.endTapAllowed(
          opened.add(const Duration(seconds: 6)), allowedAt),
      isTrue,
    );
  });
}
