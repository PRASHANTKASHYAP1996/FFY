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
