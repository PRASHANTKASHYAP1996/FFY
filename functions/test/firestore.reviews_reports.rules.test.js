const fs = require("fs");
const path = require("path");
const test = require("node:test");

const {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} = require("@firebase/rules-unit-testing");

const firebase = require("firebase/compat/app").default;
require("firebase/compat/firestore");

const serverTimestamp = () =>
  firebase.firestore.FieldValue.serverTimestamp();

const PROJECT_ID = "friendify-review-report-rules";
const CALLS = "calls";
const REVIEWS = "reviews";
const REPORTS = "reports";

const rules = fs.readFileSync(
  path.resolve(__dirname, "..", "..", "firestore.rules"),
  "utf8",
);

let testEnv;

test.before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: {rules},
  });
});

test.after(async () => {
  await testEnv.cleanup();
});

test.beforeEach(async () => {
  await testEnv.clearFirestore();
});

async function seedEndedCall() {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await context.firestore().collection(CALLS).doc("call_1").set({
      callerId: "caller_a",
      calleeId: "callee_b",
      status: "ended",
    });
  });
}

function reviewPayload({reviewedUserId}) {
  return {
    callId: "call_1",
    reviewerId: "caller_a",
    reviewedUserId,
    stars: 5,
    comment: "Helpful listener.",
    createdAt: new Date("2026-04-24T00:00:00.000Z"),
  };
}

function reportPayload({reportedUserId, reason = "abuse"}) {
  return {
    callId: "call_1",
    reporterId: "caller_a",
    reportedUserId,
    reason,
    createdAt: serverTimestamp(),
  };
}

test("review can target only the other call participant", async () => {
  await seedEndedCall();
  const db = testEnv.authenticatedContext("caller_a").firestore();

  await assertSucceeds(db.collection(REVIEWS).doc("call_1_caller_a").set(
    reviewPayload({reviewedUserId: "callee_b"}),
  ));

  await assertFails(db.collection(REVIEWS).doc("call_1_caller_a_2").set(
    reviewPayload({reviewedUserId: "stranger_c"}),
  ));
});

test("review comment is capped", async () => {
  await seedEndedCall();
  const db = testEnv.authenticatedContext("caller_a").firestore();

  await assertFails(db.collection(REVIEWS).doc("call_1_caller_a").set({
    ...reviewPayload({reviewedUserId: "callee_b"}),
    comment: "x".repeat(1001),
  }));
});

test("raw reviews are readable only by the writer or admin", async () => {
  await seedEndedCall();
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await context.firestore().collection(REVIEWS).doc("call_1_caller_a").set(
      reviewPayload({reviewedUserId: "callee_b"}),
    );
  });

  await assertSucceeds(
    testEnv.authenticatedContext("caller_a").firestore()
      .collection(REVIEWS).doc("call_1_caller_a").get(),
  );
  // The app calls reviews anonymous, so not even the reviewed person.
  const reviewed = testEnv.authenticatedContext("callee_b").firestore();
  await assertFails(reviewed.collection(REVIEWS).doc("call_1_caller_a").get());
  await assertFails(reviewed.collection(REVIEWS)
    .where("reviewedUserId", "==", "callee_b").get());
  await assertFails(
    testEnv.authenticatedContext("stranger_c").firestore()
      .collection(REVIEWS).doc("call_1_caller_a").get(),
  );
});

test("report can target only the other call participant", async () => {
  await seedEndedCall();
  const db = testEnv.authenticatedContext("caller_a").firestore();

  await assertSucceeds(db.collection(REPORTS).doc("report_1").set(
    reportPayload({reportedUserId: "callee_b"}),
  ));

  await assertFails(db.collection(REPORTS).doc("report_2").set(
    reportPayload({reportedUserId: "stranger_c"}),
  ));
});

