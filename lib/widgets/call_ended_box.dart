import 'dart:async';

import 'package:flutter/material.dart';

import '../core/constants/firestore_paths.dart';
import '../core/theme/app_palette.dart';
import '../shared/call_duration.dart';
import '../shared/earnings_hold.dart';
import '../shared/wallet_amount_formatter.dart';

/// What both people see when a call is over.
///
/// The server works out the money a few seconds after the call ends, so the
/// amount waits for [updates] instead of showing a ₹0 that is not true.
class CallEndedBox extends StatefulWidget {
  const CallEndedBox({
    super.key,
    required this.call,
    required this.iAmCaller,
    required this.answered,
    required this.otherName,
    required this.reason,
    required this.onDone,
    this.lastSeconds = 0,
    this.updates,
  });

  final Map<String, dynamic> call;
  final Stream<Map<String, dynamic>>? updates;
  final bool iAmCaller;
  final bool answered;
  final String otherName;
  final String reason;
  final VoidCallback onDone;

  /// The time the call screen showed last, until the server has the end.
  final int lastSeconds;

  /// After this long without the amount, the box points to the Wallet.
  static const Duration amountWait = Duration(seconds: 20);

  @override
  State<CallEndedBox> createState() => _CallEndedBoxState();
}

class _CallEndedBoxState extends State<CallEndedBox> {
  late Map<String, dynamic> _call = widget.call;
  StreamSubscription<Map<String, dynamic>>? _updates;
  Timer? _giveUp;
  bool _waitedTooLong = false;

  bool get _settled => _call[FirestorePaths.fieldSettled] == true;

  @override
  void initState() {
    super.initState();
    if (!widget.answered || _settled) return;
    _updates = widget.updates?.listen(
      (call) {
        if (!mounted || call.isEmpty) return;
        setState(() => _call = call);
        if (_settled) _stopWaiting();
      },
      onError: (_) {},
    );
    _giveUp = Timer(CallEndedBox.amountWait, () {
      if (mounted) setState(() => _waitedTooLong = true);
    });
  }

  void _stopWaiting() {
    _giveUp?.cancel();
    unawaited(_updates?.cancel());
  }

  @override
  void dispose() {
    _stopWaiting();
    super.dispose();
  }

  int _int(String field, [int fallback = 0]) {
    final value = _call[field];
    return value is num ? value.floor() : fallback;
  }

  static String durationLabel(int seconds) {
    if (seconds <= 0) return '0s';
    final hours = seconds ~/ 3600;
    final mins = (seconds % 3600) ~/ 60;
    final secs = seconds % 60;
    return [
      if (hours > 0) '${hours}h',
      if (mins > 0 || hours > 0) '${mins}m',
      if (secs > 0) '${secs}s',
    ].join(' ');
  }

  List<Widget> _answeredRows() {
    final seconds = talkSecondsFromCall(_call, untilEnded: widget.lastSeconds);
    final minutes = _settled
        ? _int(FirestorePaths.fieldBilledMinutes, seconds ~/ 60)
        : seconds ~/ 60;
    final callerRate = _int(FirestorePaths.fieldSpeakerRate, 5);
    // If the call record has no earning rate, use 60% of its price.
    final rate = widget.iAmCaller
        ? callerRate
        : _int(
            FirestorePaths.fieldListenerPayoutRate,
            listenerEarningPerMinute(callerRate),
          );
    final amount = _int(
      widget.iAmCaller
          ? FirestorePaths.fieldSpeakerCharge
          : FirestorePaths.fieldListenerPayout,
    );

    return [
      _row('Duration', _value(durationLabel(seconds))),
      _row('Billable minutes', _value('$minutes')),
      _row('Pricing', _value('Rate: ${formatWalletAmount(rate)}/min')),
      _row(
        'Result',
        _settled
            ? _value(
                '${widget.iAmCaller ? 'Charged' : 'Earned'}: '
                '${formatWalletAmount(amount)}',
              )
            : _waitedTooLong
                ? _value('See your Wallet')
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppPalette.blue,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(child: _value('Adding up…')),
                    ],
                  ),
      ),
    ];
  }

  Widget _value(String text) => Text(
        text,
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          color: AppPalette.textPrimary,
        ),
      );

  Widget _row(String label, Widget value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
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
            Expanded(child: value),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final answered = widget.answered;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Only the details scroll, so the button can never be cut off.
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      answered ? 'Call ended' : 'Call not completed',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF243440),
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      answered
                          ? 'Your call with ${widget.otherName} has finished.'
                          : 'The call ended before it connected.',
                      style: const TextStyle(
                        color: Color(0xFF5F6C74),
                        fontWeight: FontWeight.w400,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 14),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Column(
                          children: [
                            _row('Person', _value(widget.otherName)),
                            if (answered)
                              ..._answeredRows()
                            else ...[
                              _row('Reason', _value(widget.reason)),
                              _row('Charge', _value('No charge')),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (answered) ...[
                      const SizedBox(height: 10),
                      const Text(
                        'Next step: leave a rating and optional review.',
                        style: TextStyle(
                          color: Color(0xFF16715F),
                          fontWeight: FontWeight.w600,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: widget.onDone,
              child: Text(answered ? 'Continue to Rating' : 'Done'),
            ),
          ],
        ),
      ),
    );
  }
}
