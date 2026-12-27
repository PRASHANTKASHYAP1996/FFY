import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/shared/call_duration.dart';

void main() {
  test('a short free call shows its real length, not the billing 0', () {
    final start = DateTime(2026, 12, 21, 1, 20, 8);
    expect(
      talkSecondsFromCall({
        'startedAt': Timestamp.fromDate(start),
        'endedAt': Timestamp.fromDate(start.add(const Duration(seconds: 46))),
        'endedSeconds': 0,
      }),
      46,
    );
    expect(
      talkSecondsFromCall({
        'startedAt': Timestamp.fromDate(start),
        'endedAt': Timestamp.fromDate(start.add(const Duration(seconds: 62))),
        'endDelayCreditMs': 5000,
      }),
      57,
      reason: 'the wait for the server is not part of the call',
    );
    expect(talkSecondsFromCall({'endedSeconds': 125}), 125);
    expect(talkSecondsFromCall({}), 0);
  });
}
