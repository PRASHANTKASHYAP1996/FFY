import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/screens/call_connecting_screen.dart';
import 'package:friendify/services/call_manager.dart';

void main() {
  testWidgets('shows the caller, ignores Back and ends on tap', (tester) async {
    final name = ValueNotifier<String>('');
    var ended = 0;
    await tester.pumpWidget(MaterialApp(
      home: const Text('Home'),
      onGenerateRoute: (_) => null,
      builder: (_, child) => child!,
    ));
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(MaterialPageRoute<void>(
      builder: (_) => CallConnectingScreen(
        callerName: name,
        onEnd: () => ended++,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Friendify call'), findsOneWidget);
    expect(find.text('Connecting…'), findsOneWidget);

    name.value = 'Asha';
    await tester.pump();
    expect(find.text('Asha'), findsOneWidget);
    expect(find.text('A'), findsOneWidget);

    await nav.maybePop();
    await tester.pumpAndSettle();
    expect(find.text('Asha'), findsOneWidget);

    await tester.tap(find.text('End call'));
    expect(ended, 1);
  });

  testWidgets('shows why the call did not open', (tester) async {
    final problem = ValueNotifier<String>('');
    await tester.pumpWidget(MaterialApp(
      home: CallConnectingScreen(
        callerName: ValueNotifier<String>('Asha'),
        problem: problem,
        onEnd: () {},
      ),
    ));
    expect(find.text('Connecting…'), findsOneWidget);

    problem.value = 'This call has ended.';
    await tester.pump();
    expect(find.text('This call has ended.'), findsOneWidget);
    expect(find.text('Connecting…'), findsNothing);
  });

  test('says why a call did not open', () {
    expect(
      CallManager.connectFailureMessage(callEnded: true, sessionStatus: ''),
      'This call has ended.',
    );
    expect(
      CallManager.connectFailureMessage(
        callEnded: false,
        sessionStatus: 'Microphone permission denied.',
      ),
      'Allow the microphone to take calls.',
    );
    expect(
      CallManager.connectFailureMessage(callEnded: false, sessionStatus: ''),
      'Call could not connect. Please try again.',
    );
  });
}
