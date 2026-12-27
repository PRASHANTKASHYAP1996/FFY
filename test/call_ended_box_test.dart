import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/widgets/call_ended_box.dart';

const _start = 1000000;

Map<String, dynamic> _call({Map<String, dynamic> more = const {}}) => {
      'startedAt': DateTime.fromMillisecondsSinceEpoch(_start),
      'endedAt': DateTime.fromMillisecondsSinceEpoch(_start + 68400),
      'speakerRate': 5,
      'settled': false,
      ...more,
    };

final _paid = _call(more: {
  'settled': true,
  'billedMinutes': 1,
  'speakerCharge': 5,
  'listenerPayout': 3,
});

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

  Future<void> open(
    WidgetTester t, {
    required Map<String, dynamic> call,
    Stream<Map<String, dynamic>>? updates,
    bool iAmCaller = true,
    bool answered = true,
    VoidCallback? onDone,
  }) async {
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Poppins'),
      navigatorKey: nav,
      home: const Scaffold(),
    ));
    showModalBottomSheet<void>(
      context: nav.currentContext!,
      isDismissible: false,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => CallEndedBox(
        call: call,
        updates: updates,
        iAmCaller: iAmCaller,
        answered: answered,
        otherName: 'Prashnt Kshyp',
        reason: 'Connection lost',
        onDone: onDone ?? () {},
      ),
    );
    await t.pump();
    await t.pump(const Duration(seconds: 1));
  }

  for (final caller in [true, false]) {
    testWidgets(
        '${caller ? 'caller' : 'listener'}: no amount is shown until the '
        'server has worked it out', (t) async {
      final updates = StreamController<Map<String, dynamic>>();
      addTearDown(updates.close);
      await open(t, call: _call(), updates: updates.stream, iAmCaller: caller);
      expect(find.text('Adding up…'), findsOneWidget);
      expect(find.textContaining('₹0'), findsNothing);
      expect(find.text('1m 8s'), findsOneWidget);

      updates.add(_call());
      await t.pump();
      expect(find.text('Adding up…'), findsOneWidget);

      updates.add(_paid);
      await t.pump();
      await t.pump();
      expect(find.text(caller ? 'Charged: ₹5' : 'Earned: ₹3'), findsOneWidget);
      expect(find.text('Adding up…'), findsNothing);
    });
  }

  testWidgets('an amount that never comes points to the Wallet', (t) async {
    await open(t, call: _call(), updates: const Stream.empty());
    await t.pump(CallEndedBox.amountWait);
    expect(find.text('See your Wallet'), findsOneWidget);
    expect(find.textContaining('₹0'), findsNothing);
  });

  testWidgets('ending at 0:57 stays 57 seconds and free', (t) async {
    await open(
      t,
      call: _call(more: {
        'endedAt': DateTime.fromMillisecondsSinceEpoch(_start + 62400),
        'endDelayCreditMs': 5000,
        'settled': true,
        'billedMinutes': 0,
        'speakerCharge': 0,
      }),
    );
    expect(find.text('57s'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    expect(find.text('Charged: ₹0'), findsOneWidget);
  });

  const phones = <String, Size>{
    'S24': Size(384, 832),
    'small phone': Size(360, 640),
    'very small phone': Size(320, 568),
  };
  for (final phone in phones.entries) {
    for (final scale in <double>[1, 1.4]) {
      for (final answered in [true, false]) {
        testWidgets(
            'the button always shows: ${phone.key}, text x$scale, '
            '${answered ? 'call ended' : 'not completed'}', (t) async {
          t.view.devicePixelRatio = 1;
          t.view.physicalSize = phone.value;
          t.view.padding = const FakeViewPadding(top: 30, bottom: 48);
          t.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(t.view.reset);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);

          var done = 0;
          await open(t, call: _paid, answered: answered, onDone: () => done++);
          expect(t.takeException(), isNull);
          final button = find.byType(FilledButton);
          expect(t.getRect(button).bottom,
              lessThanOrEqualTo(phone.value.height - 48));
          await t.tap(find.text(answered ? 'Continue to Rating' : 'Done'));
          expect(done, 1);
        });
      }
    }
  }
}
