// The server's own code against the local test database.
const test = require("node:test");
const assert = require("node:assert/strict");

assert.ok(process.env.FIRESTORE_EMULATOR_HOST, "needs the Firestore emulator");
process.env.GCLOUD_PROJECT = "friendify-server-flows";

const {admin, reviewReportsForDeletedPost} = require("../src/shared");
const calls = require("../src/calls");
const payments = require("../src/payments");
const social = require("../src/social");
const dashboard = require("../src/admin_dashboard");
const {_endLiveCallsOf} = calls;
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

const asUser = (uid, token = {}) => ({
  auth: {uid, token}, app: {appId: "test-app"},
});

test("a second report after a closed one goes back to the admin", async () => {
  await db.collection("social_posts").doc("p1").set({
    ownerId: "owner", caption: "first words",
  });
  const report = (reason) => social.reportSocialPost_v1.run(
    {postId: "p1", reason}, asUser("reader"));
  const {reportId} = await report("Spam");
  const ref = db.collection("reports").doc(reportId);
  await ref.update({
    status: "reviewed", resolution: "no_action", reviewedAtMs: 5,
    reviewedAt: admin.firestore.Timestamp.fromMillis(5),
  });
  await db.collection("social_posts").doc("p1").update({caption: "new words"});

  await report("Harassment");
  const again = (await ref.get()).data();
  assert.equal(again.status, "open");
  assert.equal(again.resolution, "");
  assert.equal(again.lastReason, "Harassment");
  assert.equal(again.postCaption, "new words");
  assert.equal(again.reportCount, 2);
  assert.ok(again.reopenedAtMs > 0);
  assert.equal(again.reviewedAt, null);
  assert.equal(again.reviewedAtMs, 0);
});

test("removing a post keeps the reports about its comments open", async () => {
  const reports = db.collection("reports");
  await reports.doc("on_post").set({type: "social_post", postId: "p2", status: "open"});
  await reports.doc("on_comment").set({
    type: "social_comment", postId: "p2", status: "open", commentText: "bad",
  });
  assert.equal(await reviewReportsForDeletedPost({postId: "p2", reviewedBy: "boss"}), 1);
  assert.equal((await reports.doc("on_post").get()).get("status"), "reviewed");
  const kept = (await reports.doc("on_comment").get()).data();
  assert.equal(kept.status, "open");
  assert.equal(kept.contentDeleted, true);
  assert.equal(kept.commentText, "bad");
});

test("a giant end reason is cut before it is stored", async () => {
  const cases = [
    ["endCallAuthoritative_v1", "accepted", "a1", "reason"],
    ["cancelOutgoingCall_v1", "ringing", "a1", "reason"],
    ["rejectIncomingCall_v1", "ringing", "b1", "rejectedReason"],
  ];
  for (const [name, status, actor, field] of cases) {
    const ref = db.collection("calls").doc(`big_${name}`);
    await ref.set({
      callerId: "a1", calleeId: "b1", status, settled: false,
      createdAtMs: Date.now(), acceptedAtMs: Date.now(),
      expiresAtMs: Date.now() + 40000,
    });
    await calls[name].run(
      {callId: ref.id, [field]: "x".repeat(900000)}, asUser(actor));
    const after = (await ref.get()).data();
    assert.notEqual(after.status, status, name);
    assert.ok(JSON.stringify(after).length < 5000, name);
  }
});

test("one person's flood of reports can't hide the others", async () => {
  const reports = db.collection("reports");
  await reports.doc("quiet").set({
    reporterId: "quiet_one", reportedUserId: "y", callId: "", reason: "Help",
    createdAt: admin.firestore.Timestamp.now(),
  });
  for (let page = 0; page < 5; page += 1) {
    const batch = db.batch();
    for (let i = 0; i < 420; i += 1) {
      batch.set(reports.doc(`flood_${page}_${i}`), {
        reporterId: "flooder", reportedUserId: "y", callId: "", reason: "x",
        createdAt: admin.firestore.Timestamp.now(),
      });
    }
    await batch.commit();
  }
  const result = await dashboard.adminGetDashboard_v1.run(
    {forceRefresh: true}, asUser("boss", {admin: true}));
  assert.ok(result.latestReports.some((row) => row.id === "quiet"));
  assert.equal(result.latestReports.length, 20);
  assert.ok(result.summary.reports.total > 2100);
});

