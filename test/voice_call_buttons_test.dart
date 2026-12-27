import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/screens/voice_call_screen.dart';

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

  const phones = <String, Size>{
    'S24': Size(384, 832),
    'S22': Size(360, 780),
    'small phone': Size(360, 640),
    'very small phone': Size(320, 568),
  };

  for (final phone in phones.entries) {
    for (final textScale in <double>[1, 1.3]) {
      testWidgets(
          'call buttons are never hidden: ${phone.key}, text x$textScale',
          (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = phone.value;
        t.view.padding = const FakeViewPadding(top: 30, bottom: 48);
        t.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);

        await t.pumpWidget(MaterialApp(
          theme: ThemeData(fontFamily: 'Poppins'),
          home: const VoiceCallScreen(),
        ));
        await t.pump();

        final endTop = t
            .getTopLeft(find.ancestor(
              of: find.text('End call'),
              matching: find.byWidgetPredicate((w) => w is FilledButton),
            ))
            .dy;
        for (final label in ['Mute', 'Speaker', 'Chat', 'Fix sound']) {
          final text = find.text(label);
          expect(text.hitTestable(), findsOneWidget, reason: label);
          expect(t.getBottomLeft(text).dy, lessThanOrEqualTo(endTop),
              reason: '$label is above End call');
          expect(find.byTooltip(label).hitTestable(), findsOneWidget,
              reason: '$label can be tapped');
        }
        if (textScale == 1 && phone.value.height >= 780) {
          final scroll = t.state<ScrollableState>(find.byType(Scrollable));
          expect(scroll.position.maxScrollExtent, 0,
              reason: 'everything fits without scrolling');
        }
        expect(t.takeException(), isNull);

        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 2));
      });
    }
  }
}
