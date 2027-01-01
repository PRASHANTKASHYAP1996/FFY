import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';

import '../app.dart';
import '../core/constants/agora_client_config.dart';
import '../core/constants/call_timing.dart';
import '../core/constants/firestore_paths.dart';
import '../core/constants/ui_copy.dart';
import '../repositories/call_repository.dart';
import '../screens/call_connecting_screen.dart';
import '../screens/voice_call_screen.dart';
import 'app_log.dart';
import 'call_latency_tracker.dart';
import 'call_mic_service.dart';
import 'call_session_manager.dart';
import 'firestore_service.dart';
import 'pending_call_ends.dart';
import 'permissions_service.dart';
import '../shared/app_toast.dart';

class CallManager {
  CallManager._();

  static final CallManager instance = CallManager._();

  static const Duration _incomingShowDebounce = Duration(milliseconds: 80);
  static const Duration _recentAcceptWindow = Duration(seconds: 6);
  static const MethodChannel _nativeBridgeChannel =
      MethodChannel('friendify/native_call_bridge');

  static const String _stateIncomingRinging = 'incoming_ringing';
  static const String _stateAccepting = 'accepting';
  static const String _stateAcceptedOpening = 'accepted_opening';
  static const String _stateDismissed = 'dismissed';
  static const String _stateEnded = 'ended';

  final CallSessionManager _callSession = CallSessionManager.instance;
  final CallRepository _callRepository = CallRepository.instance;

  bool _openingVoiceFromCallkit = false;
  bool _openingActiveVoiceScreen = false;

  String _activeIncomingCallId = '';
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
      _activeIncomingSub;
  Timer? _pendingShowTimer;
  String _pendingShowCallId = '';

  final Set<String> _activeIncomingCalls = <String>{};
  final Map<String, String> _callStates = <String, String>{};

  /// Rings this app took away itself (call ended, answered elsewhere, timed
  /// out). Android then reports a "decline" for them, which is not the
  /// user's choice and must not be sent to the server as one.
  final Map<String, int> _ringsClearedByApp = <String, int>{};
  static const int _ringClearedByAppWindowMs = 15000;

  final Set<String> _recentlyAcceptedCalls = <String>{};
  final Map<String, Timer> _recentAcceptExpiryTimers = <String, Timer>{};

  final Set<String> _incomingUiOpsInProgress = <String>{};
  final Set<String> _acceptOpsInProgress = <String>{};
  final Set<String> _nativeActionKeys = <String>{};

  // The "Connecting…" screen between tapping Answer and the call screen.
  Route<void>? _connectingRoute;
  String _connectingCallId = '';
  ValueNotifier<String>? _connectingProblem;
  final Set<String> _endedWhileConnecting = <String>{};

  /// End call was tapped on Android's own "Connecting…", which can be up
  /// before this app has even started answering.
  final Set<String> _hangupRequested = <String>{};

  /// Ticks when a call starts or stops being handled here, so the in-app
  /// incoming card can step aside at once.
  final ValueNotifier<int> incomingUiChanges = ValueNotifier<int>(0);

  String _voiceScreenOpeningCallId = '';
  String _voiceScreenVisibleCallId = '';
  String _nativeOngoingCallId = '';
  String _nativeOngoingState = '';
  // Tells the phone every 20 s that the call is still running. If this stops,
  // the phone drops its "busy" mark after 90 s so new calls can ring.
  Timer? _nativeOngoingHeartbeat;
  bool _nativeBridgeStarted = false;
  bool _nativeOngoingSyncScheduled = false;
  bool _nativeOngoingStartupCleanupDone = false;

  Future<void> startNativeCallBridge() async {
    if (_nativeBridgeStarted) return;
    _nativeBridgeStarted = true;

    _nativeBridgeChannel.setMethodCallHandler(_handleNativeBridgeCall);
    _callSession.addListener(_scheduleNativeOngoingSync);
    _callSession.addListener(_onCallScreenMayHaveChanged);

    try {
      final pending = await _nativeBridgeChannel
          .invokeMethod<dynamic>('consumePendingNativeCallActions');
      await _handleNativeActionList(pending);
    } catch (e) {
      debugPrint(
        'NativeCallBridge pending consume failed: ${e.runtimeType}',
      );
    }

    _scheduleNativeOngoingSync();
  }

  Future<String> nativeFullScreenCallPermissionStatus() async {
    try {
      final status = await _nativeBridgeChannel.invokeMethod<String>(
        'getFullScreenCallPermissionStatus',
      );
      final safeStatus = (status ?? '').trim();
      return safeStatus.isEmpty ? 'Unknown' : safeStatus;
    } catch (_) {
      return 'Unknown';
    }
  }

  Future<dynamic> _handleNativeBridgeCall(MethodCall call) async {
    switch (call.method) {
      case 'nativeCallAction':
        await _handleNativeCallAction(safeMap(call.arguments));
        return true;
      default:
        throw MissingPluginException(
          'Unknown native call bridge method: ${call.method}',
        );
    }
  }

  Future<void> _handleNativeActionList(dynamic value) async {
    if (value is! List) return;
    for (final item in value) {
      final action = safeMap(item);
      if (_asString(action['action']) == 'hangup_call') {
        _hangupRequested.add(_asString(action['callId']));
      }
    }
    for (final item in value) {
      await _handleNativeCallAction(safeMap(item));
    }
  }

  Future<void> _handleNativeCallAction(Map<String, dynamic> action) async {
    final actionName = _asString(action['action']);
    final callId = _asString(action['callId']);
    final source = _asString(action['source'], fallback: 'native_notification');
    if (actionName.isEmpty || callId.isEmpty) return;

    if (_nativeActionNeedsAuth(actionName)) {
      await _waitForSignedInUid();
    }

    final key = '$actionName::$callId';
    CallLatencyTracker.trace(
      'native_call.action_received',
      callId: callId,
      actorRole: actionName == 'hangup_call' ? 'participant' : 'callee',
      extra: <String, Object?>{'action': actionName, 'source': source},
    );

    if (_nativeActionKeys.contains(key)) {
      CallLatencyTracker.trace(
        'native_call.action_duplicate_ignored',
        callId: callId,
        actorRole: 'callee',
        extra: <String, Object?>{'action': actionName, 'source': source},
      );
      return;
    }
    _nativeActionKeys.add(key);

    if (_nativeActionKeys.length > 24) {
      _nativeActionKeys.remove(_nativeActionKeys.first);
    }

    if (actionName == 'open_call') {
      // Going back to a running call can happen many times in one call.
      try {
        await recoverCallFromPushOpen(callId);
      } finally {
        _nativeActionKeys.remove(key);
        _syncCallOverLockScreen();
      }
      return;
    }

    switch (actionName) {
      case 'answer_call':
        await handleAcceptFromCallkit(
          callId,
          callerName: _asString(action['callerName']),
        );
        break;
      case 'reject_call':
        await handleDeclineFromCallkit(
          callId,
          FirestorePaths.reasonCalleeReject,
        );
        break;
      case 'hangup_call':
        await _handleNativeHangup(callId);
        break;
      default:
        await recoverCallFromPushOpen(callId);
        _syncCallOverLockScreen();
        break;
    }

    CallLatencyTracker.trace(
      'native_call.action_delivered_once',
      callId: callId,
      actorRole: actionName == 'hangup_call' ? 'participant' : 'callee',
      extra: <String, Object?>{'action': actionName, 'source': source},
    );
  }

  bool _nativeActionNeedsAuth(String actionName) {
    return actionName == 'answer_call' ||
        actionName == 'reject_call' ||
        actionName == 'open_call';
  }