test("a huge payment failure text is cut", async () => {
  await db.collection("payment_orders").doc("o1").set({
    userId: "u", status: "created", amount: 99,
  });
  await payments.failTopupOrder_v1.run(
    {orderId: "o1", failureReason: "x".repeat(900000)}, asUser("u"));
  const order = (await db.collection("payment_orders").doc("o1").get()).data();
  assert.equal(order.status, "failed");
  assert.equal(order.failureReason.length, 200);
});

test("the admin dashboard opens and shows what waits", async () => {
  await db.collection("reports").doc("fat").set({
    reporterId: "x", reportedUserId: "y", callId: "c", reason: "Spam",
    context: "z".repeat(900000), createdAt: admin.firestore.Timestamp.now(),
  });
  await db.collection("withdrawal_requests").doc("w1").set({
    userId: "u", status: "pending", amount: 200, requestedAtMs: 5,
    requestedAt: admin.firestore.Timestamp.fromMillis(5),
  });
  const result = await dashboard.adminGetDashboard_v1.run(
    {forceRefresh: true}, asUser("boss", {admin: true}));
  const all = (await db.collection("reports").get()).docs;
  const closed = all.filter((doc) => doc.get("status") === "reviewed").length;
  assert.equal(result.summary.reports.total, all.length);
  assert.equal(result.summary.reports.reviewed, closed);
  assert.equal(result.summary.reports.open, all.length - closed);
  assert.ok(result.latestReports.some((row) => row.id === "fat"));
  assert.equal(result.latestPendingWithdrawals[0].id, "w1");
  assert.ok(JSON.stringify(result).length < 100000);
});

test("two people say yes to each other, and keep each other's yes", async () => {
  for (const uid of ["A1", "B1"]) {
    await db.collection("users").doc(uid).set({displayName: uid, credits: 100});
  }
  const chatRef = db.collection("chat_sessions").doc("A1_B1");
  const chat = async () => (await chatRef.get()).data();
  const ask = (from, to) => calls.speakerRequestChatAccess_v1.run(
    {listenerId: to}, asUser(from));
  const answer = (from, to, action) => calls.listenerRespondToChatRequest_v1.run(
    {speakerId: to, action}, asUser(from));
  const mayCall = async (speakerId, listenerId) =>
    calls._directionalCallApprovalError({
      chatExists: true, reverseExists: false, chat: await chat(),
      speakerId, listenerId,
    }) === null;

  await calls.ensureChatSession_v1.run(
    {speakerId: "A1", listenerId: "B1"}, asUser("A1"));
  await ask("A1", "B1");
  assert.equal(await mayCall("A1", "B1"), false);
  await answer("B1", "A1", "allow_call");
  assert.equal(await mayCall("A1", "B1"), true);
  assert.equal(await mayCall("B1", "A1"), false);

  // B asks back: no free pass, and A can still call meanwhile.
  await ask("B1", "A1");
  assert.equal((await chat()).pendingFor, "A1");
  assert.equal(await mayCall("B1", "A1"), false);
  assert.equal(await mayCall("A1", "B1"), true);

  await answer("A1", "B1", "deny_call");
  assert.equal(await mayCall("B1", "A1"), false);
  assert.equal(await mayCall("A1", "B1"), true);
  assert.equal((await chat()).actualListenerId, "B1");

  await ask("B1", "A1");
  await answer("A1", "B1", "allow_call");
  assert.equal(await mayCall("B1", "A1"), true);
  assert.equal(await mayCall("A1", "B1"), true);
  assert.equal((await ask("A1", "B1")).callAllowed, true);
  assert.equal(await mayCall("A1", "B1"), true);

  // Each person's request is a line of its own in the chat, which also
  // sends the other phone its alert.
  const lines = (await chatRef.collection("messages").get()).docs
    .map((d) => d.data()).filter((m) => m.systemAction.startsWith("request_"));
  assert.deepEqual(lines.map((m) => m.senderId).sort(), ["A1", "B1"]);
});

