import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/screens/onboarding_screen.dart';
import 'package:friendify/screens/quick_setup_screen.dart';
import 'package:friendify/shared/models/app_user_model.dart';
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

  Widget setup() =>
      QuickSetupScreen(me: sampleMe, onDone: () {}, startAtStep: 2);

  Widget createProfile({bool filled = false}) => QuickSetupScreen(
        me: filled
            ? AppUserModel.fromMap(<String, dynamic>{
                ...sampleMe.toMap(),
                'displayName': 'Aarav Sharma',
                'birthDate': '1998-08-14',
                'zodiac': 'Leo',
                'gender': 'Male',
                'occupation': 'Working professional',
                'country': 'India',
                'state': 'Delhi',
                'city': 'New Delhi',
              })
            : sampleMe,
        onDone: () {},
      );

  Future<void> pickSome(WidgetTester tester) async {
    for (final t in ['Stress & anxiety', 'Work & career', 'Hindi']) {
      await tester.tap(find.text(t));
    }
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> clearNames(WidgetTester t) async {
    await t.enterText(find.byKey(const ValueKey('create_profile_name')), '');
    await t.enterText(
        find.byKey(const ValueKey('create_profile_last_name')), '');
    FocusManager.instance.primaryFocus?.unfocus();
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 120));
    }
  }

  for (final popup in <String, String>{
    'dob': 'create_profile_birth_date',
    'place': 'create_profile_place',
    'zodiac': 'create_profile_zodiac',
    'gender': 'create_profile_gender',
    'occupation': 'create_profile_occupation',
  }.entries) {
    testWidgets('create profile popup ${popup.key}', (tester) async {
      await capture(tester,
          child: createProfile(filled: popup.key != 'place'),
          outPath: '$outDir/create_profile_popup_${popup.key}_$tag.png',
          afterPump: (t) async {
        await t.tap(find.byKey(ValueKey(popup.value)));
        await settle(t);
        if (popup.key == 'place') {
          await t.enterText(
              find.byKey(const ValueKey('place_search_field')), 'De');
          await settle(t);
        }
      });
    });
  }

  testWidgets('create profile pick from popup', (tester) async {
    await capture(tester,
        child: createProfile(),
        outPath: '$outDir/create_profile_picked_$tag.png',
        afterPump: (t) async {
      await t.tap(find.byKey(const ValueKey('create_profile_place')));
      await settle(t);
      await t.enterText(find.byKey(const ValueKey('place_search_field')), 'De');
      await settle(t);
      await t.tap(find.byKey(const ValueKey('place_option_New Delhi')));
      await settle(t);
      await t.tap(find.byKey(const ValueKey('create_profile_occupation')));
      await settle(t);
      await t.tap(find.byKey(const ValueKey('popup_option_Student')));
      await settle(t);
      await settle(t);
    });
  });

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

  testWidgets('create profile', (tester) async {
    await capture(tester,
        child: createProfile(),
        outPath: '$outDir/create_profile_$tag.png', afterPump: (t) async {
      await clearNames(t);
      await t.pump();
    });
  });

  testWidgets('create profile filled', (tester) async {
    await capture(tester,
        child: createProfile(filled: true),
        outPath: '$outDir/create_profile_filled_$tag.png');
  });

  testWidgets('create profile needs name', (tester) async {
    await capture(tester,
        child: createProfile(),
        outPath: '$outDir/create_profile_error_$tag.png', afterPump: (t) async {
      await clearNames(t);
      await t.tap(find.byKey(const ValueKey('create_profile_continue')));
      for (var i = 0; i < 3; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
    });
  });

  testWidgets('create profile small phone', (tester) async {
    await capture(tester,
        child: createProfile(filled: true),
        outPath: '$outDir/create_profile_small_$tag.png',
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