  Future<String> _waitForSignedInUid({
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final currentUid = FirebaseAuth.instance.currentUser?.uid.trim() ?? '';
    if (currentUid.isNotEmpty) return currentUid;

    try {
      final user = await FirebaseAuth.instance
          .authStateChanges()
          .firstWhere((user) => (user?.uid.trim() ?? '').isNotEmpty)
          .timeout(timeout);
      return user?.uid.trim() ?? '';
    } catch (_) {
      return FirebaseAuth.instance.currentUser?.uid.trim() ?? '';
    }
  }

  Future<void> _handleNativeHangup(String callId) async {
    final safeCallId = callId.trim();
    if (safeCallId.isEmpty) return;

    final activeCallId = _callSession.callDocRef?.id.trim() ?? '';
    if (_callSession.active && activeCallId == safeCallId) {
      await _callSession.endCall(reason: FirestorePaths.reasonUserEnd);
    } else {
      _hangupRequested.add(safeCallId);
      if (_acceptOpsInProgress.contains(safeCallId)) {
        // The answer flow hangs up as soon as the server replies.
        _endWhileConnecting(safeCallId);
        return;
      }
      await clearIncomingUi(safeCallId);
    }

    await _stopNativeOngoingNotification(safeCallId);
  }

  void _scheduleNativeOngoingSync() {
    if (_nativeOngoingSyncScheduled) return;
    _nativeOngoingSyncScheduled = true;
    scheduleMicrotask(() async {
      _nativeOngoingSyncScheduled = false;
      await _syncNativeOngoingNotification();
    });
  }

  Future<void> _syncNativeOngoingNotification() async {
    final callId = _callSession.callDocRef?.id.trim() ?? '';
    final state = _callSession.state;
    final shouldShow = callId.isNotEmpty &&
        (state == CallState.preparing ||
            state == CallState.joining ||
            state == CallState.connected ||
            state == CallState.reconnecting);

    if (!shouldShow) {
      _nativeOngoingHeartbeat?.cancel();
      _nativeOngoingHeartbeat = null;
      if (_nativeOngoingCallId.isNotEmpty) {
        await _stopNativeOngoingNotification(_nativeOngoingCallId);
        _nativeOngoingCallId = '';
        _nativeOngoingState = '';
      } else if (!_nativeOngoingStartupCleanupDone) {
        _nativeOngoingStartupCleanupDone = true;
        await _cleanupUnknownNativeOngoingNotification();
      }
      return;
    }

    _nativeOngoingStartupCleanupDone = false;
    final nextState = state.name;
    if (_nativeOngoingCallId == callId && _nativeOngoingState == nextState) {
      return;
    }

    final displayName = _nativeOngoingDisplayName();
    try {
      final started = await _nativeBridgeChannel.invokeMethod<bool>(
        'startOngoingCallNotification',
        <String, Object?>{
          'callId': callId,
          'displayName': displayName,
          'state': nextState,
          ..._forEndingWhenClosed(),
        },
      );
      if (started != true) return;
      _nativeOngoingCallId = callId;
      _nativeOngoingState = nextState;
      _nativeOngoingHeartbeat ??= Timer.periodic(
        const Duration(seconds: 20),
        (_) => _refreshNativeOngoing(),
      );
      CallLatencyTracker.trace(
        'native_call.ongoing_started',
        callId: callId,
        actorRole: _callSession.iAmCaller ? 'caller' : 'callee',
        extra: <String, Object?>{'state': nextState},
      );
    } catch (e) {
      debugPrint(
        'Native ongoing notification start failed for '
        '${AppLog.safeId(callId)}: ${e.runtimeType}',
      );
    }
  }

  /// What Android needs to end this call by itself when the app is swiped
  /// away: nothing of Flutter is left then.
  Map<String, Object?> _forEndingWhenClosed() => <String, Object?>{
        'uid': FirestoreService.safeUidOrNull() ?? '',
        'talkSeconds': _callSession.talkSeconds,
      };

  Future<void> _refreshNativeOngoing() async {
    final callId = _nativeOngoingCallId;
    if (callId.isEmpty || _callSession.callDocRef?.id.trim() != callId) {
      _scheduleNativeOngoingSync();
      return;
    }
    try {
      await _nativeBridgeChannel.invokeMethod<bool>(
        'refreshOngoingCall',
        <String, Object?>{'callId': callId, ..._forEndingWhenClosed()},
      );
    } catch (_) {
      // The next refresh tries again.
    }
  }

  Future<void> _stopNativeOngoingNotification(String callId) async {
    final safeCallId = callId.trim();
    if (safeCallId.isEmpty) return;

    try {
      await _nativeBridgeChannel.invokeMethod<void>(
        'stopOngoingCallNotification',
        <String, Object?>{'callId': safeCallId},
      );
      CallLatencyTracker.trace(
        'native_call.ongoing_stopped',
        callId: safeCallId,
        actorRole: 'participant',
      );
    } catch (_) {
      // Best-effort native notification cleanup.
    }
  }

  Future<void> _cleanupUnknownNativeOngoingNotification() async {
    try {
      await _nativeBridgeChannel.invokeMethod<void>(
        'stopOngoingCallNotification',
        <String, Object?>{'callId': ''},
      );
    } catch (_) {
      // Best-effort stale foreground service cleanup.
    }
  }

  Future<void> _cancelNativeIncomingNotification(String callId) async {
    final safeCallId = callId.trim();
    if (safeCallId.isEmpty) return;

    try {
      await _nativeBridgeChannel.invokeMethod<void>(
        'cancelIncomingCallNotification',
        <String, Object?>{'callId': safeCallId},
      );
    } catch (_) {
      // Best-effort native notification cleanup.
    }
  }

  /// Rings and vibrates while the in-app incoming card is showing. If the
  /// person leaves the app, Android rings on with its own call alert.
  Future<void> startInAppRing(
    String callId, {
    required String callerName,
    required int expiresAtMs,
  }) =>
      _sendInAppRing('startInAppRing', <String, Object?>{
        'callId': callId,
        'callerName': callerName,
        'expiresAtMs': expiresAtMs,
      });

  Future<void> stopInAppRing(String callId) =>
      _sendInAppRing('stopInAppRing', <String, Object?>{'callId': callId});

  Future<void> _sendInAppRing(String method, Map<String, Object?> args) async {
    try {
      await _nativeBridgeChannel.invokeMethod<bool>(method, args);
    } catch (_) {
      // Not Android: the card is shown without a sound.
    }
  }

  /// The microphone has to be allowed before answering, and Android can only
  /// ask for it on an unlocked phone.
  Future<bool> _microphoneReadyToAnswer() async {
    if (await PermissionsService.microphoneAllowed()) return true;
    try {
      final unlocked = await _nativeBridgeChannel
          .invokeMethod<bool>('unlockForCall')
          .timeout(
            const Duration(seconds: CallTiming.incomingRingTimeoutSeconds),
          );
      if (unlocked != true) return false;
    } on MissingPluginException {
      // Not Android: nothing to unlock.
    } on TimeoutException {
      return false;
    }
    return PermissionsService.requestMicrophone();
  }

  String _nativeOngoingDisplayName() {
    final call = _callSession.call;
    final preferred = _callSession.iAmCaller
        ? _asString(call['calleeName'])
        : _asString(call['callerName']);
    if (preferred.isNotEmpty) return preferred;
    return 'Friendify call';
  }

  bool isSystemIncomingUiActiveFor(String callId) {
    final safe = callId.trim();
    if (safe.isEmpty) return false;

    if (_activeIncomingCallId.trim() == safe) return true;
    if (_activeIncomingCalls.contains(safe)) return true;

    final state = _callStates[safe] ?? '';
    return state == _stateIncomingRinging ||
        state == _stateAccepting ||
        state == _stateAcceptedOpening;
  }

  bool shouldSuppressCustomIncomingOverlay(String callId) {
    final safe = callId.trim();
    if (safe.isEmpty) return false;

    if (_isRecentlyAccepted(safe)) return true;
    if (_callSession.active) return true;
    if (_openingVoiceFromCallkit) return true;
    if (_openingActiveVoiceScreen) return true;
    if (_voiceScreenOpeningCallId == safe) return true;
    if (_voiceScreenVisibleCallId == safe) return true;

    final state = _callStates[safe] ?? '';
    if (_isTerminalState(state)) return true;

    return isSystemIncomingUiActiveFor(safe);
  }

  bool get hasActiveCallContext {
    return _callSession.callDocRef != null ||
        _callSession.active ||
        _openingVoiceFromCallkit ||
        _openingActiveVoiceScreen ||
        _voiceScreenOpeningCallId.isNotEmpty ||
        _voiceScreenVisibleCallId.isNotEmpty ||
        _activeIncomingCallId.isNotEmpty ||
        _activeIncomingCalls.isNotEmpty ||
        _incomingUiOpsInProgress.isNotEmpty ||
        (_pendingShowTimer?.isActive ?? false);
  }

  void markIncomingUiShown(String callId) {
    final safe = callId.trim();
    if (safe.isEmpty) return;

    _activeIncomingCallId = safe;
    _markIncomingState(safe, _stateIncomingRinging);
  }

  void _markIncomingState(String callId, String state) {
    final safe = callId.trim();
    if (safe.isEmpty) return;

    _callStates[safe] = state;
    incomingUiChanges.value++;

    if (state == _stateAccepting || state == _stateAcceptedOpening) {
      _activeIncomingCalls.add(safe);
      return;
    }

    _activeIncomingCalls.remove(safe);
  }

  bool _isTerminalState(String state) {
    return state == _stateDismissed || state == _stateEnded;
  }

  void _markRecentlyAccepted(String callId) {
    final safe = callId.trim();
    if (safe.isEmpty) return;

    _recentlyAcceptedCalls.add(safe);
    _recentAcceptExpiryTimers[safe]?.cancel();
    _recentAcceptExpiryTimers[safe] = Timer(_recentAcceptWindow, () {
      _recentlyAcceptedCalls.remove(safe);
      _recentAcceptExpiryTimers.remove(safe);
    });
  }

  bool _isRecentlyAccepted(String callId) {
    final safe = callId.trim();
    if (safe.isEmpty) return false;
    return _recentlyAcceptedCalls.contains(safe);
  }

  void _clearRecentlyAccepted(String callId) {
    final safe = callId.trim();
    if (safe.isEmpty) return;

    _recentAcceptExpiryTimers[safe]?.cancel();
    _recentAcceptExpiryTimers.remove(safe);
    _recentlyAcceptedCalls.remove(safe);
  }

  bool _shouldIgnoreIncomingUiForCall(String callId) {
    final safe = callId.trim();
    if (safe.isEmpty) return true;

    if (_isRecentlyAccepted(safe)) return true;

    if (_callSession.active) {
      final activeCallId = _callSession.callDocRef?.id.trim() ?? '';
      CallLatencyTracker.trace(
        'call.incoming_skipped_active_call',
        callId: safe,
        actorRole: 'callee',
        extra: <String, Object?>{
          'activeCallId': activeCallId,
          'sameCall': activeCallId == safe,
        },
      );
      return true;
    }

    if (_voiceScreenOpeningCallId == safe ||
        _voiceScreenVisibleCallId == safe) {
      return true;
    }

    final state = _callStates[safe] ?? '';
    if (_isTerminalState(state)) return true;

    return _activeIncomingCalls.contains(safe) || _activeIncomingCallId == safe;
  }

  Future<void> _stopIncomingWatcher() async {
    await _activeIncomingSub?.cancel();
    _activeIncomingSub = null;
  }

  Future<void> disposeForUid(String uid) async {
    final safeUid = uid.trim();
    if (safeUid.isEmpty) return;

    await clearIncomingUi();
  }

  void _cancelPendingShow([String? callId]) {
    final safe = (callId ?? '').trim();

    if (safe.isEmpty || _pendingShowCallId == safe) {
      _pendingShowTimer?.cancel();
      _pendingShowTimer = null;
      _pendingShowCallId = '';
    }
  }

  void _clearPerCallGuards(String callId) {
    final safe = callId.trim();
    if (safe.isEmpty) return;

    _incomingUiOpsInProgress.remove(safe);
    _acceptOpsInProgress.remove(safe);
  }

  Future<void> clearIncomingUi([String? callId]) async {
    final safe = (callId ?? '').trim();

    final pendingNativeCallId = _pendingShowCallId.trim();
    _cancelPendingShow(callId);

    if (safe.isEmpty) {
      final nativeIncomingIds = <String>{
        _activeIncomingCallId.trim(),
        pendingNativeCallId,
        ..._activeIncomingCalls.map((callId) => callId.trim()),
      }..removeWhere((callId) => callId.isEmpty);
      for (final nativeCallId in nativeIncomingIds) {
        await _cancelNativeIncomingNotification(nativeCallId);
      }

      await _stopIncomingWatcher();
      _activeIncomingCallId = '';
      _activeIncomingCalls.clear();
      _callStates.clear();
      _incomingUiOpsInProgress.clear();
      _acceptOpsInProgress.clear();

      for (final id in nativeIncomingIds) {
        _markRingClearedByApp(id);
      }
      try {
        await FlutterCallkitIncoming.endAllCalls();
      } catch (_) {
        // ignore cleanup failure
      }
      return;
    }

    if (_activeIncomingCallId.trim() == safe) {
      await _stopIncomingWatcher();
      _activeIncomingCallId = '';
    }

    await _cancelNativeIncomingNotification(safe);

    _activeIncomingCalls.remove(safe);
    _clearPerCallGuards(safe);

    final currentState = _callStates[safe] ?? '';
    if (!_isTerminalState(currentState)) {
      _callStates.remove(safe);
    }

    _markRingClearedByApp(safe);
    try {
      await FlutterCallkitIncoming.endCall(safe);
    } catch (_) {
      // ignore cleanup failure
    }
  }

  void _markRingClearedByApp(String callId) {
    final safe = callId.trim();
    if (safe.isEmpty) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _ringsClearedByApp.removeWhere(
      (_, atMs) => nowMs - atMs > _ringClearedByAppWindowMs,
    );
    _ringsClearedByApp[safe] = nowMs;
  }

  @visibleForTesting
  bool wasRingClearedByApp(String callId) {
    final atMs = _ringsClearedByApp[callId.trim()];
    if (atMs == null) return false;
    return DateTime.now().millisecondsSinceEpoch - atMs <=
        _ringClearedByAppWindowMs;
  }

  /// Full pages, bottom to top. Boxes and sheets over a page don't count.
  final List<Route<dynamic>> _pages = <Route<dynamic>>[];
  bool _callScreenWasShowing = false;

  /// Which call each open call page belongs to. A finished call's page can
  /// still be open under its rating page when the next call is answered.
  final Map<Route<dynamic>, String> _voicePageCalls =
      <Route<dynamic>, String>{};

  /// Called by the app's route observer for every screen change.
  void onRouteChanged({Route<dynamic>? opened, Route<dynamic>? closed}) {
    final at = closed == null ? -1 : _pages.indexOf(closed);
    if (at >= 0) _pages.removeAt(at);
    _voicePageCalls.remove(closed);
    if (opened is PageRoute) {
      if (opened.settings.name == VoiceCallScreen.routeName) {
        _voicePageCalls[opened] = _callSession.currentCallId;
      }
      at >= 0 ? _pages.insert(at, opened) : _pages.add(opened);
    }
    _onCallScreenMayHaveChanged();
  }

  /// The open call page of this very call, if there is one.
  @visibleForTesting
  Route<dynamic>? voicePageOf(String callId) {
    if (callId.isEmpty) return null;
    for (final page in _pages.reversed) {
      if (_voicePageCalls[page] == callId) return page;
    }
    return null;
  }

  void _onCallScreenMayHaveChanged() {
    if (_callScreenWasShowing != callScreenShowing) _syncCallOverLockScreen();
  }

  /// A call screen is the page on top, and the call is still going.
  @visibleForTesting
  bool get callScreenShowing {
    if (_pages.isEmpty) return false;
    final name = _pages.last.settings.name;
    return name == CallConnectingScreen.routeName ||
        (name == VoiceCallScreen.routeName && _callSession.active);
  }

  /// The one rule for the lock screen: Friendify shows over it only while a
  /// call screen is showing. The moment the call ends, or another page covers
  /// it, the lock screen is back.
  void _syncCallOverLockScreen() {
    final showing = callScreenShowing;
    _callScreenWasShowing = showing;
    Future<void> send() async {
      try {
        await _nativeBridgeChannel.invokeMethod<bool>(
          'setCallOverLockScreen',
          <String, Object?>{'enabled': callScreenShowing},
        );
      } catch (_) {
        // No activity right now: Android turns it off by itself.
      }
    }

    if (!showing) {
      unawaited(send());
      return;
    }
    // Android's own "Connecting…" covers the app until this screen is drawn.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(send()));
    WidgetsBinding.instance.scheduleFrame();
  }

  Map<String, dynamic> safeMap(dynamic value) {
    if (value is Map) {
      return value.map(
        (key, val) => MapEntry(key.toString(), val),
      );
    }
    return <String, dynamic>{};
  }

  String extractCallId(Map<String, dynamic> body) {
    final direct = (body['id'] ?? '').toString().trim();
    if (direct.isNotEmpty) return direct;

    final extra = body['extra'];
    if (extra is Map) {
      final extraCallId = (extra['callId'] ?? '').toString().trim();
      if (extraCallId.isNotEmpty) return extraCallId;
    }

    return '';
  }

  int _expiresAtMsFrom(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is Timestamp) return value.millisecondsSinceEpoch;
    return int.tryParse((value ?? '').toString().trim()) ?? 0;
  }

