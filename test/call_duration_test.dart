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

  test('until the server has the end, the time on the call screen counts', () {
    final start = DateTime(2026, 12, 28, 0, 19, 30);
    final open = <String, dynamic>{'startedAt': Timestamp.fromDate(start)};
    expect(talkSecondsFromCall(open, untilEnded: 6), 6);
    expect(
      talkSecondsFromCall({
        ...open,
        'endedAt': Timestamp.fromDate(start.add(const Duration(seconds: 29))),
      }, untilEnded: 6),
      29,
      reason: 'the server\'s time wins once it is there',
    );
  });
}
