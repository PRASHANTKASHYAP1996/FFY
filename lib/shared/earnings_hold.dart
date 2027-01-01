import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../core/constants/firestore_paths.dart';

/// Listeners keep 60% of what the caller pays.
const int listenerSharePercent = 60;

/// New call earnings unlock for withdrawal after this many days.
const int earningsHoldDays = 7;

/// Smallest withdrawal Friendify sends.
const int minWithdrawalAmount = 200;

/// Withdrawals are open in debug builds, and in release builds made with
/// --dart-define=FRIENDIFY_WITHDRAWALS=true.
const bool withdrawalsOpen =
    kDebugMode || bool.fromEnvironment('FRIENDIFY_WITHDRAWALS');

/// What a listener earns per minute at a caller price, rounded down like the
/// server does.
int listenerEarningPerMinute(int callerRate) =>
    (callerRate * listenerSharePercent) ~/ 100;

DateTime? _txTime(Object? value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return null;
}

/// Call earnings from the last [earningsHoldDays] days, capped at the
/// earnings balance. Matches the server's withdrawal check.
int heldEarnings({
  required List<Map<String, dynamic>> transactions,
  required int earningsCredits,
  DateTime? now,
}) {
  final cutoff =
      (now ?? DateTime.now()).subtract(const Duration(days: earningsHoldDays));
  var held = 0;
  final heldCalls = <Object?>{};
  for (final tx in transactions) {
    if (tx[FirestorePaths.fieldTransactionType] !=
        FirestorePaths.txTypeCallEarning) {
      continue;
    }
    final at = _txTime(tx[FirestorePaths.fieldTransactionCreatedAt]);
    if (at == null || !at.isAfter(cutoff)) continue;
    final amount = tx[FirestorePaths.fieldTransactionAmount];
    if (amount is num && amount > 0) held += amount.toInt();
    final callId = tx[FirestorePaths.fieldTransactionCallId];
    if (callId is String && callId.isNotEmpty) heldCalls.add(callId);
  }
  // Earnings taken back after a refund aren't waiting any more.
  for (final tx in transactions) {
    if (tx[FirestorePaths.fieldTransactionType] !=
            FirestorePaths.txTypeEarningReversal ||
        !heldCalls.contains(tx[FirestorePaths.fieldTransactionCallId])) {
      continue;
    }
    final amount = tx[FirestorePaths.fieldTransactionAmount];
    if (amount is num && amount < 0) held += amount.toInt();
  }
  if (held < 0) held = 0;
  final safeEarnings = earningsCredits < 0 ? 0 : earningsCredits;
  return held > safeEarnings ? safeEarnings : held;
}
