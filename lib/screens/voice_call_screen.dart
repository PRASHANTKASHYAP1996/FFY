import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../core/constants/call_timing.dart';
import '../core/constants/firestore_paths.dart';
import '../core/theme/app_palette.dart';
import '../core/theme/app_type.dart';
import '../repositories/call_repository.dart';
import '../widgets/ui/app_ui.dart';
import '../services/call_session_manager.dart';
import '../services/call_wake_lock_service.dart';
import '../services/firestore_service.dart';
import '../shared/earnings_hold.dart';
import '../shared/wallet_amount_formatter.dart';
import 'chat_conversation_screen.dart';
import 'crisis_help_screen.dart';
import 'rate_call_screen.dart';
import '../shared/app_toast.dart';
import '../shared/call_duration.dart';
import '../shared/user_safety_actions.dart';

class VoiceCallScreen extends StatefulWidget {
  /// End call ignores taps this long after the call screen opens or the app
  /// returns from a system box (like the microphone question).
  static const Duration endTapGuard = Duration(seconds: 1);

  @visibleForTesting
  static bool endTapAllowed(DateTime now, DateTime allowedAt) =>
      !now.isBefore(allowedAt);

  static const String routeName = '/voice-call';

  const VoiceCallScreen({super.key});

  @override
  State<VoiceCallScreen> createState() => _VoiceCallScreenState();
}

