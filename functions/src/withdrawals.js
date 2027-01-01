const {
  intOr,
} = require("./shared");

function computeWithdrawalUsableBalance({
  credits = 0,
  reservedCredits = 0,
  pendingWithdrawalCredits = 0,
  currentRequestHeldCredits = 0,
}) {
  const safeCredits = Math.max(0, intOr(credits, 0));
  const safeReservedCredits = Math.max(0, intOr(reservedCredits, 0));
  const safePendingWithdrawalCredits = Math.max(
    0,
    intOr(pendingWithdrawalCredits, 0)
  );
  const safeCurrentRequestHeldCredits = Math.max(
    0,
    Math.min(
      safePendingWithdrawalCredits,
      intOr(currentRequestHeldCredits, 0)
    )
  );
  const otherPendingWithdrawalCredits = Math.max(
    0,
    safePendingWithdrawalCredits - safeCurrentRequestHeldCredits
  );

  return Math.max(
    0,
    safeCredits - safeReservedCredits - otherPendingWithdrawalCredits
  );
}

function releaseWithdrawalHoldBalance({
  currentPendingWithdrawalCredits = 0,
  heldCredits = 0,
}) {
  const safePendingWithdrawalCredits = Math.max(
    0,
    intOr(currentPendingWithdrawalCredits, 0)
  );
  const safeHeldCredits = Math.max(0, intOr(heldCredits, 0));
  return Math.max(0, safePendingWithdrawalCredits - safeHeldCredits);
}

function txMillis(value) {
  if (!value) return 0;
  if (typeof value.toMillis === "function") return value.toMillis();
  if (value instanceof Date) return value.getTime();
  const n = Number(value);
  return Number.isFinite(n) ? n : 0;
}

/**
 * Earnings from calls in the last `holdDays` days are still on hold.
 * Returns {held, withdrawable} for the given earnings balance.
 */
function computeEarningsHold({
  earningsCredits = 0,
  transactions = [],
  nowMs = Date.now(),
  holdDays = 7,
}) {
  const cutoff = nowMs - holdDays * 24 * 60 * 60 * 1000;
  let held = 0;
  const heldCalls = new Set();
  for (const tx of transactions || []) {
    if (!tx || tx.type !== "call_earning") continue;
    if (txMillis(tx.createdAt) <= cutoff) continue;
    held += Math.max(0, intOr(tx.amount, 0));
    if (tx.callId) heldCalls.add(tx.callId);
  }
  // Earnings taken back after a refund aren't waiting any more.
  for (const tx of transactions || []) {
    if (!tx || tx.type !== "earning_reversal") continue;
    if (heldCalls.has(tx.callId)) held += Math.min(0, intOr(tx.amount, 0));
  }
  held = Math.max(0, held);
  const safeEarnings = Math.max(0, intOr(earningsCredits, 0));
  held = Math.min(held, safeEarnings);
  return {held, withdrawable: safeEarnings - held};
}

module.exports = {
  computeEarningsHold,
  computeWithdrawalUsableBalance,
  releaseWithdrawalHoldBalance,
};
