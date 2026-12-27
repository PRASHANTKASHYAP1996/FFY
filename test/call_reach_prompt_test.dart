import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/shared/call_reach_prompt.dart';

void main() {
  Future<void> pump(WidgetTester t, CallReachDialog d) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: d)));
  }

  testWidgets('shows Allow for missing steps and Done for finished ones',
      (t) async {
    await pump(
      t,
      CallReachDialog(
        initial: const CallReachStatus(fullScreen: false, battery: true),
        loadStatus: () async =>
            const CallReachStatus(fullScreen: false, battery: true),
      ),
    );
    expect(find.text('Make sure calls reach you'), findsOneWidget);
    expect(find.text('Allow'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
  });

  testWidgets('Allow opens the matching Android screen', (t) async {
    var fullScreen = 0, battery = 0;
    await pump(
      t,
      CallReachDialog(
        initial: const CallReachStatus(fullScreen: false, battery: false),
        loadStatus: () async =>
            const CallReachStatus(fullScreen: false, battery: false),
        onAllowFullScreen: () async => fullScreen++,
        onAllowBattery: () async => battery++,
      ),
    );
    await t.tap(find.descendant(
        of: find.byKey(const ValueKey('call_reach_full_screen')),
        matching: find.text('Allow')));
    await t.tap(find.descendant(
        of: find.byKey(const ValueKey('call_reach_battery')),
        matching: find.text('Allow')));
    await t.pump();
    expect(fullScreen, 1);
    expect(battery, 1);
  });

  test('day key is stable per calendar day', () {
    expect(CallReachPrompt.dayKey(DateTime(2026, 12, 7, 23, 59)), '2026-12-07');
  });
}
