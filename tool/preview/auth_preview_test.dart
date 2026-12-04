import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/screens/auth_screen.dart';

import 'preview_harness.dart';

void main() {
  final outDir = Platform.environment['PREVIEW_OUT'] ?? 'build/preview';
  final tag = Platform.environment['PREVIEW_TAG'] ?? 'after';

  setUpAll(loadPreviewFonts);

  testWidgets('auth login', (tester) async {
    await capture(
      tester,
      child: const AuthScreen(),
      outPath: '$outDir/auth_login_$tag.png',
    );
  });

  testWidgets('auth signup', (tester) async {
    await capture(
      tester,
      child: const AuthScreen(),
      outPath: '$outDir/auth_signup_$tag.png',
      afterPump: (tester) async {
        await tester.tap(find.byKey(const ValueKey('auth_mode_signup_button')));
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
  });

  testWidgets('auth forgot password without email', (tester) async {
    await capture(
      tester,
      child: const AuthScreen(),
      outPath: '$outDir/auth_forgot_$tag.png',
      afterPump: (tester) async {
        await tester
            .tap(find.byKey(const ValueKey('auth_forgot_password_button')));
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
  });

  testWidgets('auth small phone', (tester) async {
    await capture(
      tester,
      child: const AuthScreen(),
      outPath: '$outDir/auth_small_$tag.png',
      logicalSize: const Size(360, 640),
    );
  });
}