test("a blocked person can't like, share or comment on the post", async () => {
  await db.collection("users").doc("own5").set({blocked: ["bad5"]});
  await db.collection("social_posts").doc("p5").set({
    ownerId: "own5", caption: "hi", likeCount: 0, shareCount: 0, commentCount: 0,
  });
  const all = (uid) => [
    () => social.likeSocialPost_v1.run({postId: "p5"}, asUser(uid)),
    () => social.shareSocialPost_v1.run({postId: "p5"}, asUser(uid)),
    () => social.addSocialPostComment_v1.run(
      {postId: "p5", text: "x"}, asUser(uid)),
  ];
  for (const act of all("bad5")) {
    await assert.rejects(act(), (e) => e.code === "permission-denied");
  }
  const post = async () => (await db.collection("social_posts").doc("p5").get()).data();
  assert.equal((await post()).likeCount, 0);
  const alerts = () => db.collection("users").doc("own5")
    .collection("notifications").get();
  assert.equal((await alerts()).size, 0);
  for (const act of all("good5")) await act();
  assert.equal((await post()).commentCount, 1);
  assert.equal((await alerts()).size, 3);
});

test("a Google refund takes back what the listener still has", async () => {
  const play = require("../src/play_billing");
  const at = (ms) => admin.firestore.Timestamp.fromMillis(ms);
  const t0 = Date.now() - 3600000;
  await db.collection("users").doc("buyer").set({credits: 9, earningsCredits: 0});
  await db.collection("users").doc("earner").set({credits: 60, earningsCredits: 54});
  const call = async (id, ms, charge, payout) => {
    await db.collection("calls").doc(id).set({
      callerId: "buyer", calleeId: "earner", status: "ended", settled: true,
      speakerCharge: charge, listenerPayout: payout,
    });
    await db.collection("wallet_transactions").doc(`${id}_c`).set({
      userId: "buyer", type: "call_charge", amount: -charge, callId: id,
      createdAt: at(ms),
    });
    await db.collection("wallet_transactions").doc(`${id}_e`).set({
      userId: "earner", type: "call_earning", amount: payout, callId: id,
      createdAt: at(ms),
    });
  };
  await call("before", t0 - 1000, 40, 24);
  await call("after1", t0 + 1000, 50, 30);
  await call("after2", t0 + 2000, 40, 24);
  const docId = play.playPurchaseDocId("token1");
  await db.collection("play_purchases").doc(docId).set({
    userId: "buyer", credits: 99, status: "credited", createdAt: at(t0),
  });

  assert.equal(
    await play.reversePlayPurchase(db, {purchaseToken: "token1"}), "reversed");
  const earner = async () => (await db.collection("users").doc("earner").get()).data();
  assert.equal((await earner()).earningsCredits, 0);
  assert.equal((await earner()).credits, 6);
  const lines = await db.collection("wallet_transactions")
    .where("type", "==", "earning_reversal").get();
  assert.deepEqual(
    lines.docs.map((d) => [d.get("callId"), d.get("amount"), d.get("balanceAfter")])
      .sort(),
    [["after1", -30, 6], ["after2", -24, 36]]);
  const buyer = (await db.collection("users").doc("buyer").get()).data();
  assert.deepEqual([buyer.credits, buyer.refundDebtCredits], [0, 90]);

  // Google lists the same refund again every hour.
  await play.reversePlayPurchase(db, {purchaseToken: "token1"});
  assert.equal((await earner()).credits, 6);
});
