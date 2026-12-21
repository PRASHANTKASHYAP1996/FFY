import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_palette.dart';
import '../repositories/wallet_repository.dart';
import '../repositories/user_repository.dart';
import '../services/call_session_manager.dart';
import '../shared/models/app_user_model.dart';
import '../shared/models/call_model.dart';
import '../shared/earnings_hold.dart';
import '../shared/wallet_amount_formatter.dart';
import '../widgets/withdraw_sheet.dart';
import 'voice_call_screen.dart';

class EarningsScreen extends StatelessWidget {
  const EarningsScreen({super.key});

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

  String _durationLabel(int seconds) {
    final safeSeconds = seconds < 0 ? 0 : seconds;
    if (safeSeconds < 60) return 'Under 60s (Free)';
    final fullMinutes = safeSeconds ~/ 60;
    return '$fullMinutes min';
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
          padding: const EdgeInsets.all(14),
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
                        color: AppPalette.textPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'With $otherName - $safeStateLabel',
                      style: const TextStyle(
                        color: AppPalette.textSecondary,
                        fontWeight: FontWeight.w400,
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
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: safeStateColor.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: safeStateColor.withValues(alpha: 0.30),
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

  Widget _callCard(CallModel call) {
    final callerName =
        call.callerName.trim().isEmpty ? 'Unknown' : call.callerName.trim();
    final payout = call.listenerPayout;
    final settlementDone = call.settled || call.listenerCredited;
    final settlementColor = payout <= 0
        ? AppPalette.textSecondary
        : settlementDone
            ? AppPalette.online
            : const Color(0xFFF59E0B);

    final settlementLabel = payout <= 0
        ? 'Free'
        : settlementDone
            ? 'Credited'
            : 'Pending';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: AppPalette.cardDecoration(radius: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  callerName,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppPalette.textPrimary,
                  ),
                ),
              ),
              Text(
                formatSignedWalletAmount(payout),
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: settlementColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Duration: ${_durationLabel(call.endedSeconds)}',
            style: const TextStyle(
              color: AppPalette.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: settlementColor.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: settlementColor.withValues(alpha: 0.24),
              ),
            ),
            child: Text(
              settlementLabel,
              style: TextStyle(
                color: settlementColor,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = CallSessionManager.instance;
    final walletRepository = WalletRepository.instance;
    final userRepository = UserRepository.instance;

    return StreamBuilder<AppUserModel?>(
      stream: userRepository.watchMe(),
      builder: (_, userSnap) {
        if (!userSnap.hasData) {
          return const Scaffold(
            backgroundColor: AppPalette.pageBg,
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final me = userSnap.data!;

        return StreamBuilder<List<CallModel>>(
          stream: walletRepository.watchMyListenerCalls(limit: 100),
          builder: (_, callsSnap) {
            final allCalls = callsSnap.data ?? const <CallModel>[];
            final endedCalls = walletRepository.endedCalls(allCalls);

            final freeCalls = walletRepository.freeCalls(endedCalls).length;
            final paidCalls = walletRepository.paidCalls(endedCalls).length;
            final settledCalls =
                endedCalls.where((e) => e.settled || e.listenerCredited).length;

            return StreamBuilder<List<Map<String, dynamic>>>(
              stream: walletRepository.watchMyTransactions(limit: 100),
              builder: (_, txSnap) {
                return StreamBuilder<List<Map<String, dynamic>>>(
                  stream: walletRepository.watchMyWithdrawals(limit: 50),
                  builder: (_, wdSnap) {
                    final held = heldEarnings(
                      transactions:
                          txSnap.data ?? const <Map<String, dynamic>>[],
                      earningsCredits: me.earningsCredits,
                    );
                    final ready = (me.earningsCredits - held).clamp(0, 1 << 31);
                    var paidOut = 0;
                    for (final w
                        in wdSnap.data ?? const <Map<String, dynamic>>[]) {
                      final status = '${w['status'] ?? ''}'.toLowerCase();
                      final amount = w['amount'];
                      if ((status == 'approved' || status == 'paid') &&
                          amount is num) {
                        paidOut += amount.toInt();
                      }
                    }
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
                          title: const Text('Earnings'),
                        ),
                        body: DecoratedBox(
                          decoration:
                              const BoxDecoration(color: AppPalette.pageBg),
                          child: ListView(
                            padding: const EdgeInsets.all(16),
                            children: [
                              _activeCallBanner(context, session),
                              if (session.active) const SizedBox(height: 12),
                              _EarningsHero(
                                amount: formatWalletAmount(ready),
                                onWithdraw: () =>
                                    openWithdrawSheet(context, ready: ready),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: _EarningsStat(
                                      label: 'Unlocking soon',
                                      value: formatWalletAmount(held),
                                      note: 'Ready in $earningsHoldDays days',
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _EarningsStat(
                                      label: 'Paid to you',
                                      value: formatWalletAmount(paidOut),
                                      note: 'Sent to your UPI',
                                    ),
                                  ),
                                ],
                              ),
                              if (endedCalls.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  '${endedCalls.length} calls \u00b7 $paidCalls paid'
                                  ' \u00b7 $freeCalls free \u00b7 $settledCalls settled',
                                  style: const TextStyle(
                                    color: AppPalette.textSecondary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 22),
                              const Text(
                                'Calls you earned from',
                                style: TextStyle(
                                  color: AppPalette.textPrimary,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 10),
                              if (endedCalls.isEmpty)
                                const _EarningsEmpty()
                              else
                                ...endedCalls.take(12).map(_callCard),
                              const SizedBox(height: 16),
                              const _WithdrawHowTo(),
                              const SizedBox(height: 12),
                              const _EarnMore(),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

class _EarningsHero extends StatelessWidget {
  const _EarningsHero({required this.amount, required this.onWithdraw});

  final String amount;
  final VoidCallback onWithdraw;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('earnings_hero'),
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1E8A70), AppPalette.blue, Color(0xFF0A3A31)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'READY TO WITHDRAW',
            style: TextStyle(
              color: AppPalette.callAccent,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            amount,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 34,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          const Text(
            'Earned from calls you took as a listener',
            style: TextStyle(color: AppPalette.callAccent, fontSize: 12),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 38,
            child: FilledButton(
              key: const ValueKey('earnings_withdraw'),
              onPressed: onWithdraw,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: AppPalette.blue,
                padding: const EdgeInsets.symmetric(horizontal: 26),
                shape: const StadiumBorder(),
              ),
              child: const Text(
                'Withdraw',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EarningsStat extends StatelessWidget {
  const _EarningsStat({
    required this.label,
    required this.value,
    required this.note,
  });

  final String label;
  final String value;
  final String note;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppPalette.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: AppPalette.textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              color: AppPalette.textPrimary,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            note,
            style: const TextStyle(
              color: AppPalette.textSecondary,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}

class _EarningsEmpty extends StatelessWidget {
  const _EarningsEmpty();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
      decoration: BoxDecoration(
        color: AppPalette.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppPalette.border),
      ),
      child: const Column(
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: AppPalette.blueTint,
            child: Icon(
              Icons.currency_rupee_rounded,
              color: AppPalette.blue,
              size: 22,
            ),
          ),
          SizedBox(height: 10),
          Text(
            'Your paid calls will show here',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppPalette.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: 4),
          Text(
            'Turn on Receive calls in Settings to earn.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppPalette.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _WithdrawHowTo extends StatelessWidget {
  const _WithdrawHowTo();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: AppPalette.blueWash,
        borderRadius: BorderRadius.circular(18),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'How withdrawals work',
            style: TextStyle(
              color: AppPalette.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'You earn $listenerSharePercent% of every call. New earnings '
            'unlock after $earningsHoldDays days. Withdraw from \u20b9'
            '$minWithdrawalAmount to your UPI ID or bank. Paid every week.',
            style: TextStyle(
              color: AppPalette.textSecondary,
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _EarnMore extends StatelessWidget {
  const _EarnMore();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: AppPalette.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppPalette.border),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Earn more',
            style: TextStyle(
              color: AppPalette.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Good ratings bring followers. More followers unlock higher '
            'prices: \u20b95, \u20b910, \u20b920, \u20b950, up to \u20b9100 a minute.',
            style: TextStyle(
              color: AppPalette.textSecondary,
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}
