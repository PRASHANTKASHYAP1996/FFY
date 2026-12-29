import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../core/constants/call_timing.dart';
import 'permissions_service.dart';

/// What [CallMicService] needs from the phone.
abstract class CallMicBackend {
  Future<bool> micAllowed();

  /// Android refuses a start from the background, and can close the app for it.
  bool appOnScreen();
  Future<bool> isRunning();

  /// Returns false when the phone did not start it.
  Future<bool> start();
  Future<void> stop();

  /// While the call has not started, swiping the app away must also stop the
  /// service, and cancel [cancelCallId], this phone's own ringing call.
  Future<void> setOnlyRinging(bool onlyRinging, String cancelCallId);
}

/// Keeps the microphone working while Friendify is not on screen.
///
/// Android lets an app start this only while it is on screen. So it starts
/// when the caller begins to ring, and when the other person taps Answer, not
/// when the call connects: by then either may have pressed Home, and the other
/// person would hear nothing.
class CallMicService {
  CallMicService._() : _backend = _PhoneBackend();

  @visibleForTesting
  CallMicService.forTesting(this._backend);

  static CallMicService instance = CallMicService._();

  /// A ringing call is over by then, whatever the app was told.
  @visibleForTesting
  static const Duration ringingLimit =
      Duration(seconds: CallTiming.callerWaitingTimeoutSeconds + 20);

  final CallMicBackend _backend;

  bool _inCall = false;
  String _ringingCallId = '';
  bool _ringingIsMine = false;
  Timer? _ringingTimer;
  String _sentToPhone = 'false ';
  Future<void> _work = Future<void>.value();

  bool get _wanted => _inCall || _ringingCallId.isNotEmpty;

  /// This phone is calling someone and waits for the answer.
  Future<void> startRinging(String callId) => _hold(callId, mine: true);

  /// This phone answers a call, which still has to connect.
  Future<void> startAnswering(String callId) => _hold(callId, mine: false);

  Future<void> _hold(String callId, {required bool mine}) {
    final safeCallId = callId.trim();
    if (safeCallId.isEmpty) return Future<void>.value();
    _ringingCallId = safeCallId;
    _ringingIsMine = mine;
    _ringingTimer?.cancel();
    _ringingTimer = Timer(ringingLimit, () => stopRinging(safeCallId));
    return _apply();
  }

  /// The call was cancelled, declined, not answered or didn't connect. Does
  /// nothing once the call itself has taken over.
  Future<void> stopRinging(String callId) {
    if (_ringingCallId.isEmpty || _ringingCallId != callId.trim()) {
      return Future<void>.value();
    }
    _forgetRinging();
    return _apply();
  }

  Future<void> startCall() {
    _inCall = true;
    _forgetRinging();
    return _apply();
  }

  Future<void> stopCall() {
    _inCall = false;
    return _apply();
  }

  /// Starts it again if the phone refused or stopped it, and stops one that
  /// was left behind. Called whenever the app comes back on screen.
  Future<void> check() => _apply();

  void _forgetRinging() {
    _ringingTimer?.cancel();
    _ringingTimer = null;
    _ringingCallId = '';
  }

  // One at a time, and always towards what is wanted at that moment.
  Future<void> _apply() => _work = _work.then((_) async {
        try {
          final onlyRinging = _wanted && !_inCall;
          final cancelCallId =
              onlyRinging && _ringingIsMine ? _ringingCallId : '';
          final toPhone = '$onlyRinging $cancelCallId';
          if (toPhone != _sentToPhone) {
            await _backend.setOnlyRinging(onlyRinging, cancelCallId);
            _sentToPhone = toPhone;
          }

          final running = await _backend.isRunning();
          if (running == _wanted) return;
          if (!_wanted) {
            await _backend.stop();
            return;
          }
          // Either would close the app. [check] starts it on return.
          if (!await _backend.micAllowed() || !_backend.appOnScreen()) return;
          if (!await _backend.start()) {
            debugPrint('CallMicService: the phone did not start it');
          }
        } catch (e) {
          debugPrint('CallMicService: ${e.runtimeType}');
        }
      });
}

class _PhoneBackend implements CallMicBackend {
  static const MethodChannel _channel =
      MethodChannel('friendify/native_call_bridge');

  @override
  Future<bool> micAllowed() => PermissionsService.microphoneAllowed();

  @override
  bool appOnScreen() {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null ||
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
  }

  @override
  Future<bool> isRunning() => FlutterForegroundTask.isRunningService;

  @override
  Future<bool> start() async {
    final result = await FlutterForegroundTask.startService(
      serviceId: 2001,
      // Only the microphone type: keeps the voice call running in the
      // background and matches what is declared for Google Play.
      serviceTypes: [ForegroundServiceTypes.microphone],
      notificationTitle: 'Friendify call active',
      notificationText: 'Voice call is running in background',
    );
    return result is ServiceRequestSuccess;
  }

  @override
  Future<void> stop() => FlutterForegroundTask.stopService();

  @override
  Future<void> setOnlyRinging(bool onlyRinging, String cancelCallId) async {
    try {
      await _channel.invokeMethod<void>(
        'setMicServiceOnlyRinging',
        <String, Object?>{
          'onlyRinging': onlyRinging,
          'cancelCallId': cancelCallId,
        },
      );
    } catch (e) {
      debugPrint('CallMicService: setOnlyRinging failed: ${e.runtimeType}');
    }
  }
}