  /// How long the ring may last: until the call expires on the server, never
  /// longer than the normal ring time. 0 means the call already expired.
  /// Unknown expiry (0) keeps the normal ring time.
  @visibleForTesting
  static int incomingRingDurationMs({
    required int expiresAtMs,
    required int nowMs,
  }) {
    const fullMs = CallTiming.incomingRingTimeoutSeconds * 1000;
    if (expiresAtMs <= 0) return fullMs;
    final leftMs = expiresAtMs - nowMs;
    if (leftMs < 2000) return 0;
    return leftMs > fullMs ? fullMs : leftMs;
  }

  String _asString(dynamic value, {String fallback = ''}) {
    if (value is String) return value.trim();
    return fallback;
  }

  Future<bool> _isStillValidIncomingCall(String callId) async {
    try {
      final myUid = await _waitForSignedInUid();
      if (myUid.isEmpty) return false;

      final snap = await FirebaseFirestore.instance
          .collection('calls')
          .doc(callId)
          .get();
      if (!snap.exists) return false;

      final data = snap.data() ?? <String, dynamic>{};
      final status = _asString(data['status']);
      final calleeId = _asString(data['calleeId']);

      return status == 'ringing' && calleeId == myUid;
    } catch (e) {
      debugPrint('call.incoming_validation_deferred: ${e.runtimeType}');
      return true;
    }
  }

