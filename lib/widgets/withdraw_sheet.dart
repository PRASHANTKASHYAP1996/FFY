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

/// Asks where to send the money (UPI ID, or a bank account) and sends the
/// request for the whole ready amount.
class WithdrawSheet extends StatefulWidget {
  const WithdrawSheet({super.key, required this.amount});

  final int amount;

  @override
  State<WithdrawSheet> createState() => _WithdrawSheetState();
}

class _WithdrawSheetState extends State<WithdrawSheet> {
  final _upi = TextEditingController();
  final _holder = TextEditingController();
  final _account = TextEditingController();
  final _ifsc = TextEditingController();
  bool _bank = false;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _upi.dispose();
    _holder.dispose();
    _account.dispose();
    _ifsc.dispose();
    super.dispose();
  }

  Map<String, dynamic>? _payout() {
    if (!_bank) {
      final upi = _upi.text.trim();
      if (!RegExp(r'^[^\s@]+@[^\s@]+$').hasMatch(upi)) {
        setState(() => _error = 'Enter a UPI ID like name@okaxis.');
        return null;
      }
      return {'payoutMethod': 'upi', 'upiId': upi};
    }
    final holder = _holder.text.trim();
    final account = _account.text.trim();
    final ifsc = _ifsc.text.trim().toUpperCase();
    if (holder.isEmpty || account.isEmpty || ifsc.isEmpty) {
      setState(() => _error = 'Enter the name, account number and IFSC code.');
      return null;
    }
    return {
      'payoutMethod': 'bank',
      'accountHolderName': holder,
      'accountNumber': account,
      'ifsc': ifsc,
    };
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

  Widget _field(
    TextEditingController controller,
    String label,
    String hint, {
    TextInputType? keyboard,
    TextCapitalization caps = TextCapitalization.none,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        keyboardType: keyboard,
        textCapitalization: caps,
        enabled: !_sending,
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        decoration: InputDecoration(labelText: label, hintText: hint),
      ),
    );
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
                if (!_bank)
                  _field(_upi, 'UPI ID', 'name@okaxis',
                      keyboard: TextInputType.emailAddress)
                else ...[
                  _field(_holder, 'Account holder name', 'As on your bank',
                      caps: TextCapitalization.words),
                  _field(_account, 'Account number', '',
                      keyboard: TextInputType.number),
                  _field(_ifsc, 'IFSC code', 'SBIN0001234',
                      caps: TextCapitalization.characters),
                ],
                TextButton(
                  key: const ValueKey('withdraw_switch_method'),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    foregroundColor: AppPalette.blue,
                  ),
                  onPressed: _sending
                      ? null
                      : () => setState(() {
                            _bank = !_bank;
                            _error = null;
                          }),
                  child: Text(
                    _bank
                        ? 'Use a UPI ID instead'
                        : 'Use a bank account instead',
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
