import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/app.dart';
import 'package:friendify/screens/call_connecting_screen.dart';
import 'package:friendify/screens/voice_call_screen.dart';
import 'package:friendify/services/call_manager.dart';

/// Friendify may show over the lock screen only while a call screen is up.
void main() {
  testWidgets('follows the call screens and nothing else', (t) async {
    const channel = MethodChannel('friendify/native_call_bridge');
    final sent = <bool>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      if (call.method == 'setCallOverLockScreen') {
        sent.add((call.arguments as Map)['enabled'] as bool);
      }
      return true;
    });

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
    final calls = CallManager.instance;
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

    // Another page on top of the call, such as the rating.
    nav.currentState!.push(page('/rate'));
    await t.pumpAndSettle();
    nav.currentState!.pop();
    await t.pumpAndSettle();
    expect(sent, [true]);
    expect(calls.callScreenShowing, isTrue);

    // Leaving the call screen brings the lock screen back.
    nav.currentState!.pop();
    await t.pumpAndSettle();
    expect(sent, [true, false]);
    expect(calls.callScreenShowing, isFalse);

    // Removed rather than popped.
    final again = page(CallConnectingScreen.routeName);
    nav.currentState!.push(again);
    nav.currentState!.push(page('/other'));
    await t.pumpAndSettle();
    nav.currentState!.removeRoute(again);
    await t.pumpAndSettle();
    expect(sent.last, isFalse);
  });
}
