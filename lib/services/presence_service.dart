import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';

import 'app_log.dart';
import 'firestore_service.dart';

/// Keeps "last seen" fresh while the app is open: on sign-in, whenever the app
/// comes back to the front, and every few minutes after that. Listeners stay
/// callable for [ListenerAvailabilityResolver.onlineWindow] after the last one.
class PresenceService {
  PresenceService._();

  static const Duration refreshEvery = Duration(minutes: 5);
  static const Duration _minGap = Duration(minutes: 1);

  static StreamSubscription<User?>? _sub;
  // Held so the lifecycle callbacks stay registered.
  // ignore: unused_field
  static AppLifecycleListener? _lifecycle;
  static Timer? _timer;
  static DateTime? _lastTouch;
  static String _uid = '';

  static void start() {
    if (_sub != null) return;
    _lifecycle = AppLifecycleListener(onResume: _resume, onPause: _stopTimer);
    _sub = FirebaseAuth.instance.authStateChanges().listen((user) {
      final uid = user?.uid ?? '';
      if (uid == _uid) return;
      _uid = uid;
      _lastTouch = null;
      _stopTimer();
      final state = WidgetsBinding.instance.lifecycleState;
      final inFront = state == null || state == AppLifecycleState.resumed;
      if (uid.isNotEmpty && inFront) _resume();
    });
  }

  static void _resume() {
    if (_uid.isEmpty) return;
    _stopTimer();
    _timer = Timer.periodic(refreshEvery, (_) => unawaited(_touch()));
    unawaited(_touch());
  }

  static void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  static Future<void> _touch() async {
    final now = DateTime.now();
    final last = _lastTouch;
    if (last != null && now.difference(last).abs() < _minGap) return;
    _lastTouch = now;
    try {
      await FirestoreService.touchLastSeen();
    } catch (e) {
      // Not critical (offline, or the profile isn't created yet): try again
      // on the next tick.
      _lastTouch = null;
      AppLog.debug('presence.touch_failed ${e.runtimeType}');
    }
  }
}
