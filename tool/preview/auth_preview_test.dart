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

  testWidgets('auth account removed notice', (tester) async {
    AuthScreen.showNoticeOnNextOpen(
        'This account was removed. Please sign up again.');
    await capture(
      tester,
      child: const AuthScreen(),
      outPath: '$outDir/auth_removed_$tag.png',
      afterPump: (tester) async {
        await tester.pump(const Duration(milliseconds: 400));
      },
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
        await tester.enterText(
            find.byKey(const ValueKey('auth_email_field_true')),
            'prashant@example.com');
        await tester
            .tap(find.byKey(const ValueKey('auth_forgot_password_button')));
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      },
    );
  });

  testWidgets('auth login filled', (tester) async {
    await capture(
      tester,
      child: const AuthScreen(),
      outPath: '$outDir/auth_login_filled_$tag.png',
      afterPump: (tester) async {
        await tester.enterText(
            find.byKey(const ValueKey('auth_email_field_true')),
            'prashant@example.com');
        await tester.enterText(
            find.byKey(const ValueKey('auth_password_field_true')), 'secret1');
        await tester.pump(const Duration(milliseconds: 300));
      },
    );
  });

  testWidgets('auth login error', (tester) async {
    await capture(
      tester,
      child: const AuthScreen(),
      outPath: '$outDir/auth_login_error_$tag.png',
      afterPump: (tester) async {
        await tester.enterText(
            find.byKey(const ValueKey('auth_email_field_true')), 'prashant@');
        await tester.tap(find.text('Log in').last);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      },
    );
  });

  testWidgets('auth signup filled', (tester) async {
    await capture(
      tester,
      child: const AuthScreen(),
      outPath: '$outDir/auth_signup_filled_$tag.png',
      afterPump: (tester) async {
        await tester.tap(find.byKey(const ValueKey('auth_mode_signup_button')));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.enterText(
            find.byKey(const ValueKey('auth_name_field')), 'Prashant');
        await tester.enterText(
            find.byKey(const ValueKey('auth_email_field_false')),
            'prashant@example.com');
        await tester.enterText(
            find.byKey(const ValueKey('auth_password_field_false')), 'secret1');
        await tester.pump(const Duration(milliseconds: 300));
      },
    );
  });

  testWidgets('auth signup error', (tester) async {
    await capture(
      tester,
      child: const AuthScreen(),
      outPath: '$outDir/auth_signup_error_$tag.png',
      afterPump: (tester) async {
        await tester.tap(find.byKey(const ValueKey('auth_mode_signup_button')));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('Create account').last);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      },
    );
  });

  testWidgets('auth signup small phone', (tester) async {
    await capture(
      tester,
      child: const AuthScreen(),
      outPath: '$outDir/auth_signup_small_$tag.png',
      logicalSize: const Size(360, 640),
      afterPump: (tester) async {
        await tester.tap(find.byKey(const ValueKey('auth_mode_signup_button')));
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
