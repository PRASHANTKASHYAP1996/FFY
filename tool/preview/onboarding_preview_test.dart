import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/screens/onboarding_screen.dart';

import 'preview_harness.dart';

void main() {
  final outDir = Platform.environment['PREVIEW_OUT'] ?? 'build/preview';
  final tag = Platform.environment['PREVIEW_TAG'] ?? 'after';

  setUpAll(loadPreviewFonts);

  Future<void> next(WidgetTester tester, int times) async {
    for (var i = 0; i < times; i++) {
      await tester.tap(find.text('Next'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  for (var page = 0; page < 3; page++) {
    testWidgets('onboarding page ${page + 1}', (tester) async {
      await capture(
        tester,
        child: const OnboardingScreen(),
        outPath: '$outDir/onboarding_${page + 1}_$tag.png',
        afterPump: (tester) => next(tester, page),
      );
    });
  }

  testWidgets('onboarding profile full length', (tester) async {
    await capture(
      tester,
      child: const OnboardingScreen(),
      outPath: '$outDir/onboarding_3_full_$tag.png',
      logicalSize: const Size(390, 1500),
      afterPump: (tester) => next(tester, 2),
    );
  });

  testWidgets('onboarding small phone', (tester) async {
    await capture(
      tester,
      child: const OnboardingScreen(),
      outPath: '$outDir/onboarding_small_$tag.png',
      logicalSize: const Size(360, 640),
    );
  });
}
