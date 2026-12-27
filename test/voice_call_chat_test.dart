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

  String callId = '';
  final List<String> ended = <String>[];
  bool noInternet = false;
  bool answered = false;
  int left = 0;

  @override
  bool get offline => noInternet;
  @override
  int get reconnectRemaining => left;

  @override
  bool get active => live;
  @override
  bool get iAmCaller => true;
  @override
  String get currentCallId => live ? callId : '';
  @override
  Future<void> endCall({required String reason}) async => ended.add(reason);
  @override
  bool get joined => isJoined;
  @override
  int get seconds => time;
  @override
  CallState get state => callState;
  @override
  Map<String, dynamic> get call => live
      ? {
          if (answered) 'status': 'accepted',
          'callerId': 'me',
          'calleeId': 'pk',
          'callerName': 'Ladki Hu',
          'calleeName': callId == 'c2' ? 'Second' : 'Prashnt Kshyp',
        }
      : {};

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
    for (final text in ['Prashnt Kshyp', '02:14', 'Call ended']) {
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

  Future<List<String>> openCall(
    WidgetTester t,
    _FakeSession session,
    GlobalKey<NavigatorState> nav, {
    Object? failure,
  }) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    CallSessionManager.instance = session;
    final sent = <String>[];
    await t.pumpWidget(MaterialApp(
      navigatorKey: nav,
      theme: ThemeData(fontFamily: 'Poppins'),
      home: const Text('Home'),
    ));
    nav.currentState!.push(MaterialPageRoute<void>(
      builder: (_) => VoiceCallScreen(
        reportAndBlock: ({
          required String userId,
          required String callId,
          required String reason,
        }) async {
          if (failure != null) throw failure;
          sent.add('$userId $callId $reason');
        },
      ),
    ));
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    return sent;
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('Report & block ends the call', (t) async {
    final session = _FakeSession()..callId = 'c1';
    final sent = await openCall(t, session, GlobalKey<NavigatorState>());
    await t.tap(find.byTooltip('Report / Block'));
    await settle(t);
    expect(session.ended, isEmpty, reason: 'nothing happens before a reason');
    await t.tap(find.text('Threats / Violence'));
    await settle(t);
    expect(sent, ['pk c1 Threats / Violence']);
    expect(session.ended, ['user_end']);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('a report that failed keeps the call, to try again', (t) async {
    final session = _FakeSession()..callId = 'c1';
    await openCall(t, session, GlobalKey<NavigatorState>(),
        failure: StateError('offline'));
    await t.tap(find.byTooltip('Report / Block'));
    await settle(t);
    await t.tap(find.text('Threats / Violence'));
    await settle(t);
    expect(session.ended, isEmpty);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('a report still goes out after the other person hung up',
      (t) async {
    final session = _FakeSession()..callId = 'c1';
    final nav = GlobalKey<NavigatorState>();
    final sent = await openCall(t, session, nav);
    await t.tap(find.byTooltip('Report / Block'));
    await settle(t);

    session.change(() => session.live = false);
    await settle(t);
    expect(find.byType(BottomSheet), findsNWidgets(2),
        reason: 'the end-of-call box opens over the reason list');
    nav.currentState!.pop();
    await settle(t);
    expect(find.byType(VoiceCallScreen, skipOffstage: false), findsNothing);

    await t.tap(find.text('Threats / Violence'));
    await settle(t);
    expect(sent, ['pk c1 Threats / Violence']);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('a finished call keeps its own name when a new call starts',
      (t) async {
    final session = _FakeSession()..callId = 'c1';
    await openCall(t, session, GlobalKey<NavigatorState>());
    session.change(() => session.live = false);
    await settle(t);
    session.change(() {
      session.live = true;
      session.callId = 'c2';
    });
    await settle(t);
    expect(find.text('Second'), findsNothing);
    expect(find.text('Prashnt Kshyp'), findsWidgets);
    await t.pump(const Duration(seconds: 25));
  });

  testWidgets('without internet the call screen says so, and keeps the time',
      (t) async {
    final session = _FakeSession()..callId = 'c1';
    await openCall(t, session, GlobalKey<NavigatorState>());
    session.change(() {
      session.noInternet = true;
      session.answered = true;
    });
    await t.pump();
    expect(find.text('No internet, reconnecting…'), findsOneWidget);
    expect(find.text('Connected'), findsNothing);
    session.change(() => session.left = 7);
    await t.pump();
    expect(find.text('No internet, 7s left'), findsOneWidget);
    session.change(() => session.noInternet = false);
    await t.pump();
    expect(find.text('Reconnecting, 7s left'), findsOneWidget);

    session.change(() => session.live = false);
    await settle(t);
    expect(find.text('2m 14s'), findsOneWidget,
        reason: 'the box shows the time of the call screen');
    await t.pump(const Duration(seconds: 25));
  });

  test('blocking someone else leaves the call alone', () async {
    final session = _FakeSession()..callId = 'c1';
    await session.endCallWith('stranger');
    expect(session.ended, isEmpty);
    await session.endCallWith('pk');
    expect(session.ended, ['user_end']);
  });
}
