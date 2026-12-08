import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_palette.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_type.dart';
import '../repositories/history_repository.dart';
import '../services/call_session_manager.dart';
import '../widgets/ui/app_ui.dart';
import 'redesign/redesign_shell.dart';
import 'voice_call_screen.dart';

class CallHistoryScreen extends StatefulWidget {
  const CallHistoryScreen({super.key});

  @override
  State<CallHistoryScreen> createState() => _CallHistoryScreenState();
}

class _CallHistoryScreenState extends State<CallHistoryScreen> {
  int _retryToken = 0;

  Color _amountColor({
    required bool isIncoming,
    required int amount,
    required bool isMissed,
    required bool isShortAnswered,
  }) {
    if (isMissed) return const Color(0xFFDC2626);
    if (isShortAnswered) return const Color(0xFFF59E0B);
    if (isIncoming) {
      return AppPalette.online;
    }
    return amount <= 0 ? const Color(0xFFF59E0B) : const Color(0xFFDC2626);
  }

  Color _cardAccentColor(CallHistoryItem item) {
    if (item.isMissed) return const Color(0xFFDC2626);
    if (item.isUnderOneMinuteAnswered) return const Color(0xFFF59E0B);
    if (item.isIncoming) return AppPalette.online;
    return AppPalette.blue;
  }