  Future<void> _watchIncomingCall(String callId) async {
    await _stopIncomingWatcher();

    final ref = FirebaseFirestore.instance.collection('calls').doc(callId);

    _activeIncomingSub = ref.snapshots().listen((snap) async {
      final myUid = await _waitForSignedInUid();

      if (!snap.exists) {
        _markIncomingState(callId, _stateEnded);
        await clearIncomingUi(callId);
        return;
      }

      final data = snap.data() ?? <String, dynamic>{};
      final status = _asString(data['status']);
      final calleeId = _asString(data['calleeId']);

      if (calleeId != myUid ||
          status == 'ended' ||
          status == 'rejected' ||
          status.isEmpty) {
        _markIncomingState(callId, _stateEnded);
        await clearIncomingUi(callId);
        return;
      }

      if (status == 'accepted') {
        _markIncomingState(callId, _stateAcceptedOpening);
        await clearIncomingUi(callId);
        return;
      }
    }, onError: (Object error) {
      debugPrint('call.incoming_watch_deferred: ${error.runtimeType}');
    });
  }

  Future<void> _showIncomingCallUi({
    required String callId,
    required String callerName,
    int expiresAtMs = 0,
  }) async {
    final ringMs = incomingRingDurationMs(
      expiresAtMs: expiresAtMs,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    if (ringMs <= 0) {
      debugPrint(
        'call.incoming_ui_skipped_expired callId=${AppLog.safeId(callId)}',
      );
      return;
    }
    final safeCallId = callId.trim();
    final safeCallerName =
        callerName.trim().isEmpty ? 'Someone' : callerName.trim();

    if (safeCallId.isEmpty) return;
    if (_shouldIgnoreIncomingUiForCall(safeCallId)) {
      debugPrint(
        'incoming_ui.deduped_existing_callId '
        'callId=${AppLog.safeId(safeCallId)}',
      );
      debugPrint('call.incoming_ui_deduped');
      return;
    }
    if (_incomingUiOpsInProgress.contains(safeCallId)) {
      debugPrint(
        'incoming_ui.deduped_existing_callId '
        'callId=${AppLog.safeId(safeCallId)}',
      );
      debugPrint('call.incoming_ui_deduped');
      return;
    }

    _incomingUiOpsInProgress.add(safeCallId);
    _markIncomingState(safeCallId, _stateIncomingRinging);

    try {
      final params = CallKitParams(
        id: safeCallId,
        nameCaller: safeCallerName,
        appName: 'Friendify',
        avatar: '',
        handle: 'Friendify audio call',
        type: 0,
        duration: ringMs,
        textAccept: 'Accept',
        textDecline: 'Reject',
        extra: <String, dynamic>{
          'callId': safeCallId,
        },
        missedCallNotification: const NotificationParams(
          showNotification: true,
          isShowCallback: false,
          subtitle: 'Missed call',
          callbackText: 'Call back',
        ),
        callingNotification: const NotificationParams(
          showNotification: false,
          isShowCallback: false,
          subtitle: 'Incoming call',
          callbackText: 'Open',
        ),
        android: const AndroidParams(
          isCustomNotification: true,
          isShowLogo: true,
          ringtonePath: 'system_ringtone_default',
          backgroundColor: '#0F172A',
          backgroundUrl: '',
          actionColor: '#22C55E',
          textColor: '#FFFFFF',
          incomingCallNotificationChannelName: 'Incoming Call',
          missedCallNotificationChannelName: 'Missed Call',
          isShowCallID: false,
        ),
        ios: const IOSParams(
          iconName: 'CallKitLogo',
          handleType: 'generic',
          supportsVideo: false,
          maximumCallGroups: 1,
          maximumCallsPerCallGroup: 1,
          supportsDTMF: false,
          supportsHolding: false,
          supportsGrouping: false,
          supportsUngrouping: false,
          ringtonePath: 'system_ringtone_default',
        ),
      );

      CallLatencyTracker.trace(
        'call.incoming_callkit_show_begin',
        callId: safeCallId,
        actorRole: 'callee',
      );
      debugPrint(
        'incoming_ui.owner=background_native '
        'callId=${AppLog.safeId(safeCallId)}',
      );
      debugPrint(
        'callkit.payload_prepared callIdShort=${AppLog.safeId(safeCallId)}',
      );
      try {
        await FlutterCallkitIncoming.showCallkitIncoming(params);
      } catch (e) {
        CallLatencyTracker.trace(
          'call.incoming_callkit_show_failed',
          callId: safeCallId,
          actorRole: 'callee',
          extra: <String, Object?>{'errorType': e.runtimeType.toString()},
        );
        rethrow;
      }
      _activeIncomingCallId = safeCallId;
      _activeIncomingCalls.add(safeCallId);
      CallLatencyTracker.trace(
        'call.incoming_callkit_show_success',
        callId: safeCallId,
        actorRole: 'callee',
      );
      CallLatencyTracker.trace(
        'call.incoming_notification_shown',
        callId: safeCallId,
        actorRole: 'callee',
      );
      await _watchIncomingCall(safeCallId);
      unawaited(_clearIfIncomingCallInvalidAfterShow(safeCallId));
    } finally {
      _incomingUiOpsInProgress.remove(safeCallId);
    }
  }

  Future<void> _clearIfIncomingCallInvalidAfterShow(String callId) async {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    CallLatencyTracker.trace(
      'call.incoming_validation_begin',
      callId: callId,
      actorRole: 'callee',
    );
    if (!await _isStillValidIncomingCall(callId)) {
      CallLatencyTracker.trace(
        'call.incoming_validation_failed',
        callId: callId,
        actorRole: 'callee',
      );
      _markIncomingState(callId, _stateEnded);
      await clearIncomingUi(callId);
      return;
    }
    CallLatencyTracker.trace(
      'call.incoming_validation_success',
      callId: callId,
      actorRole: 'callee',
    );
  }

  Future<void> showIncomingCallFromMessage(RemoteMessage message) async {
    final data = message.data;
    await showIncomingCallFromPushData(data);
  }

  Future<void> showIncomingCallFromPushData(
    Map<String, dynamic> data,
  ) async {
    final type = (data['type'] ?? '').toString().trim();
    if (type != 'incoming_call') return;

    final callId = (data['callId'] ?? '').toString().trim();
    if (callId.isEmpty) return;
    CallLatencyTracker.trace(
      'call.incoming_fcm_received',
      callId: callId,
      actorRole: 'callee',
    );
    // One ring per call. On Android the phone's own ring screen covers a
    // closed or hidden app, and the in-app card covers an open one, so the
    // plugin's "Callkit" screen is never used.
    if (_isAppInForeground || defaultTargetPlatform == TargetPlatform.android) {
      CallLatencyTracker.trace(
        'call.incoming_foreground_overlay_preferred',
        callId: callId,
        actorRole: 'callee',
      );
      debugPrint(
        'call.incoming_foreground_overlay_preferred '
        'callId=${AppLog.safeId(callId)}',
      );
      debugPrint(
        'incoming_ui.owner=foreground_flutter_overlay '
        'callId=${AppLog.safeId(callId)}',
      );
      return;
    }
    if (_shouldIgnoreIncomingUiForCall(callId)) {
      debugPrint(
        'incoming_ui.deduped_existing_callId '
        'callId=${AppLog.safeId(callId)}',
      );
      debugPrint('call.incoming_ui_deduped');
      return;
    }
    if (_isRecentlyAccepted(callId)) {
      debugPrint(
        'incoming_ui.deduped_existing_callId '
        'callId=${AppLog.safeId(callId)}',
      );
      debugPrint('call.incoming_ui_deduped');
      return;
    }
    if (_pendingShowCallId == callId && _pendingShowTimer != null) {
      debugPrint(
        'incoming_ui.deduped_existing_callId '
        'callId=${AppLog.safeId(callId)}',
      );
      debugPrint('call.incoming_ui_deduped');
      return;
    }

    final callerName = (data['callerName'] ?? 'Someone').toString().trim();

    _cancelPendingShow();
    _pendingShowCallId = callId;
    _markIncomingState(callId, _stateIncomingRinging);
    CallLatencyTracker.trace(
      'call.incoming_push_queued',
      callId: callId,
      actorRole: 'callee',
    );

    _pendingShowTimer = Timer(_incomingShowDebounce, () async {
      final currentPending = _pendingShowCallId;
      _pendingShowTimer = null;
      _pendingShowCallId = '';

      if (currentPending != callId) return;
      if (_isRecentlyAccepted(callId)) {
        debugPrint(
          'incoming_ui.deduped_existing_callId '
          'callId=${AppLog.safeId(callId)}',
        );
        debugPrint('call.incoming_ui_deduped');
        return;
      }
      if (_shouldIgnoreIncomingUiForCall(callId)) {
        debugPrint(
          'incoming_ui.deduped_existing_callId '
          'callId=${AppLog.safeId(callId)}',
        );
        debugPrint('call.incoming_ui_deduped');
        return;
      }

      try {
        await _showIncomingCallUi(
          callId: callId,
          callerName: callerName,
          expiresAtMs: _expiresAtMsFrom(data['expiresAtMs']),
        );
      } catch (e) {
        CallLatencyTracker.trace(
          'call.incoming_callkit_show_failed',
          callId: callId,
          actorRole: 'callee',
          extra: <String, Object?>{'errorType': e.runtimeType.toString()},
        );
        debugPrint('Show CallKit incoming failed: ${e.runtimeType}');
        _markIncomingState(callId, _stateEnded);
        await clearIncomingUi(callId);
      }
    });
  }

  bool get _isAppInForeground {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == AppLifecycleState.resumed;
  }

  bool get _connectingScreenUp => _connectingRoute?.isActive ?? false;

  void _showConnecting(String callId, String callerName) {
    if (_connectingScreenUp) return;
    final nav = rootNavigatorKey.currentState;
    if (nav == null || !nav.mounted) return;

    final name = ValueNotifier<String>(callerName.trim());
    final problem = ValueNotifier<String>('');
    _connectingCallId = callId;
    _connectingProblem = problem;
    final route = PageRouteBuilder<void>(
      settings: const RouteSettings(name: CallConnectingScreen.routeName),
      transitionDuration: Duration.zero,
      reverseTransitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (_, __, ___) => CallConnectingScreen(
        callerName: name,
        problem: problem,
        onEnd: () => _endWhileConnecting(callId),
      ),
      transitionsBuilder: (_, animation, __, child) =>
          FadeTransition(opacity: animation, child: child),
    );
    _connectingRoute = route;
    unawaited(nav.push<void>(route));
    if (callerName.trim().isEmpty) unawaited(_loadConnectingName(callId, name));
  }

  /// Only needed when the call alert didn't bring the caller's name along.
  Future<void> _loadConnectingName(
    String callId,
    ValueNotifier<String> name,
  ) async {
    try {
      if ((await _waitForSignedInUid()).isEmpty) return;
      final snap = await FirebaseFirestore.instance
          .collection('calls')
          .doc(callId)
          .get();
      name.value = _asString(snap.data()?[FirestorePaths.fieldCallerName]);
    } catch (_) {
      // The screen simply keeps its general title.
    }
  }

  /// Says on the connecting screen why the call didn't open, then closes it.
  /// A toast would be hidden once the lock screen is back.
  Future<void> _closeConnectingWith(String callId, String message) async {
    final problem = _connectingProblem;
    if (!_connectingScreenUp ||
        _connectingCallId != callId ||
        problem == null) {
      showAppToast(null, message);
      return;
    }
    problem.value = message;
    await Future<void>.delayed(const Duration(seconds: 2));
    if (_connectingCallId == callId) _hideConnecting();
  }

  void _hideConnecting() {
    final route = _connectingRoute;
    _connectingRoute = null;
    _connectingCallId = '';
    _connectingProblem = null;
    if (route == null || !route.isActive) return;
    final nav = route.navigator;
    if (nav == null) return;
    if (route.isCurrent) {
      nav.pop();
    } else {
      nav.removeRoute(route);
    }
  }

  void _endWhileConnecting(String callId) {
    if (!_endedWhileConnecting.add(callId)) return;
    CallLatencyTracker.trace(
      'call.connecting_end_tap',
      callId: callId,
      actorRole: 'callee',
    );
    // The answer may still be on its way to the server, so the accept flow
    // does the hang-up once it knows where the call stands.
    _hideConnecting();
  }

  /// Closes the connecting screen when the call never opened, and says why.
  Future<void> _finishFailedConnect(String callId) async {
    if (!_connectingScreenUp || _connectingCallId != callId) return;
    if (_callSession.active) {
      // The call is live and another screen already took over.
      _hideConnecting();
      return;
    }
    final sessionStatus = _callSession.status;
    var ended = false;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('calls')
          .doc(callId)
          .get()
          .timeout(const Duration(seconds: 2));
      final status = _asString(snap.data()?[FirestorePaths.fieldStatus]);
      ended = !snap.exists || status == 'ended' || status == 'rejected';
    } catch (_) {
      // Fall through to the general message.
    }
    // End call may have been tapped during that check.
    if (!_connectingScreenUp || _connectingCallId != callId) return;
    await _closeConnectingWith(
      callId,
      connectFailureMessage(callEnded: ended, sessionStatus: sessionStatus),
    );
  }

