import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/screens/voice_call_screen.dart';
import 'package:friendify/services/call_session_manager.dart';
import 'package:friendify/widgets/chat_call_bar.dart';

class _FakeSession extends CallSessionManager {
  _FakeSession() : super.forTesting();

  bool live = true;
  bool isJoined = true;
  int time = 134;
  CallState callState = CallState.connected;

  @override
  bool get active => live;
  @override
  bool get joined => isJoined;
  @override
  int get seconds => time;
  @override
  CallState get state => callState;
  @override
  Map<String, dynamic> get call =>
      live ? {'callerName': 'Ladki Hu', 'calleeName': 'Prashnt Kshyp'} : {};

  void change(VoidCallback update) {
    update();
    notifyListeners();
  }
}

void main() {
  // The app's own font: the test font is wider and wraps differently.
  setUpAll(() async {
    final poppins = FontLoader('Poppins');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      final bytes = File('assets/fonts/Poppins-$weight.ttf').readAsBytesSync();
      poppins.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await poppins.load();
  });

  testWidgets('the green bar shows the call time and goes back to the call',
      (t) async {
    final session = _FakeSession();
    var returns = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ChatCallBar(session: session, onReturn: () => returns++),
      ),
    ));
    expect(find.text('On call  02:14'), findsOneWidget);
    session.change(() => session.time = 135);
    await t.pump();
    expect(find.text('On call  02:15'), findsOneWidget);
    session.change(() => session.callState = CallState.reconnecting);
    await t.pump();
    expect(find.text('Reconnecting…'), findsOneWidget);

    await t.tap(find.text('Return to call'));
    await t.tap(find.text('Reconnecting…'));
    expect(returns, 2);
  });

  testWidgets('a call that ends under the chat leaves only the chat',
      (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final session = _FakeSession();
    CallSessionManager.instance = session;
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(MaterialApp(
      navigatorKey: nav,
      theme: ThemeData(fontFamily: 'Poppins'),
      home: const Text('Home'),
    ));
    nav.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const VoiceCallScreen()),
    );
    await t.pump();
    await t.pump(const Duration(seconds: 1));

    // The endless spinner stands for a chat that is always animating.
    nav.currentState!.push(MaterialPageRoute<void>(
      builder: (_) => const Scaffold(
        body: Column(children: [Text('The chat'), CircularProgressIndicator()]),
      ),
    ));
    await t.pump();
    await t.pump(const Duration(seconds: 1));

    session.change(() => session.live = false);
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.byType(BottomSheet), findsOneWidget,
        reason: 'the usual end-of-call box shows over the chat');
    Finder onCallPage(String text) => find.descendant(
          of: find.byType(VoiceCallScreen, skipOffstage: false),
          matching: find.text(text, skipOffstage: false),
          skipOffstage: false,
        );
    for (final text in ['Ladki Hu', '02:14', 'Call ended']) {
      expect(onCallPage(text), findsOneWidget,
          reason: 'the finished call keeps its name and time');
    }

    nav.currentState!.pop();
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.text('The chat'), findsOneWidget, reason: 'the chat stays');
    expect(find.byType(VoiceCallScreen, skipOffstage: false), findsNothing,
        reason: 'the finished call is gone');

    nav.currentState!.pop();
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Home'), findsOneWidget);
  });
}
