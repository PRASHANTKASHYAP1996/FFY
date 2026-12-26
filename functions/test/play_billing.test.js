const test = require("node:test");
const assert = require("node:assert/strict");
const {
  creditsForPlayProduct,
  validatePlayPurchaseRecord,
} = require("../src/play_billing");
const {sharesDevice, nextDeviceKeys} = require("../src/devices");
const {computeEarningsHold} = require("../src/withdrawals");
const {payoutFromVisibleRate, PLATFORM_PERCENT, MIN_WITHDRAWAL_AMOUNT} =
  require("../src/shared");

test("only known packs give credits", () => {
  assert.equal(creditsForPlayProduct("credits_499"), 499);
  assert.equal(creditsForPlayProduct("credits_5000"), 0);
  assert.equal(creditsForPlayProduct("__proto__"), 0);
});

test("play purchase checks", () => {
  const ok = {purchaseState: 0, obfuscatedExternalAccountId: "u1"};
  assert.equal(validatePlayPurchaseRecord(ok, {uid: "u1"}).ok, true);
  assert.equal(
    validatePlayPurchaseRecord(ok, {uid: "u2"}).reason, "wrong_account");
  assert.equal(validatePlayPurchaseRecord(
    {...ok, purchaseState: 2}, {uid: "u1"}).reason, "pending");
  assert.equal(validatePlayPurchaseRecord(
    {...ok, purchaseState: 1}, {uid: "u1"}).reason, "not_purchased");
  const tester = {...ok, purchaseType: 0};
  assert.equal(validatePlayPurchaseRecord(
    tester, {uid: "u1", allowTest: false}).reason, "test_not_allowed");
  assert.equal(validatePlayPurchaseRecord(
    tester, {uid: "u1", allowTest: true}).test, true);
  assert.equal(validatePlayPurchaseRecord(
    {...ok, purchaseType: 1}, {uid: "u1", allowTest: true}).ok, false);
});

test("listener earns 60% and withdrawals start at 200", () => {
  assert.equal(PLATFORM_PERCENT, 40);
  assert.deepEqual(
    [5, 10, 20, 50, 100].map((r) => payoutFromVisibleRate(r, PLATFORM_PERCENT)),
    [3, 6, 12, 30, 60]);
  assert.equal(MIN_WITHDRAWAL_AMOUNT, 200);
});

test("earnings from the last 7 days stay on hold", () => {
  const now = Date.UTC(2026, 11, 21);
  const day = 24 * 60 * 60 * 1000;
  const hold = computeEarningsHold({
    earningsCredits: 300,
    nowMs: now,
    transactions: [
      {type: "call_earning", amount: 60, createdAt: now - day},
      {type: "call_earning", amount: 30, createdAt: now - 8 * day},
      {type: "topup", amount: 499, createdAt: now - day},
    ],
  });
  assert.deepEqual(hold, {held: 60, withdrawable: 240});
  assert.deepEqual(
    computeEarningsHold({earningsCredits: 20, nowMs: now, transactions: [
      {type: "call_earning", amount: 60, createdAt: now}]}),
    {held: 20, withdrawable: 0});
});

test("same phone is detected", () => {
  const a = "a".repeat(64);
  const b = "b".repeat(64);
  assert.equal(sharesDevice({keys: [a]}, {keys: [b, a]}), true);
  assert.equal(sharesDevice({keys: [a]}, {keys: [b]}), false);
  assert.equal(sharesDevice(undefined, {keys: [a]}), false);
  assert.deepEqual(nextDeviceKeys([b, a], a), [a, b]);
});

const {
  applyRefundDebtToTopup,
  planPlayRefundReversal,
} = require("../src/play_billing");
const {capEarningsToCredits} = require("../src/shared");
const {_rateExceedsShownRate} = require("../src/calls");
const {_planWithdrawalApproval} = require("../src/admin");

test("spending past bought credits lowers earnings", () => {
  // Earned 300, spent everything: nothing left to withdraw.
  assert.equal(capEarningsToCredits(300, 0), 0);
  // Earned 300, bought 200, spent 250: 250 left, all of it earnings.
  assert.equal(capEarningsToCredits(300, 250), 250);
  // Spending only the bought part keeps earnings.
  assert.equal(capEarningsToCredits(300, 450), 300);
  assert.equal(capEarningsToCredits(undefined, 100), 0);
});

test("refund takes back spendable credits and records the rest as debt", () => {
  const full = planPlayRefundReversal({
    user: {credits: 1200, earningsCredits: 300},
    purchaseCredits: 999,
  });
  assert.deepEqual(
    [full.deduct, full.debt, full.newCredits, full.newEarningsCredits],
    [999, 0, 201, 201]
  );

  // Spent most of it already; 100 is held for a live call.
  const partial = planPlayRefundReversal({
    user: {credits: 400, reservedCredits: 100, earningsCredits: 350,
      refundDebtCredits: 50},
    purchaseCredits: 999,
  });
  assert.equal(partial.deduct, 300);
  assert.equal(partial.debt, 699);
  assert.equal(partial.newCredits, 100);
  assert.equal(partial.newEarningsCredits, 100);
  assert.equal(partial.newRefundDebtCredits, 749);
});

test("a new top-up pays back refund debt first", () => {
  assert.deepEqual(
    applyRefundDebtToTopup({credits: 10, debt: 300, topup: 199}),
    {newCredits: 10, newDebt: 101, repaid: 199}
  );
  assert.deepEqual(
    applyRefundDebtToTopup({credits: 10, debt: 0, topup: 199}),
    {newCredits: 209, newDebt: 0, repaid: 0}
  );
});

test("call refuses a rate higher than the one shown", () => {
  assert.equal(_rateExceedsShownRate(50, 5), true);
  assert.equal(_rateExceedsShownRate(5, 5), false);
  assert.equal(_rateExceedsShownRate(5, 10), false);
  assert.equal(_rateExceedsShownRate(50, 0), false);
});

test("withdrawal approval is blocked while a refund is owed", () => {
  const plan = _planWithdrawalApproval({
    request: {status: "pending", userId: "u1", amount: 200,
      heldCredits: 200},
    user: {credits: 500, earningsCredits: 500,
      pendingWithdrawalCredits: 200, refundDebtCredits: 99},
  });
  assert.equal(plan.kind, "error");
  assert.match(plan.message, /refunded Google Play/);
});

const {_agoraTokenLifetimeSeconds} = require("../src/calls");

test("voice token outlasts the longest prepaid call", () => {
  // Short calls still get the old 1 hour.
  assert.equal(_agoraTokenLifetimeSeconds(10), 3600);
  // 199 prepaid minutes (Rs 999 at Rs 5/min): 45 s + 199 min + 10 min.
  assert.equal(_agoraTokenLifetimeSeconds(199), 45 + 199 * 60 + 600);
  // Capped at Agora's 24 hours.
  assert.equal(_agoraTokenLifetimeSeconds(5000), 86400);
  assert.equal(_agoraTokenLifetimeSeconds(undefined), 3600);
});
