import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import '../core/theme/app_palette.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_type.dart';
import '../shared/app_toast.dart';
import '../shared/earnings_hold.dart';
import '../shared/wallet_amount_formatter.dart';

/// Opens the withdraw sheet for the earnings that are ready now. Explains
/// instead when withdrawals are closed or the amount is below the minimum.
Future<void> openWithdrawSheet(
  BuildContext context, {
  required int ready,
}) async {
  if (!withdrawalsOpen) {
    showAppToast(
      context,
      'Withdrawals aren\u2019t open yet. We\u2019ll let you know here when they are.',
      kind: AppToastKind.info,
    );
    return;
  }
  if (ready < minWithdrawalAmount) {
    showAppToast(
      context,
      'You can withdraw from ${formatWalletAmount(minWithdrawalAmount)}. '
      'Ready now: ${formatWalletAmount(ready)}.',
      kind: AppToastKind.info,
    );
    return;
  }
  final sent = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: AppPalette.card,
    builder: (_) => WithdrawSheet(amount: ready),
  );
  if (sent == true && context.mounted) {
    showAppToast(
      context,
      'Withdrawal requested. We\u2019ll notify you when it\u2019s paid.',
      kind: AppToastKind.success,
    );
  }
}

/// Asks for the UPI ID to send the money to, and sends the request for the
/// whole ready amount.
class WithdrawSheet extends StatefulWidget {
  const WithdrawSheet({super.key, required this.amount});

  final int amount;

  @override
  State<WithdrawSheet> createState() => _WithdrawSheetState();
}

class _WithdrawSheetState extends State<WithdrawSheet> {
  final _upi = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _upi.dispose();
    super.dispose();
  }

  Map<String, dynamic>? _payout() {
    final upi = _upi.text.trim();
    if (!RegExp(r'^[^\s@]+@[^\s@]+$').hasMatch(upi)) {
      setState(() => _error = 'Enter a UPI ID like name@okaxis.');
      return null;
    }
    return {'payoutMethod': 'upi', 'upiId': upi};
  }

  Future<void> _send() async {
    if (_sending) return;
    final payout = _payout();
    if (payout == null) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('requestWithdrawal_v1')
          .call({
        'amount': widget.amount,
        'note': '',
        'payoutMode': 'manual_test',
        'realMoneyEnabled': false,
        'payoutAccountSnapshot': payout,
      });
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      final message = (e.message ?? '').trim();
      setState(() {
        _sending = false;
        _error = e.code == 'failed-precondition' && message.isNotEmpty
            ? message
            : 'Couldn\u2019t send the request. Try again.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = 'Couldn\u2019t send the request. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final amount = formatWalletAmount(widget.amount);
    return PopScope(
      canPop: !_sending,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            24,
            4,
            24,
            MediaQuery.of(context).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Withdraw $amount', style: AppType.h2),
                const SizedBox(height: 4),
                Text(
                  'Ready: $amount \u00b7 minimum '
                  '${formatWalletAmount(minWithdrawalAmount)}',
                  style: AppType.bodySmall,
                ),
                const SizedBox(height: AppSpace.lg),
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    controller: _upi,
                    keyboardType: TextInputType.emailAddress,
                    enabled: !_sending,
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                    decoration: const InputDecoration(
                      labelText: 'UPI ID',
                      hintText: 'name@okaxis',
                    ),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    _error!,
                    style: const TextStyle(
                      color: Color(0xFFD64550),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpace.md),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('withdraw_request'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, AppSize.buttonLarge),
                    ),
                    onPressed: _sending ? null : _send,
                    child: Text(_sending ? 'Sending\u2026' : 'Request $amount'),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Friendify sends it within 7 days. You\u2019ll get a '
                  'notification when it\u2019s paid.',
                  style: AppType.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