  @visibleForTesting
  static String connectFailureMessage({
    required bool callEnded,
    required String sessionStatus,
  }) {
    if (callEnded) return 'This call has ended.';
    if (sessionStatus.toLowerCase().contains('microphone')) {
      return 'Allow the microphone to take calls.';
    }
    return 'Call could not connect. Please try again.';
  }

  Future<void> handleAcceptFromCallkit(
    String callId, {
    String callerName = '',
  }) async {
    final safeCallId = callId.trim();
    if (safeCallId.isEmpty) return;
    if (_acceptOpsInProgress.contains(safeCallId)) return;

    if (_hangupRequested.contains(safeCallId)) {
      await handleDeclineFromCallkit(
        safeCallId,
        FirestorePaths.reasonCalleeReject,
      );
      _syncCallOverLockScreen();
      return;
    }

    final currentState = _callStates[safeCallId] ?? '';
    if (currentState == _stateAccepting ||
        currentState == _stateAcceptedOpening) {
      return;
    }

    _acceptOpsInProgress.add(safeCallId);
    CallLatencyTracker.trace(
      'call.accept_tap',
      callId: safeCallId,
      actorRole: 'callee',
    );
    _cancelPendingShow(safeCallId);
    _markIncomingState(safeCallId, _stateAccepting);
    _endedWhileConnecting.remove(safeCallId);
    if (!_callSession.active) _showConnecting(safeCallId, callerName);

    try {
      if (AgoraClientConfig.resolvedAppId.isEmpty) {
        _hideConnecting();
        showAppToast(null, UiCopy.callSetupNotReady);
        if (kDebugMode) {
          debugPrint(AgoraClientConfig.developerRunCommandMessage);
        }
        _markIncomingState(safeCallId, _stateEnded);
        await clearIncomingUi(safeCallId);
        return;
      }

      final myUid = await _waitForSignedInUid();

      if (myUid.isEmpty) {
        _markIncomingState(safeCallId, _stateEnded);
        await clearIncomingUi(safeCallId);
        return;
      }

      final microphoneReady = await _microphoneReadyToAnswer();
      final ended = _endedWhileConnecting.contains(safeCallId);
      if (!microphoneReady || ended) {
        // Tell the caller at once, instead of leaving them ringing.
        await Future.wait(<Future<void>>[
          handleDeclineFromCallkit(
            safeCallId,
            FirestorePaths.reasonCalleeReject,
          ),
          if (!ended)
            _closeConnectingWith(
              safeCallId,
              'Allow the microphone to take calls.',
            ),
        ]);
        return;
      }
      unawaited(CallMicService.instance.startAnswering(safeCallId));

      final acceptResult = await _callRepository.acceptCallById(safeCallId);
      if (acceptResult == null ||
          acceptResult.status != 'accepted' ||
          !acceptResult.canOpenVoiceScreen) {
        final failureReason = acceptResult == null
            ? 'empty_accept_result'
            : acceptResult.status != 'accepted'
                ? 'unexpected_accept_status'
                : 'channel_missing';
        _traceAcceptFailure(
          safeCallId,
          failureReason,
          extra: <String, Object?>{
            'status': acceptResult?.status ?? 'null',
            'channelIdPresent': acceptResult?.channelId.trim().isNotEmpty,
            'tokenPresent': acceptResult?.agoraToken.trim().isNotEmpty,
            'agoraUidPresent': (acceptResult?.agoraUid ?? 0) > 0,
          },
        );
        _markIncomingState(safeCallId, _stateEnded);
        await clearIncomingUi(safeCallId);
        return;
      }

      if (_endedWhileConnecting.contains(safeCallId)) {
        _markIncomingState(safeCallId, _stateEnded);
        await PendingCallEnds.instance.end(
          callId: safeCallId,
          seconds: 0,
          reason: FirestorePaths.reasonUserEnd,
        );
        await clearIncomingUi(safeCallId);
        return;
      }

      _markRecentlyAccepted(safeCallId);
      unawaited(_cleanupOtherRingingCalls(
        acceptedCallId: safeCallId,
        calleeId: myUid,
      ));

      _markIncomingState(safeCallId, _stateAcceptedOpening);
      CallLatencyTracker.trace(
        'call.accept_open_voice_begin',
        callId: safeCallId,
        actorRole: 'callee',
      );
      await openAcceptedCall(
        safeCallId,
        initialChannelId: acceptResult.channelId,
        initialAgoraToken: acceptResult.agoraToken,
        initialAgoraUid: acceptResult.agoraUid,
      );
    } catch (e) {
      final failureReason = _safeAcceptFailureReason(e);
      _traceAcceptFailure(safeCallId, failureReason);
      final networkFailure = failureReason == 'service_unavailable' ||
          failureReason == 'deadline_exceeded' ||
          failureReason == 'timeout';
      final alreadyEnded = e is FirebaseFunctionsException &&
          (e.code == 'not-found' ||
              e.message == 'Only ringing calls can be accepted');
      if (!_endedWhileConnecting.contains(safeCallId)) {
        await _closeConnectingWith(
            safeCallId,
            networkFailure
                ? 'No internet connection. Check your network and try again.'
                : connectFailureMessage(
                    callEnded: alreadyEnded,
                    sessionStatus: '',
                  ));
      }
      _markIncomingState(safeCallId, _stateEnded);
      await clearIncomingUi(safeCallId);
    } finally {
      if (!_isActiveCall(safeCallId)) {
        unawaited(CallMicService.instance.stopRinging(safeCallId));
      }
      await _finishFailedConnect(safeCallId);
      _endedWhileConnecting.remove(safeCallId);
      _acceptOpsInProgress.remove(safeCallId);
      // Also covers an answer that never got as far as a call screen.
      _syncCallOverLockScreen();
    }
  }

