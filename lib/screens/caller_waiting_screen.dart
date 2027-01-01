import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../core/constants/call_timing.dart';
import '../core/constants/firestore_paths.dart';
import '../core/theme/app_palette.dart';
import '../core/theme/app_type.dart';
import '../services/call_mic_service.dart';
import '../services/call_session_manager.dart';
import '../services/call_wake_lock_service.dart';
import '../services/firestore_service.dart';
import '../services/pending_call_ends.dart';
import 'voice_call_screen.dart';
import '../shared/wallet_amount_formatter.dart';

class CallerWaitingScreen extends StatefulWidget {
  final DocumentReference<Map<String, dynamic>> callDocRef;
  final String initialAgoraToken;
  final int initialAgoraUid;
  final String initialChannelId;

  const CallerWaitingScreen({
    super.key,
    required this.callDocRef,
    this.initialAgoraToken = '',
    this.initialAgoraUid = 0,
    this.initialChannelId = '',
  });

  @override
  State<CallerWaitingScreen> createState() => _CallerWaitingScreenState();
}

class _CallerWaitingScreenState extends State<CallerWaitingScreen>
    with WidgetsBindingObserver {
  final CallSessionManager _callSession = CallSessionManager.instance;

  Timer? _ticker;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _callSnapshotSub;

  bool _navigatedToCall = false;
  bool _closing = false;
  bool _popDone = false;
  bool _restoring = false;
  bool _showingTerminalSheet = false;
  bool _handledTerminalState = false;
  bool _disposed = false;
  bool _acceptedNavigationQueued = false;
  bool _wasRunning = false;

  int _remainingSeconds = CallTiming.callerWaitingTimeoutSeconds;

  bool _navigatorHasPendingTransitions(NavigatorState navigator) {
    final binding = SchedulerBinding.instance;
    return navigator.userGestureInProgress ||
        binding.transientCallbackCount > 0;
  }

  int _nowMs() => DateTime.now().millisecondsSinceEpoch;

  int _asInt(dynamic value, {int fallback = 0}) {
    if (value is int) return value;
    if (value is num) return value.floor();
    return fallback;
  }

  String _asString(dynamic value, {String fallback = ''}) {
    if (value is String) return value.trim();
    return fallback;
  }

  int _createdAtMs(Map<String, dynamic> call) {
    final createdAtMs = _asInt(call[FirestorePaths.fieldCreatedAtMs]);
    if (createdAtMs > 0) return createdAtMs;

    final createdAt = call[FirestorePaths.fieldCreatedAt];
    if (createdAt is Timestamp) {
      return createdAt.toDate().millisecondsSinceEpoch;
    }

    return 0;
  }

  int _startedAtMs(Map<String, dynamic> call) {
    final startedAt = call[FirestorePaths.fieldStartedAt];
    if (startedAt is Timestamp) {
      return startedAt.toDate().millisecondsSinceEpoch;
    }
    return 0;
  }

  int _endedAtMs(Map<String, dynamic> call) {
    final endedAtMs = _asInt(call[FirestorePaths.fieldEndedAtMs]);
    if (endedAtMs > 0) return endedAtMs;

    final endedAt = call[FirestorePaths.fieldEndedAt];
    if (endedAt is Timestamp) {
      return endedAt.toDate().millisecondsSinceEpoch;
    }
    return 0;
  }

  int _expiresAtMs(Map<String, dynamic> call) {
    final explicitExpiresAtMs = _asInt(call[FirestorePaths.fieldExpiresAtMs]);
    if (explicitExpiresAtMs > 0) return explicitExpiresAtMs;

    final createdAtMs = _createdAtMs(call);
    if (createdAtMs <= 0) return 0;

    return createdAtMs + CallTiming.callerWaitingTimeoutSeconds * 1000;
  }

  int _remainingFromCall(Map<String, dynamic> call) {
    final expiresAtMs = _expiresAtMs(call);
    if (expiresAtMs <= 0) {
      return CallTiming.callerWaitingTimeoutSeconds;
    }

    final left = ((expiresAtMs - _nowMs()) / 1000).ceil();
    return left < 0 ? 0 : left;
  }

  int _bestAcceptedSeconds(Map<String, dynamic> call) {
    final explicitEndedSeconds = _asInt(
      call[FirestorePaths.fieldEndedSeconds],
      fallback: -1,
    );
    final status = _asString(call[FirestorePaths.fieldStatus]);

    if (status == FirestorePaths.statusEnded && explicitEndedSeconds >= 0) {
      return explicitEndedSeconds;
    }

    final startedAtMs = _startedAtMs(call);
    if (startedAtMs <= 0) {
      return _callSession.seconds > 0 ? _callSession.seconds : 0;
    }

    final endedAtMs = _endedAtMs(call);
    if (endedAtMs > 0 && endedAtMs >= startedAtMs) {
      final elapsed = ((endedAtMs - startedAtMs) / 1000).floor();
      final safeElapsed = elapsed < 0 ? 0 : elapsed;
      return safeElapsed > _callSession.seconds
          ? safeElapsed
          : _callSession.seconds;
    }

    final liveElapsed = ((_nowMs() - startedAtMs) / 1000).floor();
    final safeLiveElapsed = liveElapsed < 0 ? 0 : liveElapsed;
    return safeLiveElapsed > _callSession.seconds
        ? safeLiveElapsed
        : _callSession.seconds;
  }

  bool _isExpired(Map<String, dynamic> call) {
    return _remainingFromCall(call) <= 0;
  }

  bool _wasAnswered(Map<String, dynamic> call) {
    final startedAt = call[FirestorePaths.fieldStartedAt];
    if (startedAt != null) return true;

    final endedSeconds = _asInt(call[FirestorePaths.fieldEndedSeconds]);
    if (endedSeconds > 0) return true;

    final status = _asString(call[FirestorePaths.fieldStatus]);
    if (status == FirestorePaths.statusAccepted) return true;

    return false;
  }

  bool _isSameRunningCall() {
    return _callSession.active &&
        _callSession.callDocRef?.path == widget.callDocRef.path;
  }

  bool _isSameTerminalCallAlreadyHandledBySession(Map<String, dynamic> call) {
    final status = _asString(call[FirestorePaths.fieldStatus]);
    if (!_isSameRunningCall()) return false;
    return status == FirestorePaths.statusEnded ||
        status == FirestorePaths.statusRejected;
  }

  bool _shouldHandleTerminal(Map<String, dynamic> call) {
    if (_disposed) return false;
    if (_closing) return false;
    if (_showingTerminalSheet) return false;
    if (_handledTerminalState) return false;
    if (_navigatedToCall) return false;
    if (_acceptedNavigationQueued) return false;
    if (_isSameRunningCall()) return false;
    if (_isSameTerminalCallAlreadyHandledBySession(call)) return false;

    final status = _asString(call[FirestorePaths.fieldStatus]);
    return status == FirestorePaths.statusRejected ||
        status == FirestorePaths.statusEnded;
  }

  String _terminalResultKey({
    required String status,
    required String reason,
  }) {
    final safe = reason.trim().toLowerCase();

    switch (safe) {
      case 'timeout':
      case 'caller_timeout':
      case 'caller_timeout_cleanup':
      case 'server_timeout':
      case 'stale_timeout':
        return 'timed_out';
      case 'busy':
        return 'missed';
      case 'caller_cancel':
      case 'callkit_ended':
        return 'cancelled';
      case 'callee_reject':
      case 'callee_reject_callkit':
        return 'declined';
      case 'insufficient_credits':
      case 'credit_limit_reached':
        return 'insufficient_credits';
      case 'invalid':
      case 'invalid_channel':
      case 'open_call_failed':
      case 'connection_lost':
      case 'remote_left':
        return 'failed';
      case 'user_end':
        return status == FirestorePaths.statusEnded ? 'cancelled' : 'failed';
      case '':
        return status == FirestorePaths.statusRejected ? 'declined' : 'failed';
      default:
        return 'failed';
    }
  }

  String _terminalResultTitle(String key) {
    switch (key) {
      case 'declined':
        return 'Call declined';
      case 'missed':
        return 'Call missed';
      case 'timed_out':
        return 'Call timed out';
      case 'cancelled':
        return 'Call cancelled';
      case 'insufficient_credits':
        return 'Add credits';
      case 'failed':
      default:
        return 'Call could not connect';
    }
  }

  String _terminalResultSubtitle(String key) {
    switch (key) {
      case 'declined':
        return 'Call declined. No charge applied.';
      case 'missed':
        return 'Call missed. No charge applied.';
      case 'timed_out':
        return 'Call timed out. No charge applied.';
      case 'cancelled':
        return 'Call cancelled. No charge applied.';
      case 'insufficient_credits':
        return 'Add credits before starting a call.';
      case 'failed':
      default:
        return 'Call could not connect. No charge applied.';
    }
  }

  String _safeWaitingStatusLabel({
    required String status,
    required bool isSameRunningCall,
  }) {
    if (isSameRunningCall) return 'Call active';
    switch (status) {
      case FirestorePaths.statusRinging:
        return 'Waiting for answer';
      case FirestorePaths.statusAccepted:
        return 'Opening call';
      case FirestorePaths.statusEnded:
      case FirestorePaths.statusRejected:
        return 'Call closed';
      default:
        return 'Preparing call';
    }
  }

  String _durationLabel(int seconds) {
    final safeSeconds = seconds < 0 ? 0 : seconds;

    if (safeSeconds <= 0) return '0s';

    final hours = safeSeconds ~/ 3600;
    final mins = (safeSeconds % 3600) ~/ 60;
    final secs = safeSeconds % 60;

    if (hours > 0) {
      if (secs == 0) return '${hours}h ${mins}m';
      return '${hours}h ${mins}m ${secs}s';
    }

    if (mins > 0) {
      if (secs == 0) return '${mins}m';
      return '${mins}m ${secs}s';
    }

    return '${secs}s';
  }

  Future<bool> _waitForNavigatorToSettle() async {
    final navigator = Navigator.maybeOf(context);
    if (navigator == null) return false;

    var stableFrames = 0;
    for (int attempt = 0; attempt < 24; attempt++) {
      if (!mounted || _disposed) return false;

      final route = ModalRoute.of(context);
      final navigatorBusy = _navigatorHasPendingTransitions(navigator);
      final routeAnimating = (route?.animation?.isAnimating ?? false) ||
          (route?.secondaryAnimation?.isAnimating ?? false);
      final routeCurrent = route?.isCurrent ?? true;
      final routeActive = route?.isActive ?? true;

      if (!navigatorBusy && !routeAnimating && routeCurrent && routeActive) {
        stableFrames += 1;
        if (stableFrames >= 3) {
          await WidgetsBinding.instance.endOfFrame;
          return mounted &&
              !_disposed &&
              !_navigatorHasPendingTransitions(navigator);
        }
      } else {
        stableFrames = 0;
      }

      await WidgetsBinding.instance.endOfFrame;
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }

    return mounted && !_disposed && !_navigatorHasPendingTransitions(navigator);
  }

  void _listenToCallSnapshots() {
    _callSnapshotSub?.cancel();
    _callSnapshotSub = widget.callDocRef.snapshots().listen((snap) {
      final call = snap.data() ?? <String, dynamic>{};
      final nextRemaining = _remainingFromCall(call);
      final status = _asString(
        call[FirestorePaths.fieldStatus],
        fallback: FirestorePaths.statusRinging,
      );

      if (mounted &&
          !_closing &&
          !_disposed &&
          status == FirestorePaths.statusRinging &&
          _remainingSeconds != nextRemaining) {
        setState(() {
          _remainingSeconds = nextRemaining;
        });
      } else {
        _remainingSeconds = nextRemaining;
      }

      if (status == FirestorePaths.statusEnded ||
          status == FirestorePaths.statusRejected) {
        _stopRingingMic();
      }

      unawaited(_handleCallSnapshot(call));
    });
  }

  Future<void> _handleCallSnapshot(Map<String, dynamic> call) async {
    if (!mounted || _disposed || _closing) return;

    final status = _asString(
      call[FirestorePaths.fieldStatus],
      fallback: FirestorePaths.statusRinging,
    );
    final isSameRunningCall = _isSameRunningCall();

    if (_shouldHandleTerminal(call)) {
      _ticker?.cancel();
      await _handleTerminalState(call);
      return;
    }

    if (status == FirestorePaths.statusRinging &&
        !_navigatedToCall &&
        !_acceptedNavigationQueued &&
        _isExpired(call)) {
      await _safeCancel(
        reason: FirestorePaths.reasonCallerTimeout,
      );
      return;
    }

    if (status == FirestorePaths.statusAccepted &&
        !_navigatedToCall &&
        !_acceptedNavigationQueued &&
        !_showingTerminalSheet &&
        !isSameRunningCall) {
      await _openAcceptedCall();
    }
  }

  Future<void> _showTerminalSheet({
    required String title,
    required String subtitle,
    required String cta,
  }) async {
    if (!mounted || _disposed) return;
    if (_showingTerminalSheet) return;

    final settled = await _waitForNavigatorToSettle();
    if (!settled || !mounted || _disposed) return;

    _showingTerminalSheet = true;

    await showModalBottomSheet<void>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      showDragHandle: true,
      backgroundColor: AppPalette.card,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.textPrimary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: AppPalette.textSecondary,
                    fontWeight: FontWeight.w400,
                    height: 1.35,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: Text(cta),
                ),
              ],
            ),
          ),
        );
      },
    );

    _showingTerminalSheet = false;
  }

  Future<void> _handleTerminalState(Map<String, dynamic> call) async {
    if (_handledTerminalState) return;
    if (_acceptedNavigationQueued || _navigatedToCall || _isSameRunningCall()) {
      return;
    }

    _handledTerminalState = true;
    _ticker?.cancel();

    final status = _asString(call[FirestorePaths.fieldStatus]);
    final calleeName = _asString(
      call[FirestorePaths.fieldCalleeName],
      fallback: 'Listener',
    );
    final safeName = calleeName.isEmpty ? 'Listener' : calleeName;
    final wasAnswered = _wasAnswered(call);

    if (status == FirestorePaths.statusRejected && !wasAnswered) {
      final rejectedReason =
          _asString(call[FirestorePaths.fieldRejectedReason]);
      final resultKey = _terminalResultKey(
        status: status,
        reason: rejectedReason,
      );
      await _showTerminalSheet(
        title: _terminalResultTitle(resultKey),
        subtitle: _terminalResultSubtitle(resultKey),
        cta: 'Back',
      );
      await _safePopFalse();
      return;
    }

    if (status == FirestorePaths.statusEnded && !wasAnswered) {
      final endedReason = _asString(call[FirestorePaths.fieldEndedReason]);
      final resultKey = _terminalResultKey(
        status: status,
        reason: endedReason,
      );
      await _showTerminalSheet(
        title: _terminalResultTitle(resultKey),
        subtitle: _terminalResultSubtitle(resultKey),
        cta: 'Back',
      );
      await _safePopFalse();
      return;
    }

    if (status == FirestorePaths.statusEnded && wasAnswered) {
      final seconds = _bestAcceptedSeconds(call);
      final speakerRate = _asInt(
        call[FirestorePaths.fieldSpeakerRate],
        fallback: 5,
      );
      final speakerCharge = _asInt(call[FirestorePaths.fieldSpeakerCharge]);
      final billableMinutes = seconds >= 60 ? (seconds ~/ 60) : 0;

      await _showTerminalSheet(
        title: 'Call finished',
        subtitle:
            'With $safeName\nDuration: ${_durationLabel(seconds)}\nBillable minutes: $billableMinutes\nRate: ₹$speakerRate/min\nCharged: ${formatWalletAmount(speakerCharge)}',
        cta: 'Continue',
      );
      await _safePopFalse();
    }
  }

  void _startTicker() {
    _ticker?.cancel();

    _ticker = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!mounted || _disposed) return;

      if (_closing || _navigatedToCall || _acceptedNavigationQueued) {
        _ticker?.cancel();
        return;
      }

      try {
        final snap = await widget.callDocRef.get();
        final data = snap.data() ?? <String, dynamic>{};
        final status = _asString(data[FirestorePaths.fieldStatus]);

        if (_isSameRunningCall()) {
          _ticker?.cancel();
          return;
        }

        if (status == FirestorePaths.statusAccepted ||
            status == FirestorePaths.statusEnded ||
            status == FirestorePaths.statusRejected) {
          _ticker?.cancel();
          return;
        }

        final nextRemaining = _remainingFromCall(data);

        if (mounted && !_closing && !_disposed) {
          setState(() {
            _remainingSeconds = nextRemaining;
          });
        }

        if (nextRemaining <= 0) {
          _ticker?.cancel();
          await _safeCancel(
            reason: FirestorePaths.reasonCallerTimeout,
          );
        }
      } catch (_) {
        // ignore ticker read failures
      }
    });
  }

  Future<void> _safePopFalse() async {
    if (!mounted || _disposed || _popDone) return;

    final settled = await _waitForNavigatorToSettle();
    if (!settled || !mounted || _disposed || _popDone) return;

    _popDone = true;
    final nav = Navigator.of(context);
    final myPage = ModalRoute.of(context);
    if (myPage != null && !myPage.isCurrent && myPage.isActive) {
      // Something was opened on top: leave that, and take only this page away.
      nav.removeRoute(myPage);
    } else if (nav.canPop()) {
      nav.pop(false);
    }
  }

  /// The call page takes the place of this page, also when something else was
  /// opened on top of it.
  Future<void> _showCallPage() async {
    final nav = Navigator.of(context);
    final myPage = ModalRoute.of(context);
    final callPage = MaterialPageRoute<void>(
      settings: const RouteSettings(name: VoiceCallScreen.routeName),
      builder: (_) => const VoiceCallScreen(),
    );
    if (myPage != null && !myPage.isCurrent && myPage.isActive) {
      final closed = nav.push(callPage);
      nav.removeRoute(myPage);
      await closed;
    } else {
      await nav.pushReplacement(callPage);
    }
  }

  Future<void> _safeCancel({required String reason}) async {
    if (_closing || _disposed) return;
    // Shown at once: without internet the page stays a few seconds longer.
    _setClosing(true);

    _ticker?.cancel();

    if (reason == FirestorePaths.reasonCallerCancel) {
      await _cancelByCaller();
    } else {
      final answered = await _cancelUnanswered(reason);
      if (answered) {
        // Answered in the last second: open the call, don't end it.
        _setClosing(false);
        await _openAcceptedCall();
        return;
      }
    }

    _stopRingingMic();
    await _safePopFalse();
  }

  void _setClosing(bool closing) {
    _closing = closing;
    if (mounted) setState(() {});
  }

  /// The caller doesn't want this call any more. Saved on the phone first, so
  /// it still reaches the server after a moment without internet.
  Future<void> _cancelByCaller() async {
    _stopRingingMic();
    if (_isSameRunningCall()) {
      await _callSession.endCall(reason: FirestorePaths.reasonUserEnd);
      return;
    }
    await PendingCallEnds.instance.end(
      callId: widget.callDocRef.id,
      seconds: 0,
      reason: FirestorePaths.reasonCallerCancel,
      wait: const Duration(seconds: 5),
    );
  }

  /// Nobody answered in time. Returns true if someone did after all. Without
  /// internet the server closes the call by itself.
  Future<bool> _cancelUnanswered(String reason) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      if (_isSameRunningCall()) return true;
      try {
        final snap =
            await widget.callDocRef.get().timeout(const Duration(seconds: 5));
        final data = snap.data() ?? <String, dynamic>{};
        final status = _asString(data[FirestorePaths.fieldStatus]);

        if (status == FirestorePaths.statusAccepted) return true;
        if (status != FirestorePaths.statusRinging) return false;
        await FirestoreService.cancelOutgoingCall(
          callRef: widget.callDocRef,
          reason: reason,
        ).timeout(const Duration(seconds: 10));
      } on FirebaseFunctionsException catch (e) {
        // Refused because it was answered at that very moment: look again.
        if (e.code == 'unavailable' || e.code == 'deadline-exceeded') break;
      } catch (_) {
        break;
      }
    }
    return false;
  }

  void _stopRingingMic() =>
      unawaited(CallMicService.instance.stopRinging(widget.callDocRef.id));

  /// Opens the call page, or shows how the call went if it was over first.
  Future<void> _openAcceptedCall() async {
    _acceptedNavigationQueued = true;
    try {
      await _openVoiceCallIfAccepted();
    } finally {
      _acceptedNavigationQueued = false;
    }
    await _finishIfCallOver();
  }

  /// The call can end while its page is about to open. Its last update was
  /// skipped then, so look again instead of waiting for ever.
  Future<void> _finishIfCallOver() async {
    if (!mounted || _disposed || _closing || _isSameRunningCall()) return;
    try {
      final snap =
          await widget.callDocRef.get().timeout(const Duration(seconds: 5));
      final call = snap.data() ?? <String, dynamic>{};
      if (mounted && _shouldHandleTerminal(call)) {
        await _handleTerminalState(call);
      }
    } catch (_) {
      // The next update of the call shows it.
    }
  }

  void _onSessionChanged() {
    final running = _isSameRunningCall();
    final justStopped = _wasRunning && !running;
    _wasRunning = running;
    if (justStopped && !_navigatedToCall && !_acceptedNavigationQueued) {
      unawaited(_finishIfCallOver());
    }
  }

  /// Back hangs up, the same as Cancel call. Leaving without telling the
  /// server kept the other phone ringing.
  Future<void> _onBack() async {
    if (_closing) {
      // Already cancelling: don't hold the caller here on a slow network.
      await _safePopFalse();
      return;
    }
    if (_acceptedNavigationQueued || _navigatedToCall) return;
    await _safeCancel(reason: FirestorePaths.reasonCallerCancel);
  }

  Future<void> _openVoiceCallIfAccepted() async {
    if (_closing || _disposed) return;
    if (_navigatedToCall) return;

    final sameRunningCall = _isSameRunningCall();
    if (sameRunningCall) {
      if (!mounted) return;

      _ticker?.cancel();
      setState(() => _navigatedToCall = true);

      try {
        final settled = await _waitForNavigatorToSettle();
        if (!settled || !mounted || _disposed) return;
        if (!_isSameRunningCall()) return;

        await _showCallPage();
      } finally {
        if (mounted && !_disposed) {
          _navigatedToCall = false;
        }
      }
      return;
    }

    try {
      final restored = await _callSession.tryRestoreFromCallDoc(
        callDocRef: widget.callDocRef,
        iAmCaller: true,
        initialAgoraToken: widget.initialAgoraToken,
        initialAgoraUid: widget.initialAgoraUid,
        initialChannelId: widget.initialChannelId,
      );

      if (!restored || !mounted || _closing || _disposed) {
        return;
      }

      _ticker?.cancel();
      setState(() => _navigatedToCall = true);

      final settled = await _waitForNavigatorToSettle();
      if (!settled || !mounted || _disposed) return;
      if (!_isSameRunningCall()) return;

      await _showCallPage();
    } catch (_) {
      // ignore
    } finally {
      if (mounted && !_disposed) {
        _navigatedToCall = false;
      }
    }
  }

  Future<void> _tryRestoreAcceptedCallOnResume() async {
    if (_restoring || _disposed) return;
    if (_closing) return;
    if (_navigatedToCall) return;
    if (_isSameRunningCall()) return;

    _restoring = true;
    try {
      final restored = await _callSession.tryRestoreFromCallDoc(
        callDocRef: widget.callDocRef,
        iAmCaller: true,
        initialAgoraToken: widget.initialAgoraToken,
        initialAgoraUid: widget.initialAgoraUid,
        initialChannelId: widget.initialChannelId,
      );

      if (restored && mounted && !_navigatedToCall && !_closing && !_disposed) {
        await _openAcceptedCall();
        return;
      }

      final latestSnap = await widget.callDocRef.get();
      final latestData = latestSnap.data() ?? <String, dynamic>{};
      final latestStatus = _asString(latestData[FirestorePaths.fieldStatus]);

      if ((latestStatus == FirestorePaths.statusEnded ||
              latestStatus == FirestorePaths.statusRejected) &&
          _shouldHandleTerminal(latestData)) {
        await _handleTerminalState(latestData);
      }
    } finally {
      _restoring = false;
    }
  }

  Color _statusColor(String status) {
    switch (status) {
      case FirestorePaths.statusAccepted:
        return AppPalette.callSuccess;
      case FirestorePaths.statusRejected:
      case FirestorePaths.statusEnded:
        return AppPalette.callDanger;
      case FirestorePaths.statusRinging:
      default:
        return AppPalette.callAccent;
    }
  }

  Widget _activeCallBanner() {
    return AnimatedBuilder(
      animation: _callSession,
      builder: (_, __) {
        final isSameCall = _isSameRunningCall();

        if (!isSameCall) {
          return const SizedBox.shrink();
        }

        final calleeName = _asString(
          _callSession.call[FirestorePaths.fieldCalleeName],
          fallback: 'Listener',
        );

        final safeName = calleeName.isEmpty ? 'Listener' : calleeName;
        final mm = (_callSession.seconds ~/ 60).toString().padLeft(2, '0');
        final ss = (_callSession.seconds % 60).toString().padLeft(2, '0');

        return Container(
          padding: const EdgeInsets.all(14),
          decoration: AppPalette.callCardDecoration(),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.call_rounded,
                  color: AppPalette.callSuccess,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Call is running',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'With $safeName - ${_callSession.status}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AppPalette.callAccent,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _callSession.joined
                          ? 'Duration $mm:$ss'
                          : 'Connecting...',
                      style: const TextStyle(
                        color: Color(0xEBFFFFFF),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                onPressed: () async {
                  if (_navigatedToCall || _disposed) return;

                  setState(() => _navigatedToCall = true);
                  try {
                    final settled = await _waitForNavigatorToSettle();
                    if (!settled || !mounted || _disposed) return;
                    if (!_isSameRunningCall()) return;

                    await Navigator.pushReplacement(
                      context,
                      MaterialPageRoute(
                        settings: const RouteSettings(
                          name: VoiceCallScreen.routeName,
                        ),
                        builder: (_) => const VoiceCallScreen(),
                      ),
                    );
                  } finally {
                    if (mounted && !_disposed) {
                      _navigatedToCall = false;
                    }
                  }
                  await _finishIfCallOver();
                },
                child: const Text('Open'),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(CallWakeLockService.instance.enable('caller_waiting'));
    unawaited(CallMicService.instance.startRinging(widget.callDocRef.id));
    _wasRunning = _isSameRunningCall();
    _callSession.addListener(_onSessionChanged);
    _startTicker();
    _listenToCallSnapshots();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tryRestoreAcceptedCallOnResume();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _callSession.removeListener(_onSessionChanged);
    // An answered call takes the microphone over by itself.
    if (!_isSameRunningCall()) _stopRingingMic();
    _callSnapshotSub?.cancel();
    _ticker?.cancel();
    unawaited(CallWakeLockService.instance.release('caller_waiting'));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _tryRestoreAcceptedCallOnResume();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_onBack());
      },
      child: _buildScreen(context),
    );
  }

  Widget _buildScreen(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: widget.callDocRef.snapshots(),
      builder: (_, snap) {
        if (!snap.hasData) {
          return const Scaffold(
            backgroundColor: Color(0xFF0A3A31),
            body: DecoratedBox(
              decoration: BoxDecoration(gradient: AppPalette.callGradient),
              child: Center(
                child: CircularProgressIndicator(
                  color: Colors.white,
                ),
              ),
            ),
          );
        }

        final call = snap.data!.data() ?? <String, dynamic>{};
        final status = _asString(
          call[FirestorePaths.fieldStatus],
          fallback: FirestorePaths.statusRinging,
        );
        final calleeName = _asString(
          call[FirestorePaths.fieldCalleeName],
          fallback: 'Listener',
        );

        final speakerRate = _asInt(
          call[FirestorePaths.fieldSpeakerRate],
          fallback: 5,
        );

        final statusColor = _statusColor(status);
        final safeName = calleeName.isEmpty ? 'Listener' : calleeName;

        final isSameRunningCall = _isSameRunningCall();
        final safeStatusLabel = _safeWaitingStatusLabel(
          status: status,
          isSameRunningCall: isSameRunningCall,
        );

        final canCancel = !_closing &&
            !_navigatedToCall &&
            !_acceptedNavigationQueued &&
            !isSameRunningCall &&
            status == FirestorePaths.statusRinging;

        return Scaffold(
          backgroundColor: const Color(0xFF0A3A31),
          appBar: AppBar(
            title: const Text('Calling'),
            centerTitle: true,
            // The app theme's title style is dark ink; this bar sits on
            // the dark call background.
            titleTextStyle: Theme.of(context)
                .appBarTheme
                .titleTextStyle
                ?.copyWith(color: Colors.white),
            backgroundColor: Colors.transparent,
            foregroundColor: Colors.white,
            systemOverlayStyle: AppPalette.overlayCall,
          ),
          body: DecoratedBox(
            decoration: const BoxDecoration(gradient: AppPalette.callGradient),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                child: Column(
                  children: [
                    _activeCallBanner(),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) =>
                            SingleChildScrollView(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: constraints.maxHeight,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 148,
                                  height: 148,
                                  padding: const EdgeInsets.all(5),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.white.withValues(alpha: 0.16),
                                    border: Border.all(
                                      color:
                                          Colors.white.withValues(alpha: 0.30),
                                      width: 2,
                                    ),
                                  ),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color:
                                          Colors.white.withValues(alpha: 0.92),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      safeName.isNotEmpty
                                          ? safeName[0].toUpperCase()
                                          : 'L',
                                      style: const TextStyle(
                                        fontSize: 54,
                                        fontWeight: FontWeight.w700,
                                        color: AppPalette.blue,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 18),
                                Text(
                                  safeName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style:
                                      AppType.h1.copyWith(color: Colors.white),
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: statusColor,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      safeStatusLabel,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w500,
                                        color: Colors.white
                                            .withValues(alpha: 0.86),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  isSameRunningCall
                                      ? 'Call is active now'
                                      : status == FirestorePaths.statusAccepted
                                          ? 'Call accepted. Opening...'
                                          : 'Cancels automatically in ${_remainingSeconds < 0 ? 0 : _remainingSeconds}s',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.white.withValues(alpha: 0.9),
                                  ),
                                ),
                                const SizedBox(height: 26),
                                Container(
                                  width: double.infinity,
                                  padding:
                                      const EdgeInsets.fromLTRB(18, 16, 18, 16),
                                  decoration:
                                      AppPalette.callCardDecoration(radius: 20),
                                  child: Column(
                                    children: [
                                      Text(
                                        'Rate',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: Colors.white
                                              .withValues(alpha: 0.9),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '₹$speakerRate/min',
                                        style: AppType.numeral.copyWith(
                                          fontSize: 22,
                                          color: Colors.white,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        isSameRunningCall
                                            ? 'Your call is already active. You can reopen the live call screen anytime.'
                                            : status ==
                                                    FirestorePaths
                                                        .statusAccepted
                                                ? 'Please wait while the call screen opens.'
                                                : 'You are charged only if the call connects. When $safeName answers, the call screen opens by itself.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12,
                                          height: 1.4,
                                          color: Colors.white
                                              .withValues(alpha: 0.9),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 8),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                        backgroundColor: const Color(0xFFC8363B),
                        foregroundColor: Colors.white,
                        disabledBackgroundColor:
                            Colors.white.withValues(alpha: 0.14),
                        disabledForegroundColor: Colors.white70,
                        shape: const StadiumBorder(),
                      ),
                      onPressed: canCancel
                          ? () => _safeCancel(
                                reason: FirestorePaths.reasonCallerCancel,
                              )
                          : null,
                      icon:
                          _closing ? null : const Icon(Icons.call_end_rounded),
                      label: Text(
                        _closing ? 'Cancelling...' : 'Cancel call',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
