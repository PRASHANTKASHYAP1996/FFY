const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const {
  _planReserveAndLockRepair,
  _verifyTrackedActiveCallTx,
  _wasNeverAnswered,
} = require("../src/calls");
const {playAckStateForError} = require("../src/play_billing");

const live = (id, extra = {}) => ({
  id,
  status: "accepted",
  settled: false,
  reservedUpfront: 50,
  reserveReleased: false,
  ...extra,
});

test("a running call keeps its lock and held money", () => {
  const user = {activeCallId: "now", isOnCall: true, reservedCredits: 50};
  assert.deepEqual(
    _planReserveAndLockRepair({user, asCaller: [live("now")]}),
    {}
  );
  const listener = {activeCallId: "now", isOnCall: true, reservedCredits: 0};
  assert.deepEqual(
    _planReserveAndLockRepair({user: listener, asCallee: [live("now")]}),
    {}
  );
});

test("an ended call waiting for payout never replaces the running call", () => {
  const old = live("old", {status: "ended"});
  const patch = _planReserveAndLockRepair({
    user: {activeCallId: "now", isOnCall: true, reservedCredits: 100},
    asCaller: [old, live("now")],
  });
  assert.deepEqual(patch, {});
});

test("nothing open frees the person and the money", () => {
  const patch = _planReserveAndLockRepair({
    user: {activeCallId: "gone", isOnCall: true, reservedCredits: 50},
  });
  assert.deepEqual(patch, {
    reservedCredits: 0,
    activeCallId: "",
    isOnCall: false,
  });
});

test("a cancelled call that is already closed holds nothing", () => {
  const patch = _planReserveAndLockRepair({
    user: {activeCallId: "c", isOnCall: true, reservedCredits: 50},
    asCaller: [live("c", {status: "ended", settled: true})],
  });
  assert.equal(patch.activeCallId, "");
  assert.equal(patch.reservedCredits, 0);
});

test("checking a stale lock only reads", async () => {
  const writes = [];
  const tx = {
    get: async () => ({
      exists: true,
      data: () => ({status: "ended", callerId: "a", calleeId: "b"}),
    }),
    update: (...args) => writes.push(args),
  };
  const db = {collection: () => ({doc: (id) => ({id})})};
  const args = {tx, db, userId: "a", user: {activeCallId: "old"}};
  assert.equal(await _verifyTrackedActiveCallTx(args), "");
  assert.equal(writes.length, 0);

  tx.get = async () => ({
    exists: true,
    data: () => ({status: "accepted", callerId: "a", calleeId: "b"}),
  });
  assert.equal(await _verifyTrackedActiveCallTx(args), "old");
});

test("only calls nobody answered are closed without a payout", () => {
  assert.equal(_wasNeverAnswered({status: "ended", acceptedAt: null}), true);
  assert.equal(_wasNeverAnswered({status: "ended", acceptedAtMs: 5}), false);
  assert.equal(_wasNeverAnswered({status: "ended", startedAtMs: 5}), false);
  assert.equal(_wasNeverAnswered({status: "ended", endedSeconds: 90}), false);
});

test("Google confirmation is retried unless Google clearly refused", () => {
  for (const status of [0, 401, 403, 429, 500, 503]) {
    assert.equal(playAckStateForError(status), "pending");
  }
  for (const status of [400, 404, 410]) {
    assert.equal(playAckStateForError(status), "rejected");
  }
});

test("queries match the indexes the database has", () => {
  const read = (file) => fs.readFileSync(path.join(__dirname, file), "utf8");
  const indexes = JSON.parse(read("../../firestore.indexes.json")).indexes;
  const has = (group, fields) => indexes.some((i) =>
    i.collectionGroup === group &&
    fields.every(([f, o], n) =>
      i.fields[n] && i.fields[n].fieldPath === f && i.fields[n].order === o));
  assert.ok(has("wallet_transactions",
    [["userId", "ASCENDING"], ["createdAt", "DESCENDING"]]));
  assert.match(read("../src/payments.js"),
    /"createdAt", ">", holdCutoff\)[^;]*orderBy\("createdAt", "desc"\)/);
  assert.ok(has("calls", [["status", "ASCENDING"], ["settled", "ASCENDING"],
    ["endedAtMs", "ASCENDING"]]));
});