  bool _isActiveCall(String callId) =>
      _callSession.active && _callSession.callDocRef?.id == callId;

  String _safeAcceptFailureReason(Object error) {
    if (error is FirebaseFunctionsException) {
      final reason = FirestoreService.functionFailureReason(error);
      if (reason.isNotEmpty) return reason;
      switch (error.code) {
        case 'deadline-exceeded':
          return 'deadline_exceeded';
        case 'unavailable':
          return 'service_unavailable';
        case 'unauthenticated':
          return 'unauthenticated';
        case 'not-found':
          return 'call_not_found';
        case 'failed-precondition':
          return 'failed_precondition';
        default:
          return 'functions_${error.code}';
      }
    }
    if (error is FirebaseException) {
      switch (error.code) {
        case 'unavailable':
          return 'service_unavailable';
        case 'permission-denied':
          return 'permission_denied';
        default:
          return 'firebase_${error.code}';
      }
    }
    if (error is TimeoutException) return 'timeout';
    return 'unexpected_error';
  }

  void _traceAcceptFailure(
    String callId,
    String failureReason, {
    Map<String, Object?> extra = const <String, Object?>{},
  }) {
    final safeReason = failureReason.trim().isEmpty
        ? 'unknown'
        : failureReason.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    CallLatencyTracker.trace(
      'call.accept_callable_failed',
      callId: callId,
      actorRole: 'callee',
      extra: <String, Object?>{
        'reason': safeReason,
        ...extra,
      },
    );
    debugPrint('call.accept_callable_failed reason=$safeReason');
  }

  Future<void> _cleanupOtherRingingCalls({
    required String acceptedCallId,
    required String calleeId,
  }) async {
    CallLatencyTracker.trace(
      'call.accept_cleanup_others_begin',
      callId: acceptedCallId,
      actorRole: 'callee',
    );

    try {
      final ringingOthers = await FirebaseFirestore.instance
          .collection('calls')
          .where('calleeId', isEqualTo: calleeId)
          .where('status', isEqualTo: 'ringing')
          .get();

      for (final d in ringingOthers.docs) {
        if (d.id == acceptedCallId) continue;
        try {
          await _callRepository.rejectCallById(
            d.id,
            rejectedReason: 'busy',
          );
        } catch (_) {
          // ignore cleanup failures
        }

        _markIncomingState(d.id, _stateEnded);
        await clearIncomingUi(d.id);
      }
    } finally {
      CallLatencyTracker.trace(
        'call.accept_cleanup_others_success',
        callId: acceptedCallId,
        actorRole: 'callee',
      );
    }
  }

