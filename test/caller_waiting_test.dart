// ignore_for_file: subtype_of_sealed_class, must_be_immutable
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/screens/caller_waiting_screen.dart';
import 'package:friendify/screens/voice_call_screen.dart';
import 'package:friendify/services/call_mic_service.dart';
import 'package:friendify/services/call_session_manager.dart';
import 'package:friendify/services/pending_call_ends.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Snap implements DocumentSnapshot<Map<String, dynamic>> {
  _Snap(this._data);
  final Map<String, dynamic> _data;
  @override
  Map<String, dynamic>? data() => _data;
  @override
  bool get exists => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Ref implements DocumentReference<Map<String, dynamic>> {
  Map<String, dynamic> call = <String, dynamic>{};
  final _changes = StreamController<_Snap>.broadcast();

  void change(Map<String, dynamic> values) {
    call = {...call, ...values};
    _changes.add(_Snap(call));
  }

  @override
  String get id => 'c1';
  @override
  String get path => 'calls/c1';
  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async =>
      _Snap(call);
  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) async* {
    yield _Snap(call);
    yield* _changes.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Session extends CallSessionManager {
  _Session(this.ref) : super.forTesting();
  final _Ref ref;
  bool live = false;

  @override
  bool get active => live;
  @override
  DocumentReference<Map<String, dynamic>>? get callDocRef => live ? ref : null;
  @override
  Map<String, dynamic> get call => live ? ref.call : {};
  @override
  Future<bool> tryRestoreFromCallDoc({
    required DocumentReference<Map<String, dynamic>> callDocRef,
    required bool iAmCaller,
    String initialAgoraToken = '',
    int initialAgoraUid = 0,
    String initialChannelId = '',
  }) async {
    if (ref.call['status'] != 'accepted') return false;
    live = true;
    notifyListeners();
    return true;
  }

  void end() {
    live = false;
    notifyListeners();
  }
}

class _Phone implements CallMicBackend {
  bool running = false;
  @override
  Future<bool> micAllowed() async => true;
  @override
  bool appOnScreen() => true;
  @override
  Future<bool> isRunning() async => running;
  @override
  Future<bool> start() async => running = true;
  @override
  Future<void> stop() async => running = false;
  @override
  Future<void> setOnlyRinging(bool onlyRinging, String cancelCallId) async {}
}

void main() {
  late _Ref ref;
  late _Session session;
  late _Phone phone;
  late List<PendingCallEnd> sent;
  late bool offline;
  Completer<void>? noAnswer;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ref = _Ref()
      ..call = {
        'status': 'ringing',
        'calleeName': 'Asha',
        'speakerRate': 5,
        'createdAtMs': DateTime.now().millisecondsSinceEpoch,
      };
    session = _Session(ref);
    CallSessionManager.instance = session;
  });

  // Made inside the test, so they run on its clock.
  void makeServices() {
    phone = _Phone();
    CallMicService.instance = CallMicService.forTesting(phone);
    sent = <PendingCallEnd>[];
    offline = false;
    PendingCallEnds.instance = PendingCallEnds.forTesting(
      send: (end) async {
        sent.add(end);
        await noAnswer?.future;
        if (offline) throw StateError('offline');
      },
      currentUid: () => 'me',
    );
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  late GlobalKey<NavigatorState> navKey;

  Future<void> open(WidgetTester t) async {
    makeServices();
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 2.8;
    addTearDown(t.view.reset);
    final nav = navKey = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      MaterialApp(navigatorKey: nav, home: const Text('Home')),
    );
    unawaited(nav.currentState!.push(MaterialPageRoute<void>(
      builder: (_) => CallerWaitingScreen(callDocRef: ref),
    )));
    await settle(t);
  }

  testWidgets('a cancel without internet is kept and sent again', (t) async {
    await open(t);
    expect(phone.running, true, reason: 'the microphone is ready for Home');

    offline = true;
    await t.tap(find.text('Cancel call'));
    await settle(t);
    expect(find.text('Home'), findsOneWidget, reason: 'the page has closed');
    expect(phone.running, false);
    expect(await PendingCallEnds.instance.isPending('c1'), true);

    offline = false;
    await t.pump(const Duration(seconds: 2));
    await t.pump();
    expect(await PendingCallEnds.instance.isPending('c1'), false);
    expect(sent.every((end) => end.reason == 'caller_cancel'), true);
  });

  testWidgets('Cancel shows at once that it is working', (t) async {
    await open(t);
    noAnswer = Completer<void>();
    await t.tap(find.text('Cancel call'));
    await t.pump();
    expect(find.text('Cancelling...'), findsOneWidget);
    expect(find.text('Cancel call'), findsNothing);
    expect(find.byIcon(Icons.call_end_rounded), findsNothing);

    noAnswer!.complete();
    noAnswer = null;
    await settle(t);
    expect(find.text('Home'), findsOneWidget);
    expect(sent.length, 1);
  });

  testWidgets('a call that ends before its page opens shows its result',
      (t) async {
    await open(t);
    ref.change({'status': 'accepted'});
    await t.pump();
    expect(session.live, true);

    ref.change({'status': 'ended', 'endedReason': 'user_end'});
    session.end();
    await settle(t);
    expect(find.byType(VoiceCallScreen), findsNothing);
    expect(find.byType(BottomSheet), findsOneWidget);
    await t.tap(find.text('Back'));
    await settle(t);
    expect(find.text('Home'), findsOneWidget);
  });

  // A tapped message banner opens the chat on top of the calling page.
  Future<void> coverWithChat(WidgetTester t) async {
    unawaited(navKey.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Text('Chat page')),
    ));
    await settle(t);
  }

  testWidgets('not answered under another page: only the calling page goes',
      (t) async {
    await open(t);
    await coverWithChat(t);
    ref.change({'status': 'rejected', 'rejectedReason': 'callee_reject'});
    await settle(t);
    await t.tap(find.text('Back'));
    await settle(t);
    expect(find.text('Chat page'), findsOneWidget);
    expect(
      find.byType(CallerWaitingScreen, skipOffstage: false),
      findsNothing,
    );
    navKey.currentState!.pop();
    await settle(t);
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('answered under another page: the call takes the calling page',
      (t) async {
    await open(t);
    await coverWithChat(t);
    ref.change({'status': 'accepted'});
    for (var i = 0; i < 60; i++) {
      await t.pump(const Duration(milliseconds: 60));
      if (find.byType(VoiceCallScreen).evaluate().isNotEmpty) break;
    }
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(VoiceCallScreen), findsOneWidget);
    expect(
      find.byType(CallerWaitingScreen, skipOffstage: false),
      findsNothing,
    );
    expect(find.text('Chat page', skipOffstage: false), findsOneWidget);
    await CallMicService.instance.stopRinging('c1');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('a call page without a call closes by itself', (t) async {
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      MaterialApp(navigatorKey: nav, home: const Text('Home')),
    );
    unawaited(nav.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const VoiceCallScreen()),
    ));
    await settle(t);
    expect(find.byType(VoiceCallScreen), findsNothing);
    expect(find.text('Home'), findsOneWidget);
  });
}
