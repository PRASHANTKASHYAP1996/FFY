import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/app.dart';
import 'package:friendify/screens/call_connecting_screen.dart';
import 'package:friendify/screens/voice_call_screen.dart';
import 'package:friendify/services/call_manager.dart';
import 'package:friendify/services/call_session_manager.dart';

class _FakeSession extends CallSessionManager {
  _FakeSession() : super.forTesting();

  bool live = true;
  String callId = 'call_1';

  @override
  String get currentCallId => callId;

  @override
  bool get active => live;

  void end() {
    live = false;
    notifyListeners();
  }
}

/// Friendify may show over the lock screen only while a call screen is the
/// page on top and the call is still going.
void main() {
  testWidgets('follows the call screens and nothing else', (t) async {
    const channel = MethodChannel('friendify/native_call_bridge');
    final sent = <bool>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      if (call.method == 'setCallOverLockScreen') {
        sent.add((call.arguments as Map)['enabled'] as bool);
      }
      return call.method == 'consumePendingNativeCallActions' ? null : true;
    });

    final session = _FakeSession();
    CallSessionManager.instance = session;
    final calls = CallManager.instance;
    await calls.startNativeCallBridge();

    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(MaterialApp(
      navigatorKey: nav,
      navigatorObservers: [FriendifyRouteObserver()],
      home: const Text('Home'),
    ));
    Route<void> page(String name) => MaterialPageRoute<void>(
          settings: RouteSettings(name: name),
          builder: (_) => Text(name),
        );
    expect(sent, isEmpty, reason: 'starting up must not touch the lock screen');

    // Answered: the connecting screen, then the live call takes its place.
    final connecting = page(CallConnectingScreen.routeName);
    nav.currentState!.push(connecting);
    await t.pumpAndSettle();
    expect(sent, [true]);

    nav.currentState!.replace(
      oldRoute: connecting,
      newRoute: page(VoiceCallScreen.routeName),
    );
    await t.pumpAndSettle();
    expect(sent, [true], reason: 'no gap while the screens swap');

    // A box over the call, such as "End this call?", is still the call.
    showDialog<void>(
      context: nav.currentContext!,
      builder: (_) => const Text('End this call?'),
    );
    await t.pumpAndSettle();
    nav.currentState!.pop();
    await t.pumpAndSettle();
    expect(sent, [true]);

    // Another page on top, such as a chat, must stay behind the lock screen.
    nav.currentState!.push(page('/chat'));
    await t.pumpAndSettle();
    expect(sent, [true, false]);
    nav.currentState!.pop();
    await t.pumpAndSettle();
    expect(sent, [true, false, true]);
    expect(calls.callScreenShowing, isTrue);

    // The call ends: the lock screen is back before anything else opens.
    session.end();
    await t.pumpAndSettle();
    expect(sent.last, isFalse);
    expect(calls.callScreenShowing, isFalse);
    final count = sent.length;
    expect(calls.voicePageOf('call_1'), isNotNull);
    nav.currentState!.push(page('/rate'));
    await t.pumpAndSettle();
    // The next call must open its own page, never this finished one.
    session.callId = 'call_2';
    expect(calls.voicePageOf('call_2'), isNull);
    nav.currentState!.pop();
    nav.currentState!.pop();
    await t.pumpAndSettle();
    expect(sent.length, count, reason: 'nothing left to change');

    // Removed rather than popped.
    final again = page(CallConnectingScreen.routeName);
    nav.currentState!.push(again);
    await t.pumpAndSettle();
    expect(sent.last, isTrue);
    nav.currentState!.removeRoute(again);
    await t.pumpAndSettle();
    expect(sent.last, isFalse);
  });

  test('the joined report is retried quickly at first, then every 15 s', () {
    expect(
      [
        for (var i = 0; i < 6; i++)
          CallSessionManager.joinedRetryDelay(i).inSeconds
      ],
      [1, 2, 4, 8, 15, 15],
    );
  });
}
