import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';

import '../repositories/user_repository.dart';
import '../screens/auth_screen.dart';
import '../services/auth_scoped_subscriptions.dart';
import '../services/call_latency_tracker.dart';
import '../services/call_session_manager.dart';
import '../services/notifications_service.dart';

enum SignOutResult { done, blockedByCall, failed }

/// True while a call is starting, ringing, live or ending.
bool callBlocksSignOut() {
  if (CallLatencyTracker.hasPendingStarts) return true;
  final callSession = CallSessionManager.instance;
  if (callSession.active) return true;
  return switch (callSession.state) {
    CallState.preparing ||
    CallState.joining ||
    CallState.connected ||
    CallState.reconnecting ||
    CallState.ending =>
      true,
    CallState.idle || CallState.ended || CallState.failed => false,
  };
}

/// The one way to log out: refuses during a call, stops this phone getting
/// the account's call and chat alerts, then signs out.
Future<SignOutResult> safeSignOut({bool allowDuringCall = false}) async {
  if (!allowDuringCall && callBlocksSignOut()) {
    debugPrint('auth.signout_blocked_call_active');
    return SignOutResult.blockedByCall;
  }
  final oldUid = FirebaseAuth.instance.currentUser?.uid.trim() ?? '';
  try {
    await WidgetsBinding.instance.endOfFrame;
    await AuthScopedSubscriptions.instance.disposeForUid(oldUid);
    await NotificationsService.instance.detachCurrentTokenForSignOut();
    AuthScreen.clearNextFormOnOpen();
    await UserRepository.instance.signOut();
    return SignOutResult.done;
  } catch (_) {
    return SignOutResult.failed;
  }
}
