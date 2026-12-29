// The server's own code against the local test database.
const test = require("node:test");
const assert = require("node:assert/strict");

assert.ok(process.env.FIRESTORE_EMULATOR_HOST, "needs the Firestore emulator");
process.env.GCLOUD_PROJECT = "friendify-server-flows";

const {admin} = require("../src/shared");
const {_endLiveCallsOf} = require("../src/calls");
const {aggregateReviewToUser_v2: aggregateReview} = require("../src/triggers");

const db = admin.firestore();

test("a ban ends the running and the ringing call, nobody else's", async () => {
  const calls = db.collection("calls");
  await calls.doc("running").set({
    callerId: "bad", calleeId: "b", status: "accepted", settled: false,
  });
  await calls.doc("ringing").set({
    callerId: "c", calleeId: "bad", status: "ringing", settled: false,
  });
  await calls.doc("old").set({
    callerId: "bad", calleeId: "b", status: "ended", endedBy: "b",
  });
  await calls.doc("others").set({
    callerId: "x", calleeId: "y", status: "accepted",
  });

  assert.equal(
    await _endLiveCallsOf({db, userId: "bad", endedBy: "admin"}), 2);

  const get = async (id) => (await calls.doc(id).get()).data();
  assert.equal((await get("running")).status, "ended");
  assert.equal((await get("running")).endedBy, "admin");
  assert.ok((await get("running")).endedAtMs > 0);
  assert.equal((await get("ringing")).status, "rejected");
  assert.equal((await get("old")).endedBy, "b");
  assert.equal((await get("others")).status, "accepted");
});

test("a review is counted once and its public copy names nobody", async () => {
  await db.collection("calls").doc("call9").set({
    callerId: "writer", calleeId: "listener", status: "ended",
  });
  await db.collection("users").doc("listener").set({ratingCount: 1, ratingSum: 5});
  const ref = db.collection("reviews").doc("call9_writer");
  await ref.set({
    callId: "call9", reviewerId: "writer", reviewedUserId: "listener",
    stars: 3, comment: " ok ",
  });
  const snap = await ref.get();
  await aggregateReview.run(snap, {});
  await aggregateReview.run(snap, {}); // delivered twice

  const listener = (await db.collection("users").doc("listener").get()).data();
  assert.equal(listener.ratingCount, 2);
  assert.equal(listener.ratingAvg, 4);
  const copies = await db.collection("public_users").doc("listener")
    .collection("reviews").get();
  assert.equal(copies.size, 1);
  assert.match(copies.docs[0].id, /^[A-Za-z0-9]{20}$/);
  assert.deepEqual(Object.keys(copies.docs[0].data()).sort(),
    ["comment", "createdAt", "createdAtMs", "stars"]);
});
