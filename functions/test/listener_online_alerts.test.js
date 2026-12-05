const test = require("node:test");
const assert = require("node:assert/strict");

const {
  _shouldSendListenerOnlineAlert: shouldSend,
  _listenerOnlineAlertRecipient: isRecipient,
} = require("../src/triggers");

const online = { isListener: true, isAvailable: true };

test("alert fires when a listener switches available on", () => {
  assert.equal(shouldSend({ isListener: true, isAvailable: false }, online), true);
  assert.equal(shouldSend({ isListener: false, isAvailable: true }, online), true);
});

test("alert does not fire when nothing relevant changed", () => {
  assert.equal(shouldSend(online, { ...online, bio: "new" }), false);
  assert.equal(shouldSend(online, { ...online, isAvailable: false }), false);
});

test("alert does not fire for chat-only, blocked or hidden listeners", () => {
  const before = { isListener: true, isAvailable: false };
  assert.equal(shouldSend(before, { ...online, callAvailability: { onlyChatMode: true } }), false);
  assert.equal(shouldSend(before, { ...online, adminBlocked: true }), false);
  assert.equal(shouldSend(before, { ...online, hiddenFromDiscovery: true }), false);
  assert.equal(shouldSend(before, { ...online, deleted: true }), false);
});

test("recipients must have a token and not be blocked either way", () => {
  const listener = { blocked: ["u-blockedByListener"] };
  const base = { uid: "u1", fcmTokens: ["tok"] };
  assert.equal(isRecipient("L", listener, base), true);
  assert.equal(isRecipient("L", listener, { ...base, fcmTokens: [] }), false);
  assert.equal(isRecipient("L", listener, { ...base, blocked: ["L"] }), false);
  assert.equal(isRecipient("L", listener, { ...base, uid: "u-blockedByListener" }), false);
  assert.equal(isRecipient("L", listener, { ...base, uid: "L" }), false);
  assert.equal(isRecipient("L", listener, { ...base, deleted: true }), false);
});
