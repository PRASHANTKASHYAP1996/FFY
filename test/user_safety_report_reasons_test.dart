import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/shared/user_safety_actions.dart';

void main() {
  test('child safety is the first report reason', () {
    expect(kUserSafetyReportReasons.first, kChildSafetyReportReason);
    expect(kChildSafetyReportReason, 'Child safety concern');
  });

  testWidgets('report sheet returns the child safety reason', (tester) async {
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                picked = await showUserSafetyReportReasonSheet(context);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Child safety concern'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('report_reason_child_safety')));
    await tester.pumpAndSettle();

    expect(picked, kChildSafetyReportReason);
  });
}
