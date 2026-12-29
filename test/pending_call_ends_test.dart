import 'dart:async';
import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/services/call_session_manager.dart';
import 'package:friendify/services/pending_call_ends.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const key = 'pending_call_ends_v1';
  late List<PendingCallEnd> sent;
  late Object? failure;
  late String uid;

  PendingCallEnds make() => PendingCallEnds.forTesting(
        send: (end) async {
          sent.add(end);
          if (failure != null) throw failure!;
        },
        currentUid: () => uid,
      );

  Future<List<dynamic>> saved() async => jsonDecode(
        (await SharedPreferences.getInstance()).getString(key) ?? '[]',
      ) as List<dynamic>;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    sent = <PendingCallEnd>[];
    failure = null;
    uid = 'me';
  });

  test('an end the server took is not kept', () async {
    final ends = make();
    expect(await ends.end(callId: 'c1', seconds: 57, reason: 'user_end'), true);
    expect(sent.single.seconds, 57);
    expect(await ends.isPending('c1'), false);
    expect(await saved(), isEmpty);
  });

  testWidgets('a failed end is sent again until the server has it', (t) async {
    failure = StateError('offline');
    final ends = make();
    expect(
        await ends.end(callId: 'c1', seconds: 57, reason: 'user_end'), false);
    expect(await ends.isPending('c1'), true);

    await t.pump(const Duration(seconds: 2));
    expect(sent.length, 2, reason: 'first retry after 2 s');
    await t.pump(const Duration(seconds: 2));
    expect(sent.length, 3, reason: 'and every 2 s while it is fresh');

    failure = null;
    await t.pump(const Duration(seconds: 2));
    expect(sent.length, 4);
    expect(sent.every((end) => end.seconds == 57), true,
        reason: 'the time when End was pressed, not the retry time');
    expect(await ends.isPending('c1'), false);

    await t.pump(const Duration(minutes: 5));
    expect(sent.length, 4, reason: 'nothing left to send');
  });

  test('an end survives closing the app, and only its owner sends it',
      () async {
    await make().remember(callId: 'c1', seconds: 75, reason: 'user_end');
    expect((await saved()).length, 1);

    uid = 'someone else';
    final otherUser = make();
    await otherUser.retryNow();
    expect(sent, isEmpty);

    uid = 'me';
    await make().retryNow();
    expect(sent.single.callId, 'c1');
    expect(sent.single.seconds, 75);
    expect(await saved(), isEmpty);
  });

  test('pressing End again keeps the first time', () async {
    final ends = make();
    await ends.remember(callId: 'c1', seconds: 57, reason: 'user_end');
    await ends.end(callId: 'c1', seconds: 66, reason: 'user_end');
    expect(sent.single.seconds, 57);
  });

  testWidgets('a request that hangs does not hold up the screen or the next',
      (t) async {
    final requests = <Completer<void>>[];
    final ends = PendingCallEnds.forTesting(
      send: (_) {
        requests.add(Completer<void>());
        return requests.last.future;
      },
      currentUid: () => uid,
    );
    bool? done;
    unawaited(ends
        .end(callId: 'c1', seconds: 57, reason: 'user_end')
        .then((value) => done = value));
    await t.pump(const Duration(seconds: 5));
    expect(done, isNull);
    expect(requests.length, 1);
    await t.pump(const Duration(seconds: 1));
    expect(done, false);
    await t.pump(const Duration(seconds: 2));
    expect(requests.length, 2, reason: 'a new try, 8 s after the first');
    requests.last.complete();
    await t.pump();
    await t.pump();
    expect(await ends.isPending('c1'), false);
    await t.pump(const Duration(minutes: 1));
    expect(requests.length, 2);
  });

  testWidgets('a slow answer still counts', (t) async {
    final slow = Completer<void>();
    var calls = 0;
    final ends = PendingCallEnds.forTesting(
      send: (_) {
        calls++;
        return slow.future;
      },
      currentUid: () => uid,
    );
    unawaited(ends.end(callId: 'c1', seconds: 57, reason: 'user_end'));
    await t.pump(const Duration(seconds: 7));
    slow.complete();
    await t.pump();
    await t.pump();
    expect(await ends.isPending('c1'), false);
    await t.pump(const Duration(minutes: 1));
    expect(calls, 1);
  });

  test('a call the server does not know is dropped, a refused app is not',
      () async {
    final ends = make();
    failure = FirebaseFunctionsException(code: 'not-found', message: '');
    await ends.end(callId: 'gone', seconds: 1, reason: '');
    expect(await ends.isPending('gone'), false);
  });

  testWidgets('a refused App Check is tried again', (t) async {
    final ends = make();
    failure =
        FirebaseFunctionsException(code: 'failed-precondition', message: '');
    await ends.end(callId: 'c1', seconds: 1, reason: '');
    expect(await ends.isPending('c1'), true);
    failure = null;
    await t.pump(const Duration(seconds: 2));
    expect(await ends.isPending('c1'), false);
  });

  group('the "other person left" countdown', () {
    testWidgets('goes on when only my own network or the call record changes',
        (t) async {
      final session = CallSessionManager.forTesting()..startForTesting();
      session.onOtherPersonLeft(7, 0);
      expect(session.reconnectRemaining, 15);
      await t.pump(const Duration(seconds: 5));
      expect(session.reconnectRemaining, 10);

      session.onAcceptedCallRecord();
      session.onOwnConnectionBack(0);
      expect(session.reconnectRemaining, 10);
      expect(session.state, CallState.reconnecting);
      await t.pump(const Duration(seconds: 5));
      expect(session.reconnectRemaining, 5);
      await t.pump(const Duration(seconds: 6));
      expect(session.reconnectRemaining, 0, reason: 'it ends the call');
    });
  });

  group('without internet on this phone', () {
    testWidgets('it waits 20 s, counts down 15 s and ends', (t) async {
      final session = CallSessionManager.forTesting()..startForTesting();
      session.onOwnConnectionLost(0);
      expect(session.offline, true);
      expect(session.state, CallState.reconnecting);
      expect(session.reconnectRemaining, 0);

      await t.pump(const Duration(seconds: 19));
      session.onAcceptedCallRecord();
      expect(session.state, CallState.reconnecting);
      expect(session.reconnectRemaining, 0, reason: 'it may still come back');
      await t.pump(const Duration(seconds: 1));
      expect(session.reconnectRemaining, 15);
      await t.pump(const Duration(seconds: 8));
      expect(session.reconnectRemaining, 7);
      await t.pump(const Duration(seconds: 8));
      expect(session.reconnectRemaining, 0);
    });

    testWidgets('the call goes on when it comes back in time', (t) async {
      final session = CallSessionManager.forTesting()..startForTesting();
      session.onOwnConnectionLost(0);
      await t.pump(const Duration(seconds: 10));
      session.onOwnConnectionBack(0);
      expect(session.offline, false);
      expect(session.state, CallState.connected);
      await t.pump(const Duration(minutes: 1));
      expect(session.reconnectRemaining, 0);
      expect(session.state, CallState.connected);

      session.onOwnConnectionLost(0);
      await t.pump(const Duration(seconds: 25));
      expect(session.reconnectRemaining, 10);
      session.onOwnConnectionBack(0);
      expect(session.reconnectRemaining, 0);
      expect(session.state, CallState.connected);
    });
  });

  group('the wait for a lost connection is not talk time', () {
    CallSessionManager talking(int seconds) => CallSessionManager.forTesting()
      ..startForTesting(call: <String, dynamic>{
        'status': 'accepted',
        'startedAt': DateTime.now().subtract(Duration(seconds: seconds)),
      });

    test('this phone is offline', () {
      final session = talking(30)..onOwnConnectionLost(0);
      session.moveStartForTesting(35);
      expect(session.countForTesting(), closeTo(30, 1));
    });

    test('the other phone dropped, noticed 20 s later', () {
      final session = talking(50)..onOtherPersonLeft(7, 0, dropped: true);
      session.moveStartForTesting(15);
      expect(session.countForTesting(), closeTo(30, 1));
    });

    test('the other person really left', () {
      final session = talking(50)..onOtherPersonLeft(7, 0);
      session.moveStartForTesting(15);
      expect(session.countForTesting(), closeTo(50, 1));
    });

    test('the call that goes on counts it all', () {
      final session = talking(30)..onOwnConnectionLost(0);
      session.moveStartForTesting(10);
      session.onOwnConnectionBack(0);
      expect(session.countForTesting(), closeTo(40, 1));
    });

    test('a phone clock that runs behind hides nothing', () async {
      final session = talking(-40);
      expect(session.countForTesting(), 0);
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(session.countForTesting(), 1);
    });
  });

  group('a cancel', () {
    late List<String> asked;

    Future<void> send(String reason, {String? cancelFails}) =>
        PendingCallEnds.sendCancelOrEnd(
          PendingCallEnd(
            uid: 'me',
            callId: 'c1',
            seconds: 0,
            reason: reason,
            savedAtMs: 1,
          ),
          cancel: () async {
            asked.add('cancel');
            if (cancelFails != null) {
              throw FirebaseFunctionsException(
                code: cancelFails,
                message: '',
              );
            }
          },
          endCall: () async => asked.add('end'),
        );

    setUp(() => asked = <String>[]);

    test('stops the ringing on the other phone too', () async {
      await send('caller_cancel');
      expect(asked, ['cancel']);
    });

    test('ends the call when it was just answered', () async {
      await send('caller_cancel', cancelFails: 'failed-precondition');
      expect(asked, ['cancel', 'end']);
    });

    test('is tried again later when the server cannot be reached', () async {
      await expectLater(
        send('caller_cancel', cancelFails: 'unavailable'),
        throwsA(isA<FirebaseFunctionsException>()),
      );
      expect(asked, ['cancel']);
    });

    test('is not used for a normal End', () async {
      await send('user_end');
      expect(asked, ['end']);
    });
  });

  test('the call clock runs once the server has both phones', () {
    bool started(Map<String, dynamic> call) =>
        CallSessionManager.callClockStarted(call);
    expect(
      started({
        'status': 'accepted',
        'billableStartedAtMs': 0,
        'bothJoinedAtMs': 0,
        'calleeJoinedAtMs': 5,
        'startedAt': null,
      }),
      false,
    );
    expect(started({'billableStartedAtMs': 5}), true);
    expect(started({'bothJoinedAtMs': 5}), true);
  });
}
