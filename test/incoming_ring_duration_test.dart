import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/core/constants/call_timing.dart';
import 'package:friendify/services/call_manager.dart';

void main() {
  const full = CallTiming.incomingRingTimeoutSeconds * 1000;
  const now = 1000000;

  test('unknown expiry keeps the normal ring time', () {
    expect(CallManager.incomingRingDurationMs(expiresAtMs: 0, nowMs: now), full);
  });

  test('a late ring only lasts until the call expires', () {
    expect(
      CallManager.incomingRingDurationMs(expiresAtMs: now + 17000, nowMs: now),
      17000,
    );
  });

  test('an expired call does not ring', () {
    expect(
      CallManager.incomingRingDurationMs(expiresAtMs: now + 1000, nowMs: now),
      0,
    );
    expect(
      CallManager.incomingRingDurationMs(expiresAtMs: now - 5000, nowMs: now),
      0,
    );
  });

  test('never rings longer than the normal ring time', () {
    expect(
      CallManager.incomingRingDurationMs(expiresAtMs: now + 999999, nowMs: now),
      full,
    );
  });
}
