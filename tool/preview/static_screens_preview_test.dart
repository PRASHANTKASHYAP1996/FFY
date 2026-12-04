import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/screens/crisis_help_screen.dart';
import 'package:friendify/screens/help_support_screen.dart';
import 'package:friendify/screens/legal_policy_screen.dart';
import 'package:friendify/screens/onboarding_screen.dart';
import 'package:friendify/screens/redesign/about_screen.dart';

import 'preview_harness.dart';

void main() {
  final outDir = Platform.environment['PREVIEW_OUT'] ?? 'build/preview';
  setUpAll(loadPreviewFonts);

  final screens = <String, Widget>{
    'onboarding': const OnboardingScreen(),
    'crisis_help': const CrisisHelpScreen(),
    'help_support': const HelpSupportScreen(),
    'about': const AboutScreen(),
    'legal_privacy': const LegalPolicyScreen(kind: LegalPolicyKind.privacy),
  };

  for (final entry in screens.entries) {
    testWidgets(entry.key, (tester) async {
      await capture(
        tester,
        child: entry.value,
        outPath: '$outDir/${entry.key}.png',
        logicalSize: const Size(390, 844),
        pixelRatio: 1.5,
      );
    });
  }
}