  Future<void> handleDeclineFromCallkit(
    String callId,
    String reason,
  ) async {
    final safeCallId = callId.trim();
    if (safeCallId.isEmpty) return;

    if (reason == FirestorePaths.reasonCalleeRejectCallkit &&
        wasRingClearedByApp(safeCallId)) {
      debugPrint(
        'call.decline_ignored_ring_cleared_by_app '
        'callId=${AppLog.safeId(safeCallId)}',
      );
      return;
    }

    _markIncomingState(safeCallId, _stateDismissed);
    _clearRecentlyAccepted(safeCallId);

    try {
      await _waitForSignedInUid();
      await FirestoreService.rejectCallById(
        safeCallId,
        rejectedReason: reason,
      );
      await clearIncomingUi(safeCallId);
    } catch (e) {
      debugPrint('Handle decline from CallKit failed: ${e.runtimeType}');
      await clearIncomingUi(safeCallId);
    }
  }

  Future<void> handleTimeoutFromCallkit(String callId) async {
    final safeCallId = callId.trim();
    if (safeCallId.isEmpty) return;

    _markIncomingState(safeCallId, _stateEnded);
    _clearRecentlyAccepted(safeCallId);

    try {
      final ref =
          FirebaseFirestore.instance.collection('calls').doc(safeCallId);
      final snap = await ref.get();

      if (!snap.exists) {
        await clearIncomingUi(safeCallId);
        return;
      }

      final data = snap.data() ?? <String, dynamic>{};
      final status = _asString(data['status']);

      if (status == 'ringing') {
        await _callRepository.rejectCallById(
          safeCallId,
          rejectedReason: 'timeout',
        );
      }

      await clearIncomingUi(safeCallId);
    } catch (e) {
      debugPrint('Handle timeout from CallKit failed: ${e.runtimeType}');
      await clearIncomingUi(safeCallId);
    }
  }

  Future<void> handleEndedFromCallkit(String callId) async {
    final safeCallId = callId.trim();
    if (safeCallId.isEmpty) return;

    final state = _callStates[safeCallId] ?? '';
    if (state == _stateAcceptedOpening || _isRecentlyAccepted(safeCallId)) {
      return;
    }

    _markIncomingState(safeCallId, _stateEnded);

    try {
      final ref =
          FirebaseFirestore.instance.collection('calls').doc(safeCallId);
      final snap = await ref.get();
      if (!snap.exists) {
        await clearIncomingUi(safeCallId);
        return;
      }

      final data = snap.data() ?? <String, dynamic>{};
      final status = _asString(data['status']);

      if (status == 'ringing') {
        CallLatencyTracker.trace(
          'call.callkit_end_ignored_ringing_cleanup_only',
          callId: safeCallId,
          actorRole: 'callee',
        );
      }

      await clearIncomingUi(safeCallId);
    } catch (e) {
      debugPrint('Handle ended from CallKit failed: ${e.runtimeType}');
      await clearIncomingUi(safeCallId);
    }
  }

