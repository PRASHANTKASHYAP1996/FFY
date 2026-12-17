import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/screens/onboarding_screen.dart';
import 'package:friendify/screens/quick_setup_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'preview_harness.dart';
import 'sample_data.dart';

void main() {
  final outDir = Platform.environment['PREVIEW_OUT'] ?? 'build/preview';
  final tag = Platform.environment['PREVIEW_TAG'] ?? 'after';

  setUpAll(() async {
    await loadPreviewFonts();
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Widget setup() => QuickSetupScreen(me: sampleMe, onDone: () {});

  Future<void> pickSome(WidgetTester tester) async {
    for (final t in ['Stress & anxiety', 'Work & career', 'Hindi']) {
      await tester.tap(find.text(t));
    }
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  testWidgets('welcome', (tester) async {
    await capture(tester,
        child: const OnboardingScreen(), outPath: '$outDir/welcome_$tag.png');
  });

  testWidgets('welcome small phone', (tester) async {
    await capture(tester,
        child: const OnboardingScreen(),
        outPath: '$outDir/welcome_small_$tag.png',
        logicalSize: const Size(360, 640));
  });

  testWidgets('quick setup', (tester) async {
    await capture(tester,
        child: setup(), outPath: '$outDir/quick_setup_$tag.png');
  });

  testWidgets('quick setup picked', (tester) async {
    await capture(tester,
        child: setup(),
        outPath: '$outDir/quick_setup_picked_$tag.png',
        afterPump: pickSome);
  });

  testWidgets('quick setup calls off', (tester) async {
    await capture(tester,
        child: setup(),
        outPath: '$outDir/quick_setup_off_$tag.png', afterPump: (t) async {
      await t
          .tap(find.byKey(const ValueKey('quick_setup_receive_calls_switch')));
      await pickSome(t);
    });
  });

  testWidgets('quick setup small phone', (tester) async {
    await capture(tester,
        child: setup(),
        outPath: '$outDir/quick_setup_small_$tag.png',
        logicalSize: const Size(360, 640),
        afterPump: pickSome);
  });
}