class _VoiceCallScreenState extends State<VoiceCallScreen>
    with WidgetsBindingObserver {
  final CallSessionManager _session = CallSessionManager.instance;

  bool _reporting = false;
  bool _uiClosing = false;
  bool _openingChat = false;
  bool _endPressed = false;
  bool _handledEndedFlow = false;
  bool _showingEndedUi = false;
  bool _endedFlowQueued = false;

  // The microphone box's "Only this time" sits where End call appears, so a
  // quick double tap could land on End call. Ignore End call taps for a moment
  // after the screen opens or the app comes back from a system box.
  DateTime _endTapsAllowedAt = DateTime.now().add(VoiceCallScreen.endTapGuard);

  DocumentReference<Map<String, dynamic>>? _lastCallRef;
  bool _lastIAmCaller = false;
  Map<String, dynamic> _lastCallData = <String, dynamic>{};

  bool _navigatorHasPendingTransitions(NavigatorState navigator) {
    final binding = SchedulerBinding.instance;
    return navigator.userGestureInProgress ||
        binding.transientCallbackCount > 0;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(CallWakeLockService.instance.enable('voice_call'));
    _captureSessionSnapshot();
    _session.addListener(_onSessionChanged);
  }

  @override
  void dispose() {
    _session.removeListener(_onSessionChanged);
    WidgetsBinding.instance.removeObserver(this);
    unawaited(CallWakeLockService.instance.release('voice_call'));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _endTapsAllowedAt = DateTime.now().add(VoiceCallScreen.endTapGuard);
    }
    if (!_session.active) return;

    switch (state) {
      case AppLifecycleState.resumed:
        _session.recoverAudioFlow('app_resumed');
        break;
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        break;
    }
  }

  void _captureSessionSnapshot() {
    if (_session.callDocRef != null) {
      _lastCallRef = _session.callDocRef;
    }
    _lastIAmCaller = _session.iAmCaller;
    _lastCallData = Map<String, dynamic>.from(_session.call);
  }

  void _onSessionChanged() {
    if (!mounted) return;

    if (_session.active) {
      _captureSessionSnapshot();

      if (_endPressed && !_session.ending) {
        setState(() => _endPressed = false);
      }
      return;
    }

    if (_handledEndedFlow) return;
    _handledEndedFlow = true;
    _queueEndedFlow();
  }

  void _queueEndedFlow() {
    if (_endedFlowQueued || _showingEndedUi) return;
    _endedFlowQueued = true;

    unawaited(() async {
      try {
        final settled = await _waitForNavigatorToSettle();
        if (!settled || !mounted) {
          _handledEndedFlow = false;
          return;
        }
        await _handleEndedFlow();
      } finally {
        _endedFlowQueued = false;
      }
    }());
  }

  Future<bool> _waitForNavigatorToSettle() async {
    final navigator = Navigator.maybeOf(context);
    if (navigator == null) return false;

    var stableFrames = 0;
    var coveredFrames = 0;
    for (int attempt = 0; attempt < 24; attempt++) {
      if (!mounted) return false;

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
          return mounted && !_navigatorHasPendingTransitions(navigator);
        }
      } else {
        stableFrames = 0;
      }

      // Another page, such as the chat, is fully over this one. Its own
      // animations can go on for ever and must not hold the end of the call.
      final covered = !routeCurrent &&
          routeActive &&
          !navigator.userGestureInProgress &&
          (route?.secondaryAnimation?.isCompleted ?? false);
      coveredFrames = covered ? coveredFrames + 1 : 0;
      if (coveredFrames >= 3) {
        await WidgetsBinding.instance.endOfFrame;
        return mounted;
      }

      await WidgetsBinding.instance.endOfFrame;
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }

    return mounted && !_navigatorHasPendingTransitions(navigator);
  }

  Future<void> _handleEndedFlow() async {
    if (_showingEndedUi) return;
    _showingEndedUi = true;

    final ref = _lastCallRef;
    Map<String, dynamic> finalCall = Map<String, dynamic>.from(_lastCallData);

    if (ref != null) {
      try {
        final snap = await ref.get();
        if (snap.exists) {
          finalCall = snap.data() ?? finalCall;
        }
      } catch (_) {
        // keep cached data if fetch fails
      }
    }

    if (!mounted) return;

    final wasAnswered = _wasAnswered(finalCall);
    final otherName = _otherPartyNameFromCall(finalCall);
    final seconds = talkSecondsFromCall(finalCall);
    final speakerRate =
        _safeInt(finalCall[FirestorePaths.fieldSpeakerRate], fallback: 5);
    // If the call record has no earning rate, use 60% of its price.
    final listenerRate = _safeInt(
      finalCall[FirestorePaths.fieldListenerPayoutRate],
      fallback: listenerEarningPerMinute(speakerRate),
    );
    final speakerCharge =
        _safeInt(finalCall[FirestorePaths.fieldSpeakerCharge]);
    final listenerPayout =
        _safeInt(finalCall[FirestorePaths.fieldListenerPayout]);
    final endedReason = _safeString(finalCall[FirestorePaths.fieldEndedReason]);
    final rejectedReason =
        _safeString(finalCall[FirestorePaths.fieldRejectedReason]);

    // Someone may be typing in the chat over this screen.
    FocusManager.instance.primaryFocus?.unfocus();

    await _showEndedSummarySheet(
      otherName: otherName,
      wasAnswered: wasAnswered,
      seconds: seconds,
      speakerRate: speakerRate,
      listenerRate: listenerRate,
      speakerCharge: speakerCharge,
      listenerPayout: listenerPayout,
      endedReason: endedReason,
      rejectedReason: rejectedReason,
    );

    if (!mounted) return;

    if (ref != null && wasAnswered) {
      try {
        final settled = await _waitForNavigatorToSettle();
        if (!settled || !mounted) return;

        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => RateCallScreen(
              callDocRef: ref,
              iAmCaller: _lastIAmCaller,
            ),
          ),
        );
      } catch (_) {
        // ignore rating open failure
      }
    }

    if (!mounted) return;

    final settled = await _waitForNavigatorToSettle();
    if (!settled || !mounted) return;

    final nav = Navigator.of(context);
    final myPage = ModalRoute.of(context);
    if (myPage != null && !myPage.isCurrent && myPage.isActive) {
      // Leave the chat open, and take only this finished call away.
      nav.removeRoute(myPage);
    } else if (nav.canPop()) {
      nav.pop(true);
    }
  }

  Future<void> _showEndedSummarySheet({
    required String otherName,
    required bool wasAnswered,
    required int seconds,
    required int speakerRate,
    required int listenerRate,
    required int speakerCharge,
    required int listenerPayout,
    required String endedReason,
    required String rejectedReason,
  }) async {
    final fullMinutes = seconds >= 60 ? (seconds ~/ 60) : 0;

    String title;
    String subtitle;

    if (!wasAnswered) {
      title = 'Call not completed';
      subtitle = _humanizeReason(
        rejectedReason.isNotEmpty ? rejectedReason : endedReason,
      );
    } else {
      title = 'Call ended';
      subtitle = 'Your call with $otherName has finished.';
    }

    final amountLabel = _lastIAmCaller
        ? 'Charged: ${formatWalletAmount(speakerCharge)}'
        : 'Earned: ${formatWalletAmount(listenerPayout)}';

    final rateLabel = _lastIAmCaller
        ? 'Rate: ${formatWalletAmount(speakerRate)}/min'
        : 'Rate: ${formatWalletAmount(listenerRate)}/min';

    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      showDragHandle: true,
      backgroundColor: AppPalette.card,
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
                    color: Color(0xFF243440),
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: Color(0xFF5F6C74),
                    fontWeight: FontWeight.w400,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        _summaryRow('Person', otherName),
                        const SizedBox(height: 8),
                        _summaryRow('Duration', _durationLabel(seconds)),
                        const SizedBox(height: 8),
                        _summaryRow(
                          'Billable minutes',
                          wasAnswered ? '$fullMinutes' : '0',
                        ),
                        const SizedBox(height: 8),
                        _summaryRow('Pricing', rateLabel),
                        const SizedBox(height: 8),
                        _summaryRow('Result', amountLabel),
                        if (!wasAnswered) ...[
                          const SizedBox(height: 8),
                          _summaryRow(
                            'Reason',
                            _humanizeReason(
                              rejectedReason.isNotEmpty
                                  ? rejectedReason
                                  : endedReason,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                if (wasAnswered)
                  const Text(
                    'Next step: leave a rating and optional review.',
                    style: TextStyle(
                      color: Color(0xFF16715F),
                      fontWeight: FontWeight.w600,
                    ),
                    textAlign: TextAlign.center,
                  )
                else
                  const Text(
                    'No billing applies because the call was not completed.',
                    style: TextStyle(
                      color: Color(0xFF5F6C74),
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: TextAlign.center,
                  ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: Text(wasAnswered ? 'Continue to Rating' : 'Done'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _summaryRow(String label, String value) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              color: AppPalette.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: AppPalette.textPrimary,
            ),
          ),
        ),
      ],
    );
  }

  bool _wasAnswered(Map<String, dynamic> call) {
    final startedAt = call[FirestorePaths.fieldStartedAt];
    if (startedAt != null) return true;

    final endedSeconds = _safeInt(call[FirestorePaths.fieldEndedSeconds]);
    if (endedSeconds > 0) return true;

    final status = _safeString(call[FirestorePaths.fieldStatus]);
    if (status == FirestorePaths.statusAccepted) return true;

    return false;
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

  String _safeString(dynamic value, {String fallback = ''}) {
    if (value is String) return value.trim();
    return fallback;
  }

  int _safeInt(dynamic value, {int fallback = 0}) {
    if (value is int) return value;
    if (value is num) return value.floor();
    return fallback;
  }

  String _otherPartyName() {
    final call = _session.call;
    return _otherPartyNameFromCall(call);
  }

  String _otherPartyNameFromCall(Map<String, dynamic> call) {
    final callerName = _safeString(
      call[FirestorePaths.fieldCallerName],
      fallback: 'User',
    );
    final calleeName = _safeString(
      call[FirestorePaths.fieldCalleeName],
      fallback: 'Listener',
    );

    if (_lastIAmCaller) {
      return calleeName.isEmpty ? 'Listener' : calleeName;
    }
    return callerName.isEmpty ? 'User' : callerName;
  }

  String _otherPartyId() {
    final call = _session.call;
    final callerId = _safeString(call[FirestorePaths.fieldCallerId]);
    final calleeId = _safeString(call[FirestorePaths.fieldCalleeId]);

    return _session.iAmCaller ? calleeId : callerId;
  }

  Color _statusColor() {
    final safeStatus = _session.status.toLowerCase();

    if (safeStatus.contains('reconnecting')) {
      return const Color(0xFFFFC26B);
    }
    if (_session.remoteConnected) {
      return AppPalette.callSuccess;
    }
    if (safeStatus.contains('failed') ||
        safeStatus.contains('denied') ||
        safeStatus.contains('lost') ||
        safeStatus.contains('ending')) {
      return AppPalette.callDanger;
    }
    return AppPalette.callAccent;
  }

  Widget _callControlButton({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    bool active = false,
  }) {
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton.filled(
            key: key,
            tooltip: label,
            onPressed: onPressed,
            style: IconButton.styleFrom(
              backgroundColor:
                  active ? Colors.white : Colors.white.withValues(alpha: 0.16),
              foregroundColor: active ? AppPalette.blue : Colors.white,
              disabledBackgroundColor: Colors.white.withValues(alpha: 0.08),
              disabledForegroundColor: Colors.white38,
              fixedSize: const Size(54, 54),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            icon: Icon(icon),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xEBFFFFFF),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showSnack(String message) async {
    if (!mounted) return;
    showAppToast(context, message);
  }

  Future<void> _reportBlock() async {
    if (_reporting) return;

    final otherId = _otherPartyId();
    final otherName = _otherPartyName();
    final callId = _session.callDocRef?.id.trim() ?? '';

    if (otherId.isEmpty) {
      await _showSnack(
          'Couldn\'t find this person. Go back and open the chat again.');
      return;
    }

    if (callId.isEmpty) {
      await _showSnack('Couldn\'t find this call. Go back and try again.');
      return;
    }

    final reason = await _reportReasonSheet(context);
    if (!mounted) return;
    if (reason == null || reason.trim().isEmpty) return;

    setState(() => _reporting = true);

    try {
      await FirestoreService.report(
        reportedUserId: otherId,
        callId: callId,
        reason: reason,
      );
      await FirestoreService.blockUser(otherId);

      await _showSnack('Reported & blocked $otherName');
    } catch (_) {
      await _showSnack(
          'Couldn\'t send your report. Check your internet and try again.');
    } finally {
      if (mounted) {
        setState(() => _reporting = false);
      }
    }
  }

  Future<void> _endCall() async {
    if (_endPressed || _session.ending || !_session.active) return;
    if (!VoiceCallScreen.endTapAllowed(DateTime.now(), _endTapsAllowedAt)) {
      return;
    }

    final confirmed = await showAppConfirm(
      context,
      title: 'End this call?',
      body: 'The call will stop for both of you.',
      confirmLabel: 'End call',
      cancelLabel: 'Keep talking',
      danger: true,
    );
    if (!confirmed || !mounted) return;
    if (_endPressed || _session.ending || !_session.active) return;

    setState(() => _endPressed = true);

    try {
      await _session.endCall(
        reason: FirestorePaths.reasonUserEnd,
      );
    } finally {
      if (mounted && _session.active && !_session.ending) {
        setState(() => _endPressed = false);
      }
    }
  }

  Future<void> _closeUiKeepCallRunning() async {
    if (!mounted) return;
    if (_uiClosing) return;

    if (!_session.active) {
      final settled = await _waitForNavigatorToSettle();
      if (!settled || !mounted) return;

      final nav = Navigator.of(context);
      if (nav.canPop()) {
        nav.pop();
      }
      return;
    }

    _uiClosing = true;
    try {
      final settled = await _waitForNavigatorToSettle();
      if (!settled || !mounted) return;

      final nav = Navigator.of(context);
      if (nav.canPop()) {
        nav.pop();
      }
    } finally {
      _uiClosing = false;
    }
  }

  /// Opens the chat with the person on this call, over the running call.
  Future<void> _openChat() async {
    if (_openingChat || _uiClosing || !_session.active) return;
    final call = _session.call;
    final callerId = _safeString(call[FirestorePaths.fieldCallerId]);
    final calleeId = _safeString(call[FirestorePaths.fieldCalleeId]);
    if (callerId.isEmpty || calleeId.isEmpty) {
      await _showSnack('Your chat is not ready yet. Please try again.');
      return;
    }

    _openingChat = true;
    try {
      var speakerId = callerId;
      var listenerId = calleeId;
      var iAmListener = !_session.iAmCaller;
      try {
        // An older chat may have been started the other way round.
        final repository = CallRepository.instance;
        final chat = await repository
            .getChatSessionByPair(speakerId: callerId, listenerId: calleeId)
            .timeout(const Duration(seconds: 3));
        if (chat['exists'] == true) {
          final direction = repository.resolveSessionDirectionForUser(
            session: chat,
            myUid: _session.iAmCaller ? callerId : calleeId,
            fallbackSpeakerId: callerId,
            fallbackListenerId: calleeId,
          );
          if (direction.isResolved) {
            speakerId = direction.actualSpeakerId;
            listenerId = direction.actualListenerId;
            iAmListener = direction.iAmListener;
          }
        }
      } catch (_) {
        // The chat screen checks again and shows its own Retry.
      }

      if (!mounted || !_session.active) return;
      if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: ChatConversationScreen.routeName),
          builder: (_) => ChatConversationScreen(
            speakerId: speakerId,
            listenerId: listenerId,
            actualListenerId: listenerId,
            iAmListener: iAmListener,
          ),
        ),
      );
    } finally {
      _openingChat = false;
    }
  }

  Future<String?> _reportReasonSheet(BuildContext context) {
    final reasons = <String>[
      kChildSafetyReportReason,
      'Harassment / Abuse',
      'Sexual content / Flirting',
      'Threats / Violence',
      'Scam / Money request',
      'Hate speech',
      'Other',
    ];

    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppPalette.card,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.85,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Report / Block',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF243440),
                  ),
                ),
                const SizedBox(height: 12),
                ...reasons.map((r) {
                  final childSafety = r == kChildSafetyReportReason;
                  return ListTile(
                    leading: Icon(
                      childSafety
                          ? Icons.gpp_maybe_outlined
                          : Icons.flag_outlined,
                      color: childSafety ? kChildSafetyReportColor : null,
                    ),
                    title: Text(
                      r,
                      style: childSafety
                          ? const TextStyle(color: kChildSafetyReportColor)
                          : null,
                    ),
                    onTap: () => Navigator.pop(sheetContext, r),
                  );
                }),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _humanizeReason(String value) {
    final safe = value.trim().toLowerCase();

    switch (safe) {
      case 'timeout':
        return 'Timed out';
      case 'busy':
        return 'User was busy';
      case 'caller_cancel':
        return 'Caller cancelled';
      case 'caller_timeout':
        return 'No answer';
      case 'caller_timeout_cleanup':
        return 'No answer';
      case 'callee_reject':
        return 'Rejected';
      case 'callee_reject_callkit':
        return 'Rejected';
      case 'callkit_ended':
        return 'Ended';
      case 'invalid':
        return 'Invalid call';
      case 'user_end':
        return 'Ended normally';
      case 'connection_lost':
        return 'Connection lost';
      case 'remote_left':
        return 'Other user left';
      case 'server_timeout':
        return 'Timed out';
      case 'stale_timeout':
        return 'Expired';
      case 'credit_limit_reached':
        return 'Credit limit reached';
      case '':
        return 'Call closed';
      default:
        return safe.replaceAll('_', ' ');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _session,
      builder: (_, __) {
        final seconds = _session.seconds;
        final mm = (seconds ~/ 60).toString().padLeft(2, '0');
        final ss = (seconds % 60).toString().padLeft(2, '0');

        final call = _session.call;
        final speakerRate = _safeInt(
          call[FirestorePaths.fieldSpeakerRate],
          fallback: 5,
        );
        final listenerRate = _safeInt(
          call[FirestorePaths.fieldListenerPayoutRate],
          fallback: listenerEarningPerMinute(speakerRate),
        );
        final fullMinutes = _session.fullMinutes(seconds);
        final estCost = _session.iAmCaller ? (fullMinutes * speakerRate) : 0;
        final estEarn = _session.iAmCaller ? 0 : (fullMinutes * listenerRate);

        final otherName = _otherPartyName();
        final statusColor = _statusColor();
        final canEnd = _session.active && !_session.ending && !_endPressed;
        final primaryAmountLabel =
            _session.iAmCaller ? 'Estimated cost' : 'Estimated earning';
        final primaryAmountValue = _session.iAmCaller
            ? formatWalletAmount(estCost)
            : formatWalletAmount(estEarn);
        final rateValue = _session.iAmCaller
            ? '${formatWalletAmount(speakerRate)}/min'
            : '${formatWalletAmount(listenerRate)}/min';

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, result) async {
            if (didPop) return;
            await _closeUiKeepCallRunning();
          },
          child: Scaffold(
            backgroundColor: const Color(0xFF0A3A31),
            appBar: AppBar(
              title: const Text('Voice call'),
              centerTitle: true,
              // The app theme's title style is dark ink; this bar sits on
              // the dark call background.
              titleTextStyle: Theme.of(context)
                  .appBarTheme
                  .titleTextStyle
                  ?.copyWith(color: Colors.white),
              backgroundColor: Colors.transparent,
              elevation: 0,
              foregroundColor: Colors.white,
              systemOverlayStyle: AppPalette.overlayCall,
              leading: IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: _closeUiKeepCallRunning,
              ),
              actions: [
                IconButton(
                  tooltip: 'Crisis Help',
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const CrisisHelpScreen(),
                    ),
                  ),
                  icon: const Icon(Icons.support_agent_rounded),
                ),
                IconButton(
                  tooltip: 'Report / Block',
                  onPressed: _reporting ? null : _reportBlock,
                  icon: const Icon(Icons.report_gmailerrorred_rounded),
                ),
              ],
            ),
            body: Container(
              decoration:
                  const BoxDecoration(gradient: AppPalette.callGradient),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                  child: Column(
                    children: [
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
                                    width: 96,
                                    height: 96,
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color:
                                          Colors.white.withValues(alpha: 0.16),
                                      border: Border.all(
                                        color: Colors.white
                                            .withValues(alpha: 0.30),
                                        width: 2,
                                      ),
                                    ),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: Colors.white
                                            .withValues(alpha: 0.92),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        otherName.isNotEmpty
                                            ? otherName[0].toUpperCase()
                                            : 'U',
                                        style: const TextStyle(
                                          fontSize: 36,
                                          fontWeight: FontWeight.w700,
                                          color: AppPalette.blue,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  Text(
                                    otherName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: AppType.h1
                                        .copyWith(color: Colors.white),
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
                                        _statusLabel(),
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w500,
                                          color: Colors.white
                                              .withValues(alpha: 0.86),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _session.joined ? '$mm:$ss' : '--:--',
                                    style: AppType.numeral.copyWith(
                                      fontSize: 44,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Container(
                                    height: 42,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 18),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.white.withValues(alpha: 0.10),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        for (var i = 0; i < 11; i++)
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 3),
                                            child: Container(
                                              width: 2.5,
                                              height: const <double>[
                                                6, 10, 8, 16, 12, 22, //
                                                12, 16, 8, 10, 6,
                                              ][i],
                                              decoration: BoxDecoration(
                                                color: AppPalette.callSuccess,
                                                borderRadius:
                                                    BorderRadius.circular(2),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.fromLTRB(
                                        18, 16, 18, 14),
                                    decoration: AppPalette.callCardDecoration(
                                        radius: 20),
                                    child: Column(
                                      children: [
                                        IntrinsicHeight(
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: _callStat(
                                                  'Rate',
                                                  rateValue,
                                                ),
                                              ),
                                              Container(
                                                width: 1,
                                                color: Colors.white
                                                    .withValues(alpha: 0.18),
                                              ),
                                              Expanded(
                                                child: _callStat(
                                                  primaryAmountLabel,
                                                  primaryAmountValue,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        Text(
                                          _session.iAmCaller
                                              ? 'Billing starts after ${CallTiming.billingGraceSeconds} seconds. After that, only full minutes are charged.'
                                              : 'Earnings start after ${CallTiming.billingGraceSeconds} seconds. After that, only full minutes are counted.',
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
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      // Outside the scrolling part, so no phone can hide them.
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _callControlButton(
                            icon: _session.micMuted
                                ? Icons.mic_off_rounded
                                : Icons.mic_rounded,
                            label: _session.micMuted ? 'Unmute' : 'Mute',
                            active: _session.micMuted,
                            onPressed: () =>
                                _session.setMicMuted(!_session.micMuted),
                          ),
                          _callControlButton(
                            icon: _session.speakerOn
                                ? Icons.volume_up_rounded
                                : Icons.hearing_rounded,
                            label: _session.speakerOn ? 'Speaker' : 'Earpiece',
                            active: _session.speakerOn,
                            onPressed: () =>
                                _session.setSpeakerOn(!_session.speakerOn),
                          ),
                          _callControlButton(
                            icon: Icons.chat_bubble_rounded,
                            label: 'Chat',
                            onPressed: _openChat,
                          ),
                          _callControlButton(
                            key: const ValueKey('voice_fix_sound'),
                            icon: Icons.graphic_eq_rounded,
                            label: 'Fix sound',
                            onPressed: () =>
                                _session.recoverAudioFlow('voice_screen_sync'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(56),
                          backgroundColor: const Color(0xFFC8363B),
                          foregroundColor: Colors.white,
                          disabledBackgroundColor:
                              Colors.white.withValues(alpha: 0.14),
                          shape: const StadiumBorder(),
                        ),
                        onPressed: canEnd ? _endCall : null,
                        icon: const Icon(Icons.call_end_rounded),
                        label: Text(
                          _session.ending || _endPressed
                              ? 'Ending...'
                              : 'End call',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white.withValues(alpha: 0.86),
                          minimumSize: const Size.fromHeight(48),
                        ),
                        onPressed: _closeUiKeepCallRunning,
                        child: const Text('Go back and keep the call running'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Plain-language call status for the person on the call.
  String _statusLabel() {
    if (_session.ending || _endPressed) return 'Ending call';
    if (_session.reconnectRemaining > 0) {
      return 'Reconnecting, ${_session.reconnectRemaining}s left';
    }
    final connected = _session.remoteUid != 0 || _session.remoteConnected;
    if (_session.joined && connected) return 'Connected';
    if (_session.status == FirestorePaths.statusRinging) return 'Ringing';
    return 'Connecting';
  }

  Widget _callStat(String label, String value) {
    return Column(
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: Colors.white.withValues(alpha: 0.9),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppType.numeral.copyWith(fontSize: 20, color: Colors.white),
        ),
      ],
    );
  }
}