  Future<bool> _openActiveVoiceScreen({
    String callId = '',
    String source = 'unknown',
  }) async {
    final safeCallId = callId.trim();

    if (_openingActiveVoiceScreen) {
      CallLatencyTracker.trace(
        'call.active_call_reopen_blocked',
        callId: safeCallId,
        actorRole: _callSession.iAmCaller ? 'caller' : 'callee',
        extra: <String, Object?>{
          'source': source,
          'reason': 'open_in_progress',
        },
      );
      return false;
    }
    if (!_callSession.active) {
      if (safeCallId.isNotEmpty) {
        CallLatencyTracker.trace(
          'call.active_call_reopen_blocked',
          callId: safeCallId,
          actorRole: 'participant',
          extra: <String, Object?>{
            'source': source,
            'reason': 'no_active_session',
          },
        );
      }
      return false;
    }
    if (safeCallId.isNotEmpty && _voiceScreenOpeningCallId == safeCallId) {
      CallLatencyTracker.trace(
        'call.active_call_reopen_blocked',
        callId: safeCallId,
        actorRole: _callSession.iAmCaller ? 'caller' : 'callee',
        extra: <String, Object?>{
          'source': source,
          'reason': 'same_call_opening',
        },
      );
      return false;
    }

    final nav = rootNavigatorKey.currentState;
    if (nav == null || !nav.mounted) {
      if (safeCallId.isNotEmpty) {
        CallLatencyTracker.trace(
          'call.active_call_reopen_blocked',
          callId: safeCallId,
          actorRole: _callSession.iAmCaller ? 'caller' : 'callee',
          extra: <String, Object?>{
            'source': source,
            'reason': 'navigator_unavailable',
          },
        );
      }
      return false;
    }

    final openVoicePage = voicePageOf(_callSession.currentCallId);
    if (openVoicePage != null) {
      if (safeCallId.isNotEmpty) {
        _voiceScreenVisibleCallId = safeCallId;
      }
      // Under another page: come back to it, never open a second one.
      if (!identical(_pages.last, openVoicePage)) {
        nav.popUntil((route) => identical(route, openVoicePage));
      }
      CallLatencyTracker.trace(
        'call.active_call_reopen_already_visible',
        callId: safeCallId,
        actorRole: _callSession.iAmCaller ? 'caller' : 'callee',
        extra: <String, Object?>{'source': source},
      );
      return true;
    }

    _openingActiveVoiceScreen = true;
    _voiceScreenOpeningCallId = safeCallId;

    try {
      if (safeCallId.isNotEmpty) {
        _voiceScreenVisibleCallId = safeCallId;
      }

      CallLatencyTracker.trace(
        'call.active_call_reopen_push_begin',
        callId: safeCallId,
        actorRole: _callSession.iAmCaller ? 'caller' : 'callee',
        extra: <String, Object?>{'source': source},
      );

      final voiceRoute = MaterialPageRoute<void>(
        settings: const RouteSettings(name: VoiceCallScreen.routeName),
        builder: (_) => const VoiceCallScreen(),
      );
      final connecting = _connectingRoute;
      final Future<void> routeFuture;
      if (connecting != null && connecting.isActive) {
        // Swap in place, so "Connecting…" simply becomes the live call.
        _connectingRoute = null;
        _connectingCallId = '';
        _connectingProblem = null;
        routeFuture = voiceRoute.popped;
        nav.replace<void>(oldRoute: connecting, newRoute: voiceRoute);
      } else {
        routeFuture = nav.push<void>(voiceRoute);
      }
      CallLatencyTracker.trace(
        'call.active_call_reopen_push_success',
        callId: safeCallId,
        actorRole: _callSession.iAmCaller ? 'caller' : 'callee',
        extra: <String, Object?>{'source': source},
      );

      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 700), () {
          if (_voiceScreenOpeningCallId == safeCallId) {
            _voiceScreenOpeningCallId = '';
          }
          _openingActiveVoiceScreen = false;
        }),
      );
      unawaited(
        routeFuture.whenComplete(() {
          if (_voiceScreenVisibleCallId == safeCallId) {
            _voiceScreenVisibleCallId = '';
          }
          if (_voiceScreenOpeningCallId == safeCallId) {
            _voiceScreenOpeningCallId = '';
          }
          _openingActiveVoiceScreen = false;
        }),
      );
      return true;
    } catch (e) {
      debugPrint('Open active voice screen failed: ${e.runtimeType}');
      CallLatencyTracker.trace(
        'call.active_call_reopen_blocked',
        callId: safeCallId,
        actorRole: _callSession.iAmCaller ? 'caller' : 'callee',
        extra: <String, Object?>{
          'source': source,
          'reason': 'push_failed',
          'errorType': e.runtimeType.toString(),
        },
      );
      _openingActiveVoiceScreen = false;
      _voiceScreenOpeningCallId = '';
      _voiceScreenVisibleCallId = '';
      return false;
    }
  }

  Future<void> openActiveCallScreen({
    String source = 'unknown',
  }) async {
    final callId = _callSession.callDocRef?.id.trim() ?? '';
    if (!_callSession.active || callId.isEmpty) {
      CallLatencyTracker.trace(
        'call.active_call_reopen_blocked',
        callId: callId,
        actorRole: 'participant',
        extra: <String, Object?>{
          'source': source,
          'reason': 'no_active_session',
        },
      );
      return;
    }

    CallLatencyTracker.trace(
      'call.active_call_reopen_begin',
      callId: callId,
      actorRole: _callSession.iAmCaller ? 'caller' : 'callee',
      extra: <String, Object?>{'source': source},
    );

    await _openActiveVoiceScreen(callId: callId, source: source);
  }

  Future<bool> _hangUpIfEndedWhileConnecting(String callId) async {
    if (!_endedWhileConnecting.contains(callId)) return false;
    _markIncomingState(callId, _stateEnded);
    if (_callSession.active && _callSession.callDocRef?.id == callId) {
      await _callSession.endCall(reason: FirestorePaths.reasonUserEnd);
    }
    await clearIncomingUi(callId);
    return true;
  }

  Future<void> openAcceptedCall(
    String callId, {
    String initialChannelId = '',
    String initialAgoraToken = '',
    int initialAgoraUid = 0,
  }) async {
    final safeCallId = callId.trim();
    if (safeCallId.isEmpty) return;
    if (_openingVoiceFromCallkit) return;

    _openingVoiceFromCallkit = true;
    _cancelPendingShow(safeCallId);
    _markIncomingState(safeCallId, _stateAcceptedOpening);
    _markRecentlyAccepted(safeCallId);

    try {
      final ref =
          FirebaseFirestore.instance.collection('calls').doc(safeCallId);
      final myUid = await _waitForSignedInUid();

      if (myUid.isEmpty) {
        _markIncomingState(safeCallId, _stateEnded);
        await clearIncomingUi(safeCallId);
        return;
      }

      final fastChannelId = initialChannelId.trim();
      if (fastChannelId.isNotEmpty) {
        final sameCallAlreadyActive =
            _callSession.active && _callSession.callDocRef?.path == ref.path;

        if (!sameCallAlreadyActive) {
          await _callSession.startOrAttach(
            callDocRef: ref,
            channelId: fastChannelId,
            iAmCaller: false,
            initialAgoraToken: initialAgoraToken,
            initialAgoraUid: initialAgoraUid,
          );
        } else {
          await _callSession.syncWithServer();
        }

        if (await _hangUpIfEndedWhileConnecting(safeCallId)) return;

        if (_callSession.active) {
          await clearIncomingUi(safeCallId);
          CallLatencyTracker.trace(
            'call.accept_open_voice_success',
            callId: safeCallId,
            actorRole: 'callee',
          );
          await _openActiveVoiceScreen(
            callId: safeCallId,
            source: 'accept_fast_path',
          );
          return;
        }
      }

      for (int i = 0; i < 12; i++) {
        final snap = await ref.get();
        if (!snap.exists) {
          _markIncomingState(safeCallId, _stateEnded);
          await clearIncomingUi(safeCallId);
          return;
        }

        final call = snap.data() ?? <String, dynamic>{};
        final status = _asString(call['status']);
        final channelId = _asString(call['channelId']);
        final calleeId = _asString(call['calleeId']);

        if (calleeId != myUid) {
          _markIncomingState(safeCallId, _stateEnded);
          await clearIncomingUi(safeCallId);
          return;
        }

        if (status == 'accepted' && channelId.isNotEmpty) {
          final sameCallAlreadyActive =
              _callSession.active && _callSession.callDocRef?.path == ref.path;

          if (!sameCallAlreadyActive) {
            await _callSession.startOrAttach(
              callDocRef: ref,
              channelId: channelId,
              iAmCaller: false,
              initialAgoraToken: initialAgoraToken,
              initialAgoraUid: initialAgoraUid,
            );
          } else {
            await _callSession.syncWithServer();
          }

          if (await _hangUpIfEndedWhileConnecting(safeCallId)) return;

          if (!_callSession.active) {
            _markIncomingState(safeCallId, _stateEnded);
            await clearIncomingUi(safeCallId);
            return;
          }

          await clearIncomingUi(safeCallId);
          CallLatencyTracker.trace(
            'call.accept_open_voice_success',
            callId: safeCallId,
            actorRole: 'callee',
          );
          await _openActiveVoiceScreen(
            callId: safeCallId,
            source: 'accept_restore_path',
          );
          return;
        }

        if (status == 'ended' || status == 'rejected') {
          _markIncomingState(safeCallId, _stateEnded);
          await clearIncomingUi(safeCallId);
          return;
        }

        await Future.delayed(const Duration(milliseconds: 250));
      }

      _markIncomingState(safeCallId, _stateEnded);
      await clearIncomingUi(safeCallId);
    } catch (e) {
      final failureReason = _safeAcceptFailureReason(e);
      CallLatencyTracker.trace(
        'call.setup_failed',
        callId: safeCallId,
        actorRole: 'callee',
        extra: <String, Object?>{
          'failureReason': failureReason,
          'appIdPresent': AgoraClientConfig.resolvedAppId.isNotEmpty,
          'tokenPresent': initialAgoraToken.trim().isNotEmpty,
          'channelIdPresent': initialChannelId.trim().isNotEmpty,
          'agoraUidPresent': initialAgoraUid > 0,
          'micPermissionResult': 'unknown',
        },
      );
      debugPrint(
        'call.setup_failed '
        'failureReason=$failureReason '
        'appIdPresent=${AgoraClientConfig.resolvedAppId.isNotEmpty} '
        'tokenPresent=${initialAgoraToken.trim().isNotEmpty} '
        'channelIdPresent=${initialChannelId.trim().isNotEmpty} '
        'agoraUidPresent=${initialAgoraUid > 0} '
        'micPermissionResult=unknown',
      );
      _markIncomingState(safeCallId, _stateEnded);
      await clearIncomingUi(safeCallId);
    } finally {
      _openingVoiceFromCallkit = false;
    }
  }

  Future<void> recoverCallFromPushOpen(String callId) async {
    final safeCallId = callId.trim();
    if (safeCallId.isEmpty) return;

    try {
      final ref =
          FirebaseFirestore.instance.collection('calls').doc(safeCallId);
      final snap = await ref.get();
      if (!snap.exists) return;

      final data = snap.data() ?? <String, dynamic>{};
      final status = _asString(data['status']);
      final callerId = _asString(data['callerId']);
      final calleeId = _asString(data['calleeId']);
      final myUid = await _waitForSignedInUid();

      final iAmCaller = callerId == myUid;
      final iAmCallee = calleeId == myUid;
      if (!iAmCaller && !iAmCallee) return;

      if (status == 'accepted') {
        final activeCallId = _callSession.callDocRef?.id.trim() ?? '';
        if (_callSession.active && activeCallId == safeCallId) {
          await openActiveCallScreen(source: 'native_open_call');
          return;
        }

        if (iAmCaller) {
          final channelId = _asString(data['channelId']);
          if (channelId.isEmpty) return;

          await _callSession.startOrAttach(
            callDocRef: ref,
            channelId: channelId,
            iAmCaller: true,
          );
          if (_callSession.active) {
            await openActiveCallScreen(source: 'native_open_call_recovered');
          }
          return;
        }

        _markIncomingState(safeCallId, _stateAcceptedOpening);
        _markRecentlyAccepted(safeCallId);
        await openAcceptedCall(safeCallId);
        return;
      }

      if (status == 'ringing' && iAmCallee) {
        if (_shouldIgnoreIncomingUiForCall(safeCallId)) {
          debugPrint('call.incoming_ui_deduped');
          return;
        }

        final stillValid = await _isStillValidIncomingCall(safeCallId);
        if (!stillValid) {
          _markIncomingState(safeCallId, _stateEnded);
          await clearIncomingUi(safeCallId);
          return;
        }

        // The ring opened Friendify (often over the lock screen). Show
        // Friendify's own incoming screen, not the plugin's call screen.
        // Only watch the call so the ring stops when it is answered or ends.
        debugPrint(
          'incoming_ui.owner=app_overlay_from_ring '
          'callId=${AppLog.safeId(safeCallId)}',
        );
        await _watchIncomingCall(safeCallId);
      }
    } catch (e) {
      debugPrint('Recover call from push open failed: ${e.runtimeType}');
    }
  }
}
