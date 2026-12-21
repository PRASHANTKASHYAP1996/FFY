import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/screens/call_connecting_screen.dart';
import 'package:friendify/screens/call_history_screen.dart';
import 'package:friendify/screens/caller_waiting_screen.dart';
import 'package:friendify/screens/chat_conversation_screen.dart';
import 'package:friendify/screens/earnings_screen.dart';
import 'package:friendify/screens/listener_profile_screen.dart';
import 'package:friendify/screens/post_detail_screen.dart';
import 'package:friendify/screens/notifications_center_screen.dart';
import 'package:friendify/screens/redesign/blocked_users_screen.dart';
import 'package:friendify/screens/redesign/call_setup_screen.dart';
import 'package:friendify/screens/redesign/saved_listeners_screen.dart';
import 'package:friendify/screens/profile_screen.dart';
import 'package:friendify/screens/rate_call_screen.dart';
import 'package:friendify/screens/redesign/redesign_shell.dart';
import 'package:friendify/screens/voice_call_screen.dart';
import 'package:friendify/screens/wallet_details_screen.dart';
import 'package:friendify/services/call_session_manager.dart';
import 'package:friendify/widgets/offline_banner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:friendify/widgets/withdraw_sheet.dart';
import 'fake_firestore.dart';
import 'preview_harness.dart';
import 'sample_data.dart';
import 'package:friendify/shared/app_toast.dart';
import 'package:friendify/screens/age_gate_screen.dart';
import 'package:friendify/shared/full_screen_call_prompt.dart';

