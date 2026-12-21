import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_log.dart';
import 'play_billing_service.dart';

/// On each sign-in: tells the server which phone this account uses (a one-way
/// hash, so a listener can't earn from their own second account on the same
/// phone), and finishes any Google Play top-up that was paid but not added.
class DeviceRegistration {
  DeviceRegistration._();

  static const MethodChannel _bridge =
      MethodChannel('friendify/native_call_bridge');
  static StreamSubscription<User?>? _sub;
  static String _doneUid = '';

  static void start() {
    if (_sub != null ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    _sub = FirebaseAuth.instance.authStateChanges().listen((user) {
      final uid = user?.uid ?? '';
      if (uid.isEmpty || uid == _doneUid) return;
      _doneUid = uid;
      unawaited(_register());
      unawaited(PlayBillingService.instance.resumeUnfinished());
    });
  }

  static Future<void> _register() async {
    try {
      final key = await _bridge.invokeMethod<String>('deviceKey');
      if (key == null || key.isEmpty) return;
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('registerDevice_v1')
          .call<void>({'deviceKey': key});
    } catch (e) {
      // Not critical: the next sign-in tries again.
      _doneUid = '';
      AppLog.debug('device.register_failed ${e.runtimeType}');
    }
  }
}