test("a call report can't carry a huge or unknown context", async () => {
  await seedEndedCall();
  const reports = testEnv.authenticatedContext("caller_a").firestore()
    .collection(REPORTS);
  const report = reportPayload({reportedUserId: "callee_b"});
  for (const [id, context] of [
    ["huge", "x".repeat(900000)], ["word", "anything"], ["number", 5],
    ["list", ["chat"]],
  ]) {
    await assertFails(reports.doc(id).set({...report, context}));
  }
  for (const context of ["", "chat", "profile", "call"]) {
    await assertSucceeds(reports.doc(`ok_${context}`).set({...report, context}));
  }
});

test("report reason is capped", async () => {
  await seedEndedCall();
  const db = testEnv.authenticatedContext("caller_a").firestore();
  const oversizedReason = "x".repeat(1001);

  await assertFails(db.collection(REPORTS).doc("report_oversized").set(
    reportPayload({reportedUserId: "callee_b", reason: oversizedReason}),
  ));
});

test("raw reports are not readable by the reported user", async () => {
  await seedEndedCall();
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await context.firestore().collection(REPORTS).doc("report_1").set(
      reportPayload({reportedUserId: "callee_b"}),
    );
  });

  await assertSucceeds(
    testEnv.authenticatedContext("caller_a").firestore()
      .collection(REPORTS).doc("report_1").get(),
  );
  await assertFails(
    testEnv.authenticatedContext("callee_b").firestore()
      .collection(REPORTS).doc("report_1").get(),
  );
  await assertFails(
    testEnv.authenticatedContext("stranger_c").firestore()
      .collection(REPORTS).doc("report_1").get(),
  );
});

test("report from a chat or profile works without a call, for a real user", async () => {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await context.firestore().collection("users").doc("callee_b").set({displayName: "B"});
  });
  const db = testEnv.authenticatedContext("caller_a").firestore();
  const base = {
    reporterId: "caller_a",
    reportedUserId: "callee_b",
    callId: "",
    reason: "Harassment",
    createdAt: serverTimestamp(),
  };
  await assertSucceeds(db.collection(REPORTS).doc("r_chat").set({...base, context: "chat"}));
  await assertSucceeds(db.collection(REPORTS).doc("r_profile").set({...base, context: "profile"}));
  // No context, an unknown context, a missing user or yourself are refused.
  await assertFails(db.collection(REPORTS).doc("r_none").set(base));
  await assertFails(db.collection(REPORTS).doc("r_bad").set({...base, context: "anything"}));
  await assertFails(db.collection(REPORTS).doc("r_ghost").set({...base, context: "chat", reportedUserId: "ghost_z"}));
  await assertFails(db.collection(REPORTS).doc("r_self").set({...base, context: "chat", reportedUserId: "caller_a"}));
});

test("rating flow: the app can check its own review before writing it", async () => {
  await seedEndedCall();
  const db = testEnv.authenticatedContext("caller_a").firestore();
  const ref = db.collection(REVIEWS).doc("call_1_caller_a");
  // The app reads the (not yet existing) review inside a transaction first.
  await assertSucceeds(ref.get());
  await assertSucceeds(ref.set(reviewPayload({reviewedUserId: "callee_b"})));
  await assertSucceeds(ref.get());
  // Someone else's missing review is still not readable.
  const other = testEnv.authenticatedContext("stranger_c").firestore();
  await assertFails(other.collection(REVIEWS).doc("call_1_caller_a").get());
});

test("a report can't choose its own date", async () => {
  await seedEndedCall();
  const db = testEnv.authenticatedContext("caller_a").firestore();
  const report = reportPayload({reportedUserId: "callee_b"});
  await assertFails(db.collection(REPORTS).doc("r_future").set(
    {...report, createdAt: new Date("9999-01-01T00:00:00.000Z")},
  ));
  await assertFails(db.collection(REPORTS).doc("r_past").set(
    {...report, createdAt: new Date("2026-04-24T00:00:00.000Z")},
  ));
});

test("a person banned by an admin cannot review", async () => {
  await seedEndedCall();
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await context.firestore().collection("users").doc("caller_a")
      .set({adminBlocked: true});
  });
  const db = testEnv.authenticatedContext("caller_a").firestore();
  await assertFails(db.collection(REVIEWS).doc("call_1_caller_a").set(
    reviewPayload({reviewedUserId: "callee_b"}),
  ));
});