void main() {
  final outDir = Platform.environment['PREVIEW_OUT'] ?? 'build/preview';
  final only = Platform.environment['PREVIEW_ONLY'] ?? '';

  setUpAll(() async {
    await loadPreviewFonts();
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues(<String, Object>{});
    installSampleData();
    previewNewUser = Platform.environment['PREVIEW_NEW_USER'] == '1';
    previewErrors = Platform.environment['PREVIEW_ERRORS'] == '1';
    previewLoading = Platform.environment['PREVIEW_LOADING'] == '1';
    if (Platform.environment['PREVIEW_LONG'] == '1') applyLongContent();
    // Store screenshots use a neutral sample name.
    if (Platform.environment['PREVIEW_STORE'] == '1') {
      sampleMe = sampleMe.copyWith(displayName: 'Aarav', city: 'Pune');
    }
    previewNetworkPhoto =
        await File('tool/preview/sample_photo.png').readAsBytes();
    // Plugins have no native side in a test run; answer their calls with null.
    for (final name in const [
      'razorpay_flutter',
      'friendify/native_call_bridge',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (call) async => null);
    }
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  void screen(String name, Widget Function() build,
      {Future<void> Function(WidgetTester tester)? after, Size? size}) {
    if (only.isNotEmpty && !only.split(',').contains(name)) return;
    testWidgets(name, (tester) async {
      await capture(
        tester,
        child: build(),
        outPath: '$outDir/$name.png',
        logicalSize: size ?? const Size(390, 844),
        afterPump: (tester) async {
          await settle(tester);
          if (after != null) {
            await after(tester);
            await settle(tester);
          }
        },
      );
      hideAppToast();
    });
  }

  screen('listener_profile',
      () => const ListenerProfileScreen(listenerId: 'l-meera'));
  screen(
    'listener_profile_full',
    () => const ListenerProfileScreen(listenerId: 'l-meera'),
    size: const Size(390, 2300),
  );
  screen('wallet', () => const WalletDetailsScreen());
  screen('post_detail', () => PostDetailScreen(initialPost: samplePost));
  screen('post_detail_thought', () {
    previewThoughtPosts = true;
    addTearDown(() => previewThoughtPosts = false);
    return PostDetailScreen(initialPost: samplePost);
  });
  screen('home_feed_thought', () {
    previewThoughtPosts = true;
    addTearDown(() => previewThoughtPosts = false);
    return const RedesignShell();
  }, size: const Size(390, 1100));
  screen(
    'offline_banner',
    () => const OfflineBanner(forceOffline: true, child: RedesignShell()),
  );
  screen(
    'add_money',
    () => const WalletDetailsScreen(),
    after: (tester) async => tester.tap(find.text('Add money')),
  );
  screen(
    'how_calling_works',
    () => const ListenerProfileScreen(listenerId: 'l-meera'),
    size: const Size(390, 1300),
    after: (tester) async =>
        tester.tap(find.byKey(const ValueKey('profile_how_calling_works'))),
  );
  screen(
    'logout_confirm',
    () => const RedesignShell(),
    after: (tester) async {
      await tester.tap(find.text('You').last);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byTooltip('Settings'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.dragUntilVisible(
        find.text('Log out'),
        find.byType(ListView).last,
        const Offset(0, -300),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Log out'));
    },
  );
  screen(
    'settings_bottom',
    () => const RedesignShell(),
    after: (tester) async {
      await tester.tap(find.text('You').last);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byTooltip('Settings'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.dragUntilVisible(
        find.text('Log out'),
        find.byType(ListView).last,
        const Offset(0, -300),
      );
      await tester.drag(find.byType(ListView).last, const Offset(0, -600));
      await tester.pump(const Duration(milliseconds: 300));
    },
  );
  screen(
    'settings_delete_sheet',
    () => const RedesignShell(),
    after: (tester) async {
      await tester.tap(find.text('You').last);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byTooltip('Settings'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.dragUntilVisible(
        find.text('Delete account'),
        find.byType(ListView).last,
        const Offset(0, -300),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Delete account'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    },
  );
  screen(
    'toast_error',
    () => const RedesignShell(),
    after: (tester) async {
      showAppToast(null,
          'Couldn\'t send your call request. Check your internet and try again.',
          duration: const Duration(seconds: 30));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    },
  );
  screen(
    'toast_success',
    () => const RedesignShell(),
    after: (tester) async {
      showAppToast(null, 'Call request sent. Prashant will see it in chat.',
          duration: const Duration(seconds: 30));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    },
  );
  screen(
    'end_call_confirm',
    () {
      final real = CallSessionManager.instance;
      CallSessionManager.instance = PreviewCallSession();
      addTearDown(() => CallSessionManager.instance = real);
      return const VoiceCallScreen();
    },
    after: (tester) async => tester.tap(find.text('End call')),
  );
  screen(
    'profile_edit',
    () => const ProfileScreen(),
    size: const Size(390, 1500),
    after: (tester) async => tester.tap(find.text('Edit profile').first),
  );
  screen(
    'profile_edit_place',
    () => const ProfileScreen(),
    after: (tester) async {
      await tester.tap(find.text('Edit profile').first);
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('edit_place')));
      await settle(tester);
      await tester.enterText(
          find.byKey(const ValueKey('place_search_field')), 'Pu');
    },
  );
  screen(
    'account_edit',
    () => const ProfileScreen(),
    size: const Size(390, 1500),
    after: (tester) async => tester.tap(find.text('Account details')),
  );
  screen('ringing', () {
    final db = FakeFirestore(
      documents: {'calls/c1': sampleRingingCall},
    );
    return CallerWaitingScreen(callDocRef: FakeDoc(db, 'calls/c1'));
  });
  screen('rate_call', () {
    final db = FakeFirestore(documents: {'calls/c2': sampleEndedCall});
    return RateCallScreen(callDocRef: FakeDoc(db, 'calls/c2'), iAmCaller: true);
  });
  screen(
    'call_setup',
    () => CallSetupScreen(listener: sampleListeners.first, me: sampleMe),
  );
  screen('saved_listeners', () => const SavedListenersScreen());
  screen('blocked_users', () => const BlockedUsersScreen());
  screen('notifications', () => const NotificationsCenterScreen());
  screen('earnings', () => const EarningsScreen());
  screen('earnings_full', () => const EarningsScreen(),
      size: const Size(390, 1300));
  screen(
    'withdraw_sheet',
    () => const EarningsScreen(),
    after: (tester) async {
      openWithdrawSheet(
        tester.element(find.byType(EarningsScreen)),
        ready: 240,
      );
    },
  );
  screen('chat', () {
    ChatConversationScreen.debugFirestore =
        FakeFirestore(messages: sampleMessages.reversed.toList());
    addTearDown(() => ChatConversationScreen.debugFirestore = null);
    return ChatConversationScreen(
      speakerId: sampleMyUid,
      listenerId: 'l-meera',
      actualListenerId: 'l-meera',
      initialOtherUser: sampleListeners.first,
    );
  });
  screen('chat_safety_menu', () {
    ChatConversationScreen.debugFirestore =
        FakeFirestore(messages: sampleMessages.reversed.toList());
    addTearDown(() => ChatConversationScreen.debugFirestore = null);
    return ChatConversationScreen(
      speakerId: sampleMyUid,
      listenerId: 'l-meera',
      actualListenerId: 'l-meera',
      initialOtherUser: sampleListeners.first,
    );
  }, after: (tester) async {
    await tester.tap(find.byTooltip('Safety actions'));
  });
  screen('chat_report_sheet', () {
    ChatConversationScreen.debugFirestore =
        FakeFirestore(messages: sampleMessages.reversed.toList());
    addTearDown(() => ChatConversationScreen.debugFirestore = null);
    return ChatConversationScreen(
      speakerId: sampleMyUid,
      listenerId: 'l-meera',
      actualListenerId: 'l-meera',
      initialOtherUser: sampleListeners.first,
    );
  }, after: (tester) async {
    await tester.tap(find.byTooltip('Safety actions'));
    await settle(tester);
    await tester.tap(find.text('Report user'));
  });
  screen('age_gate', () => AgeGateScreen(me: sampleMe));
  screen('under_age', () => const UnderAgeScreen());
  screen(
    'delete_request_sent',
    () => const RedesignShell(),
    after: (tester) async {
      await tester.tap(find.text('You').last);
      await tester.pump(const Duration(milliseconds: 600));
      final ctx = tester.element(find.byType(RedesignShell));
      showDeleteRequestSentDialog(ctx, alreadyPending: false);
    },
  );
  screen(
    'full_screen_call_sheet',
    () => const RedesignShell(),
    after: (tester) async {
      final ctx = tester.element(find.byType(RedesignShell));
      showFullScreenCallSheet(ctx);
    },
  );
  screen(
    'call_connecting',
    () => CallConnectingScreen(
      callerName: ValueNotifier<String>('Ladki Hu'),
      onEnd: () {},
    ),
  );
  screen('voice_call', () {
    // Swap in a fixed connected call for this screen only.
    final real = CallSessionManager.instance;
    CallSessionManager.instance = PreviewCallSession();
    addTearDown(() => CallSessionManager.instance = real);
    return const VoiceCallScreen();
  });
  screen(
    'settings',
    () => const RedesignShell(),
    after: (tester) async {
      await tester.tap(find.text('You').last);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byTooltip('Settings'));
    },
  );
  screen('call_history', () => const CallHistoryScreen());
  screen('you_bare_full', () {
    previewBareProfile = true;
    addTearDown(() => previewBareProfile = false);
    return const RedesignShell();
  },
      size: const Size(390, 2000),
      after: (tester) async => tester.tap(find.text('You').last));
  screen('listener_bare_full', () {
    previewBareProfile = true;
    addTearDown(() => previewBareProfile = false);
    return const ListenerProfileScreen(listenerId: 'l-meera');
  }, size: const Size(390, 1900));
  for (final key in const ['you_edit_profile', 'profile_new_post']) {
    screen(
      'you_sheet_${key.split('_').last}',
      () => const RedesignShell(),
      after: (tester) async {
        await tester.tap(find.text('You').last);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.byKey(ValueKey(key)));
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      },
    );
  }
  screen('profile', () => const ProfileScreen());
  screen('profile_full', () => const ProfileScreen(),
      size: const Size(390, 2600));
  screen('home_empty', () {
    previewEmptyFeed = true;
    addTearDown(() => previewEmptyFeed = false);
    return const RedesignShell();
  });
  screen('home_feed', () => const RedesignShell());
  screen('home_calls_on', () {
    previewMeReceivesCalls = true;
    addTearDown(() => previewMeReceivesCalls = false);
    return const RedesignShell();
  });
  screen('home_feed_full', () => const RedesignShell(),
      size: const Size(390, 1500));
  for (final tab in const ['Explore', 'Talk', 'You']) {
    screen(
      'home_${tab.toLowerCase()}_full',
      () => const RedesignShell(),
      size: const Size(390, 1500),
      after: (tester) async => tester.tap(find.text(tab).last),
    );
  }
  for (final tab in const ['Explore', 'Talk', 'Chats', 'You']) {
    screen(
      'home_${tab.toLowerCase()}',
      () => const RedesignShell(),
      after: (tester) async => tester.tap(find.text(tab).last),
    );
  }
}