  Widget _summaryChip(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: AppPalette.blueTint,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: AppPalette.blue.withValues(alpha: 0.22),
        ),
      ),
      child: Text(
        '$label: $value',
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          color: AppPalette.blue,
          fontSize: 12,
        ),
      ),
    );
  }

  String _two(int n) => n.toString().padLeft(2, '0');

  String _monthShort(int month) {
    const months = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return (month >= 1 && month <= 12) ? months[month - 1] : 'Unknown';
  }

  String _dateLabel(int ms) {
    if (ms <= 0) return 'Unknown date';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    if (dt.year == DateTime.now().year) {
      return '${dt.day} ${_monthShort(dt.month)}';
    }
    return '${dt.day} ${_monthShort(dt.month)} ${dt.year}';
  }

  String _timeLabel(int ms) {
    if (ms <= 0) return 'Unknown time';

    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final hour24 = dt.hour;
    final minute = _two(dt.minute);
    final amPm = hour24 >= 12 ? 'PM' : 'AM';
    final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;

    return '$hour12:$minute $amPm';
  }

  String _statusLabelForItem(CallHistoryItem item) {
    if (item.isMissed) {
      final reason = '${item.endedReason} ${item.rejectedReason}'.toLowerCase();
      if (reason.contains('cancel')) return 'Cancelled';
      if (reason.contains('reject') || reason.contains('decline')) {
        return 'Declined';
      }
      if (reason.contains('timeout') || reason.contains('no_answer')) {
        return 'Missed';
      }
      return 'Missed';
    }

    if (item.isPaidCall) {
      return item.isIncoming
          ? (item.listenerCredited ? 'Credited' : 'Pending')
          : 'Paid';
    }

    if (item.isFreeAnsweredCall) return 'Free';
    return item.isIncoming ? 'Received' : 'Completed';
  }

  IconData _directionIconForItem(CallHistoryItem item) {
    if (item.isMissed) {
      return item.isIncoming
          ? Icons.call_missed_rounded
          : Icons.phone_missed_rounded;
    }

    return item.isIncoming
        ? Icons.call_received_rounded
        : Icons.call_made_rounded;
  }

  Widget _historyAvatar(CallHistoryItem item, Color accentColor) {
    final safeName = item.name.trim();
    final initial =
        safeName.isEmpty ? '?' : safeName.substring(0, 1).toUpperCase();

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: AppPalette.blueTint,
          ),
          child: Text(
            initial,
            style: const TextStyle(
              color: AppPalette.blue,
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Positioned(
          right: -2,
          bottom: -2,
          child: Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: AppPalette.card,
              shape: BoxShape.circle,
              border: Border.all(color: AppPalette.card, width: 2),
            ),
            child: Icon(
              _directionIconForItem(item),
              color: accentColor,
              size: 13,
            ),
          ),
        ),
      ],
    );
  }

  Color _callStateColor(CallSessionManager session) {
    switch (session.state) {
      case CallState.connected:
        return AppPalette.online;
      case CallState.reconnecting:
        return const Color(0xFFF59E0B);
      case CallState.failed:
      case CallState.ending:
      case CallState.ended:
        return const Color(0xFFDC2626);
      case CallState.preparing:
      case CallState.joining:
        return AppPalette.blue;
      case CallState.idle:
        return AppPalette.textSecondary;
    }
  }

  String _callStateLabel(CallSessionManager session) {
    switch (session.state) {
      case CallState.preparing:
        return 'Preparing call...';
      case CallState.joining:
        return 'Joining voice channel...';
      case CallState.connected:
        return session.status;
      case CallState.reconnecting:
        return session.status;
      case CallState.ending:
        return 'Ending call...';
      case CallState.ended:
        return 'Call ended';
      case CallState.failed:
        return session.status.isEmpty ? 'Call failed' : session.status;
      case CallState.idle:
        return session.status;
    }
  }

  Widget _statStrip(List<(String, int)> stats) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: AppPalette.cardDecoration(radius: AppRadius.card),
      child: Row(
        children: [
          for (final (i, stat) in stats.indexed) ...[
            if (i > 0)
              Container(width: 1, height: 30, color: AppPalette.divider),
            Expanded(
              child: Column(
                children: [
                  Text(
                    '${stat.$2}',
                    style: AppType.numeral.copyWith(fontSize: 20),
                  ),
                  const SizedBox(height: 2),
                  Text(stat.$1, style: AppType.caption),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _activeCallBanner(
    BuildContext context,
    CallSessionManager session,
  ) {
    return AnimatedBuilder(
      animation: session,
      builder: (_, __) {
        if (!session.active) {
          return const SizedBox.shrink();
        }

        final call = session.call;
        final otherName = session.iAmCaller
            ? (((call['calleeName'] ?? '') as Object)
                    .toString()
                    .trim()
                    .isNotEmpty
                ? (call['calleeName'] as String).trim()
                : 'Listener')
            : (((call['callerName'] ?? '') as Object)
                    .toString()
                    .trim()
                    .isNotEmpty
                ? (call['callerName'] as String).trim()
                : 'User');

        final mm = (session.seconds ~/ 60).toString().padLeft(2, '0');
        final ss = (session.seconds % 60).toString().padLeft(2, '0');
        final safeStateColor = _callStateColor(session);
        final safeStateLabel = _callStateLabel(session);

        final showDuration = session.state == CallState.connected ||
            session.state == CallState.reconnecting;

        return Container(
          decoration: AppPalette.cardDecoration(radius: 20),
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppPalette.online.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.call,
                  color: AppPalette.online,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Call is active',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                        color: AppPalette.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'With $otherName - $safeStateLabel',
                      style: const TextStyle(
                        fontWeight: FontWeight.w500,
                        color: AppPalette.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      showDuration ? 'Duration $mm:$ss' : 'Connecting...',
                      style: const TextStyle(
                        color: AppPalette.textSecondary,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: safeStateColor.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: safeStateColor.withValues(alpha: 0.24),
                        ),
                      ),
                      child: Text(
                        'State: ${session.state.name}',
                        style: TextStyle(
                          color: safeStateColor,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      settings: const RouteSettings(
                        name: VoiceCallScreen.routeName,
                      ),
                      builder: (_) => const VoiceCallScreen(),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _historyCard(
    BuildContext context,
    CallHistoryItem item,
    HistoryRepository historyRepository,
  ) {
    final durationLabel = historyRepository.durationLabelDetailed(item.seconds);
    final dateLabel = _dateLabel(item.endedAtMs);
    final timeLabel = _timeLabel(item.endedAtMs);
    final statusLabel = _statusLabelForItem(item);

    // The amount says it all for paid calls. A call that cost nothing shows
    // its status (Missed, Free, ...) in that spot instead.
    final noCharge = item.amount == 0;
    final amountLabel = noCharge
        ? statusLabel
        : historyRepository.amountLabel(
            isIncoming: item.isIncoming,
            amount: item.amount,
          );

    // Money out reads in ink (as in Wallet); only money in is coloured.
    final amountColor = noCharge
        ? (item.isMissed ? const Color(0xFFD92D20) : AppPalette.textMuted)
        : !item.isIncoming
            ? AppPalette.textPrimary
            : _amountColor(
                isIncoming: item.isIncoming,
                amount: item.amount,
                isMissed: item.isMissed,
                isShortAnswered: item.isUnderOneMinuteAnswered,
              );

    final accentColor = _cardAccentColor(item);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        children: [
          _historyAvatar(item, accentColor),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.title,
                ),
                const SizedBox(height: 2),
                Text(
                  '$dateLabel, $timeLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.bodySmall,
                ),
                const SizedBox(height: 1),
                Text(
                  item.wasAnswered ? durationLabel : 'No answer',
                  style: AppType.caption,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                amountLabel,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: amountColor,
                  fontSize: 15,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              // Listener payouts still say whether they were credited yet.
              if (!noCharge && item.isIncoming && item.isPaidCall) ...[
                const SizedBox(height: 2),
                Text(statusLabel, style: AppType.caption),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _emptyState(CallSessionManager session, BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _activeCallBanner(context, session),
          if (session.active) const SizedBox(height: 12),
          ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - 32).clamp(0, double.infinity),
            ),
            child: const AppEmptyState(
              icon: Icons.history_rounded,
              title: 'No calls yet',
              body: 'Calls you make or receive will show here.',
              action: GoToExploreButton(label: 'Find a listener'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final historyRepository = HistoryRepository.instance;
    final session = CallSessionManager.instance;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppPalette.overlayLight,
      child: Scaffold(
        backgroundColor: AppPalette.pageBg,
        appBar: AppBar(
          elevation: 0,
          scrolledUnderElevation: 0,
          backgroundColor: Colors.transparent,
          foregroundColor: AppPalette.textPrimary,
          surfaceTintColor: Colors.transparent,
          title: const Text('Call history'),
        ),
        body: DecoratedBox(
          decoration: const BoxDecoration(color: AppPalette.pageBg),
          child: StreamBuilder<List<CallHistoryItem>>(
            key: ValueKey<int>(_retryToken),
            stream: historyRepository.watchMyCallHistory(),
            builder: (_, snap) {
              if (snap.hasError && !snap.hasData) {
                return AppErrorState(
                  title: "Couldn't load your calls",
                  onRetry: () => setState(() => _retryToken++),
                );
              }
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }

              final items = snap.data!;

              if (historyRepository.isEmpty(items)) {
                return _emptyState(session, context);
              }

              final missedCount = historyRepository.missedCount(items);
              final shortCount = historyRepository.shortAnsweredCount(items);
              final paidCount = historyRepository.paidCount(items);

              return ListView(
                padding: const EdgeInsets.fromLTRB(
                    AppSpace.gutter, 8, AppSpace.gutter, 24),
                children: [
                  _activeCallBanner(context, session),
                  if (session.active) const SizedBox(height: 12),
                  _statStrip([
                    ('Total', items.length),
                    ('Paid', paidCount),
                    ('Free', shortCount),
                    ('Missed', missedCount),
                  ]),
                  if (session.active) ...[
                    const SizedBox(height: 8),
                    _summaryChip('State', session.state.name),
                  ],
                  const SizedBox(height: AppSpace.xl),
                  const Text('All calls', style: AppType.h2),
                  const SizedBox(height: AppSpace.md),
                  Container(
                    decoration:
                        AppPalette.cardDecoration(radius: AppRadius.card),
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        for (final (i, item) in items.indexed) ...[
                          if (i > 0)
                            const Divider(
                              height: 1,
                              indent: 74,
                              endIndent: 16,
                              color: AppPalette.divider,
                            ),
                          _historyCard(context, item, historyRepository),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
