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

const PROJECT_ID = "friendify-user-rules";
const USERS = "users";

const rules = fs.readFileSync(
  path.resolve(__dirname, "..", "..", "firestore.rules"),
  "utf8",
);

let testEnv;

test.before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: {
      rules,
    },
  });
});

test.after(async () => {
  await testEnv.cleanup();
});

test.beforeEach(async () => {
  await testEnv.clearFirestore();
});

function baseUserDoc(uid) {
  return {
    uid,
    email: `${uid}@example.test`,
    displayName: "Friendify User",
    credits: 0,
    reservedCredits: 0,
    earningsCredits: 0,
    platformRevenueCredits: 0,
    photoURL: "",
    bio: "",
    gender: "",
    city: "",
    state: "",
    country: "",
    topics: [],
    languages: [],
    isListener: false,
    isAvailable: false,
    isOnCall: false,
    callAvailability: {
      onlyChatMode: false,
      updatedAt: new Date("2026-04-24T00:00:00.000Z"),
      updatedBy: uid,
    },
    followersCount: 0,
    level: 1,
    listenerRate: 5,
    following: [],
    blocked: [],
    fcmTokens: [],
    favoriteListeners: [],
    activeCallId: "",
    ratingAvg: 0,
    ratingCount: 0,
    ratingSum: 0,
    createdAt: firebase.firestore.FieldValue.serverTimestamp(),
    lastSeen: new Date("2026-04-24T00:00:00.000Z"),
  };
}

function legacyPartialUserDoc(uid) {
  const doc = baseUserDoc(uid);
  delete doc.credits;
  delete doc.reservedCredits;
  delete doc.earningsCredits;
  delete doc.platformRevenueCredits;
  delete doc.followersCount;
  delete doc.level;
  delete doc.ratingAvg;
  delete doc.ratingCount;
  delete doc.ratingSum;
  doc.callAvailability = {
    onlyChatMode: false,
  };
  return doc;
}

async function seedUser(uid, data = baseUserDoc(uid)) {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await context.firestore().collection(USERS).doc(uid).set(data);
  });
}

async function seedPublicUser(uid, data = {}) {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await context.firestore().collection("public_users").doc(uid).set({
      uid,
      displayName: "Public User",
      ...data,
    });
  });
}

test("normal user can update allowed profile fields", async () => {
  const uid = "safe_user";
  await seedUser(uid);

  const db = testEnv.authenticatedContext(uid).firestore();
  const write = db.collection(USERS).doc(uid).update({
    displayName: "Updated User",
    bio: "Still just a normal profile edit.",
  });

  await assertSucceeds(write);
});

test("normal user can create only a safe default own user document", async () => {
  const uid = "new_safe_user";
  const db = testEnv.authenticatedContext(uid).firestore();

  await assertSucceeds(db.collection(USERS).doc(uid).set(baseUserDoc(uid)));
});

test("normal user cannot add admin flag to own user document", async () => {
  const uid = "admin_escalation_user";
  await seedUser(uid);

  const db = testEnv.authenticatedContext(uid).firestore();
  const write = db.collection(USERS).doc(uid).update({admin: true});

  await assertFails(write);
});

test("normal user cannot add isAdmin flag to own user document", async () => {
  const uid = "is_admin_escalation_user";
  await seedUser(uid);

  const db = testEnv.authenticatedContext(uid).firestore();
  const write = db.collection(USERS).doc(uid).update({isAdmin: true});

  await assertFails(write);
});

test("normal user cannot add role admin to own user document", async () => {
  const uid = "role_escalation_user";
  await seedUser(uid);

  const db = testEnv.authenticatedContext(uid).firestore();
  const write = db.collection(USERS).doc(uid).update({role: "admin"});

  await assertFails(write);
});

test("normal user cannot add userRole admin to own user document", async () => {
  const uid = "user_role_escalation_user";
  await seedUser(uid);

  const db = testEnv.authenticatedContext(uid).firestore();
  const write = db.collection(USERS).doc(uid).update({userRole: "admin"});

  await assertFails(write);
});

test("normal user cannot change protected call or moderation fields", async () => {
  const uid = "call_lock_escalation_user";
  await seedUser(uid);

  const db = testEnv.authenticatedContext(uid).firestore();
  await assertFails(db.collection(USERS).doc(uid).update({
    credits: 999999,
  }));
  await assertFails(db.collection(USERS).doc(uid).update({
    activeCallId: "fake_call_lock",
  }));
  await assertFails(db.collection(USERS).doc(uid).update({
    adminBlocked: false,
  }));
});

test("normal user cannot remove protected wallet fields", async () => {
  const uid = "wallet_field_removal_user";
  const replacement = baseUserDoc(uid);
  delete replacement.credits;
  replacement.displayName = "Replacement Doc";
  await seedUser(uid);

  const db = testEnv.authenticatedContext(uid).firestore();
  const write = db.collection(USERS).doc(uid).set(replacement);

  await assertFails(write);
});

test("normal user can create own document with the testing balance", async () => {
  const uid = "new_testing_balance_user";
  const db = testEnv.authenticatedContext(uid).firestore();

  await assertSucceeds(db.collection(USERS).doc(uid).set({
    ...baseUserDoc(uid),
    credits: 200,
  }));
});

test("normal user cannot self-assign any other starting balance", async () => {
  const uid = "greedy_create_user";
  const db = testEnv.authenticatedContext(uid).firestore();

  for (const credits of [1, 199, 201, 500, 999999, -200]) {
    await assertFails(db.collection(USERS).doc(uid).set({
      ...baseUserDoc(uid),
      credits,
    }));
  }
});

test("normal user cannot create unsafe admin or call-lock defaults", async () => {
  const uid = "unsafe_create_user";
  const db = testEnv.authenticatedContext(uid).firestore();

  await assertFails(db.collection(USERS).doc(uid).set({
    ...baseUserDoc(uid),
    admin: true,
  }));

  await assertFails(db.collection(USERS).doc(uid).set({
    ...baseUserDoc(uid),
    isAdmin: true,
  }));

  await assertFails(db.collection(USERS).doc(uid).set({
    ...baseUserDoc(uid),
    role: "admin",
  }));

  await assertFails(db.collection(USERS).doc(uid).set({
    ...baseUserDoc(uid),
    activeCallId: "fake_call_lock",
  }));
});

test("owner can update call availability and lastSeen only for self", async () => {
  const uid = "call_availability_owner";
  await seedUser(uid);

  const db = testEnv.authenticatedContext(uid).firestore();
  const write = db.collection(USERS).doc(uid).update({
    callAvailability: {
      onlyChatMode: true,
      updatedAt: new Date("2026-04-24T00:05:00.000Z"),
      updatedBy: uid,
    },
    lastSeen: new Date("2026-04-24T00:05:00.000Z"),
  });

  await assertSucceeds(write);
});

test("owner can update only allowed call availability fields", async () => {
  const uid = "call_availability_minimal_owner";
  await seedUser(uid);

  const db = testEnv.authenticatedContext(uid).firestore();
  await assertSucceeds(db.collection(USERS).doc(uid).update({
    callAvailability: {
      onlyChatMode: true,
    },
  }));

  await assertSucceeds(db.collection(USERS).doc(uid).update({
    callAvailability: {
      onlyChatMode: false,
      updatedAt: new Date("2026-04-24T00:05:00.000Z"),
      updatedBy: uid,
    },
  }));
});

test("owner can replace stale call availability map with clean shape", async () => {
  const uid = "stale_call_availability_owner";
  await seedUser(uid, {
    ...baseUserDoc(uid),
    callAvailability: {
      onlyChatMode: false,
      staleLegacyFlag: true,
    },
  });

  const db = testEnv.authenticatedContext(uid).firestore();
  const write = db.collection(USERS).doc(uid).update({
    callAvailability: {
      onlyChatMode: true,
      updatedAt: new Date("2026-04-24T00:05:00.000Z"),
      updatedBy: uid,
    },
    lastSeen: new Date("2026-04-24T00:05:00.000Z"),
  });

  await assertSucceeds(write);
});

test("owner cannot spoof call availability updater", async () => {
  const uid = "call_availability_spoof";
  await seedUser(uid);

  const db = testEnv.authenticatedContext(uid).firestore();
  const write = db.collection(USERS).doc(uid).update({
    callAvailability: {
      onlyChatMode: true,
      updatedAt: new Date("2026-04-24T00:05:00.000Z"),
      updatedBy: "other_user",
    },
  });

  await assertFails(write);
});

test("owner cannot mix call availability with protected fields", async () => {
  const uid = "call_availability_protected_mix";
  await seedUser(uid);

  const db = testEnv.authenticatedContext(uid).firestore();
  const write = db.collection(USERS).doc(uid).update({
    callAvailability: {
      onlyChatMode: true,
      updatedAt: new Date("2026-04-24T00:05:00.000Z"),
      updatedBy: uid,
    },
    activeCallId: "fake_active_call",
  });

  await assertFails(write);
});

test("non-owner cannot update another user's call availability", async () => {
  const uid = "call_availability_owner_only";
  const otherUid = "call_availability_other_user";
  await seedUser(uid);

  const db = testEnv.authenticatedContext(otherUid).firestore();
  const write = db.collection(USERS).doc(uid).update({
    callAvailability: {
      onlyChatMode: true,
      updatedAt: new Date("2026-04-24T00:05:00.000Z"),
      updatedBy: otherUid,
    },
  });

  await assertFails(write);
});

test("owner can update intended fcm and presence fields", async () => {
  const uid = "fcm_presence_owner";
  await seedUser(uid);

  const db = testEnv.authenticatedContext(uid).firestore();
  await assertSucceeds(db.collection(USERS).doc(uid).update({
    fcmTokens: ["token-placeholder"],
    lastSeen: new Date("2026-04-24T00:05:00.000Z"),
  }));

  await assertSucceeds(db.collection(USERS).doc(uid).update({
    isAvailable: true,
    lastSeen: new Date("2026-04-24T00:06:00.000Z"),
  }));
});

test("owner can update safe fields on legacy partial user doc", async () => {
  const uid = "legacy_partial_user";
  await seedUser(uid, legacyPartialUserDoc(uid));

  const db = testEnv.authenticatedContext(uid).firestore();
  await assertSucceeds(db.collection(USERS).doc(uid).update({
    fcmTokens: ["token-placeholder"],
    lastSeen: new Date("2026-04-24T00:07:00.000Z"),
  }));
});

test("legacy partial user doc still cannot add protected fields", async () => {
  const uid = "legacy_protected_user";
  await seedUser(uid, legacyPartialUserDoc(uid));

  const db = testEnv.authenticatedContext(uid).firestore();
  await assertFails(db.collection(USERS).doc(uid).update({
    credits: 999999,
  }));
});

test("non-owner cannot update users document", async () => {
  const uid = "owned_user";
  const otherUid = "other_user";
  await seedUser(uid);

  const db = testEnv.authenticatedContext(otherUid).firestore();
  const write = db.collection(USERS).doc(uid).update({
    displayName: "Not allowed",
  });

  await assertFails(write);
});

test("public users remain client read-only", async () => {
  const uid = "public_read_only_user";
  await seedPublicUser(uid);

  const db = testEnv.authenticatedContext(uid).firestore();
  await assertSucceeds(db.collection("public_users").doc(uid).get());
  await assertFails(db.collection("public_users").doc(uid).update({
    displayName: "Client write blocked",
  }));
  await assertFails(db.collection("public_users").doc("new_public_user").set({
    uid: "new_public_user",
    displayName: "Client create blocked",
  }));
});


// ---------- public review mirror (public_users/{uid}/reviews/{reviewId}) ----------
// The mirror is written only by aggregateReviewToUser_v2 with an anonymous
// schema (stars, comment, createdAt, createdAtMs). It must be world-readable
// and completely client-write-denied.

const PUBLIC_REVIEW = {
  stars: 5,
  comment: "Kind and easy to talk to.",
  createdAtMs: 1770000000000,
};

async function seedPublicReview(uid, reviewId = "review_1", data = PUBLIC_REVIEW) {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await context
      .firestore()
      .collection("public_users")
      .doc(uid)
      .collection("reviews")
      .doc(reviewId)
      .set(data);
  });
}

test("public review mirror is readable only after sign-in", async () => {
  const uid = "reviewed_listener";
  await seedPublicUser(uid);
  await seedPublicReview(uid);

  await assertFails(
    testEnv.unauthenticatedContext().firestore()
      .collection("public_users").doc(uid).collection("reviews").doc("review_1").get()
  );
  const db = testEnv.authenticatedContext("any_reader").firestore();
  await assertSucceeds(
    db.collection("public_users").doc(uid).collection("reviews").doc("review_1").get()
  );
});

test("public review mirror is listable after sign-in", async () => {
  const uid = "reviewed_listener_list";
  await seedPublicUser(uid);
  await seedPublicReview(uid, "review_1");
  await seedPublicReview(uid, "review_2");

  const db = testEnv.authenticatedContext("any_reader").firestore();
  await assertSucceeds(
    db.collection("public_users").doc(uid).collection("reviews").get()
  );
  await assertSucceeds(
    db
      .collection("public_users")
      .doc(uid)
      .collection("reviews")
      .orderBy("createdAtMs", "desc")
      .limit(20)
      .get()
  );
});

test("public review mirror is readable and listable by authenticated clients", async () => {
  const uid = "reviewed_listener_auth";
  await seedPublicUser(uid);
  await seedPublicReview(uid);

  const db = testEnv.authenticatedContext("some_other_user").firestore();
  await assertSucceeds(
    db.collection("public_users").doc(uid).collection("reviews").doc("review_1").get()
  );
  await assertSucceeds(
    db.collection("public_users").doc(uid).collection("reviews").get()
  );
});

test("public review mirror rejects client creates from every role", async () => {
  const uid = "reviewed_listener_create";
  await seedPublicUser(uid);

  const payload = { stars: 5, comment: "forged", createdAtMs: 1 };
  const contexts = [
    ["unauthenticated", testEnv.unauthenticatedContext()],
    ["authenticated", testEnv.authenticatedContext("random_user")],
    ["profile owner", testEnv.authenticatedContext(uid)],
  ];

  for (const [, ctx] of contexts) {
    await assertFails(
      ctx
        .firestore()
        .collection("public_users")
        .doc(uid)
        .collection("reviews")
        .doc("forged_review")
        .set(payload)
    );
  }
});

test("public review mirror rejects client updates from every role", async () => {
  const uid = "reviewed_listener_update";
  await seedPublicUser(uid);
  await seedPublicReview(uid);

  const contexts = [
    testEnv.unauthenticatedContext(),
    testEnv.authenticatedContext("random_user"),
    testEnv.authenticatedContext(uid),
  ];

  for (const ctx of contexts) {
    await assertFails(
      ctx
        .firestore()
        .collection("public_users")
        .doc(uid)
        .collection("reviews")
        .doc("review_1")
        .update({ stars: 1 })
    );
  }
});

test("public review mirror rejects client deletes from every role", async () => {
  const uid = "reviewed_listener_delete";
  await seedPublicUser(uid);
  await seedPublicReview(uid);

  const contexts = [
    testEnv.unauthenticatedContext(),
    testEnv.authenticatedContext("random_user"),
    testEnv.authenticatedContext(uid),
  ];

  for (const ctx of contexts) {
    await assertFails(
      ctx
        .firestore()
        .collection("public_users")
        .doc(uid)
        .collection("reviews")
        .doc("review_1")
        .delete()
    );
  }
});

test("public_users needs sign-in to read and denies client writes", async () => {
  const uid = "parent_public_user";
  await seedPublicUser(uid);

  const anon = testEnv.unauthenticatedContext().firestore();
  await assertFails(anon.collection("public_users").doc(uid).get());
  await assertSucceeds(
    testEnv.authenticatedContext("any_reader").firestore()
      .collection("public_users").doc(uid).get()
  );
  await assertFails(
    anon.collection("public_users").doc(uid).update({ displayName: "nope" })
  );
  await assertFails(
    anon.collection("public_users").doc("brand_new").set({ uid: "brand_new" })
  );
});

test("raw top-level reviews stay private despite the public mirror", async () => {
  const reviewId = "raw_review_1";
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await context.firestore().collection("reviews").doc(reviewId).set({
      reviewerId: "reviewer_uid",
      reviewedUserId: "listener_uid",
      stars: 5,
      comment: "raw review with identity",
      callId: "call_123",
    });
  });

  const anon = testEnv.unauthenticatedContext().firestore();
  await assertFails(anon.collection("reviews").doc(reviewId).get());

  const stranger = testEnv.authenticatedContext("unrelated_user").firestore();
  await assertFails(stranger.collection("reviews").doc(reviewId).get());
});

test("money, call and chat rules remain closed to clients", async () => {
  const uid = "unaffected_rules_user";
  const anon = testEnv.unauthenticatedContext().firestore();
  const user = testEnv.authenticatedContext(uid).firestore();

  await assertFails(anon.collection("wallet_transactions").doc("wt1").get());
  await assertFails(
    user.collection("wallet_transactions").doc("wt1").set({ userId: uid, amount: 1 })
  );
  await assertFails(
    user.collection("payment_orders").doc("po1").set({ userId: uid, amount: 1 })
  );
  await assertFails(
    user.collection("withdrawal_requests").doc("wr1").set({ userId: uid, amount: 1 })
  );
  await assertFails(user.collection("wallet_locks").doc("wl1").get());
  await assertFails(user.collection("admin_logs").doc("al1").get());
  await assertFails(user.collection("calls").doc("c1").set({ callerId: uid }));
  await assertFails(
    user.collection("chat_sessions").doc("cs1").set({ speakerId: uid })
  );
  await assertFails(
    user.collection("users").doc(uid).collection("notifications").doc("n1").set({ seen: true })
  );
});

test("a deleted account cannot be re-created with its old sign-in", async () => {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await context.firestore().collection("deleted_accounts").doc("gone_user").set({deletedAtMs: 1});
  });
  const db = testEnv.authenticatedContext("gone_user").firestore();
  await assertFails(db.collection("users").doc("gone_user").set(baseUserDoc("gone_user")));
  const ok = testEnv.authenticatedContext("new_user").firestore();
  await assertSucceeds(ok.collection("users").doc("new_user").set(baseUserDoc("new_user")));
  // Nobody can read or write the markers from the app.
  await assertFails(db.collection("deleted_accounts").doc("gone_user").get());
});

test("profile text has length limits and photos must be the person's own upload", async () => {
  const uid = "limits_user";
  await seedUser(uid);
  const db = testEnv.authenticatedContext(uid).firestore();
  const me = db.collection(USERS).doc(uid);
  const own = `https://firebasestorage.googleapis.com/v0/b/friendify-ef682.firebasestorage.app/o/profile_photos%2F${uid}%2Fprofile.jpg?alt=media&token=abc`;
  await assertSucceeds(me.update({ photoURL: own }));
  await assertSucceeds(me.update({ photoURL: "" }));
  await assertFails(me.update({ photoURL: "https://evil.example/track.gif" }));
  await assertFails(me.update({ photoURL: own.replace(uid, "someone_else") }));
  await assertSucceeds(me.update({ displayName: "Aarav Sharma", bio: "x".repeat(280) }));
  await assertFails(me.update({ displayName: "x".repeat(61) }));
  await assertFails(me.update({ bio: "x".repeat(301) }));
  await assertFails(me.update({ city: "x".repeat(81) }));
});

test("sign-up can't store a huge email or its own date", async () => {
  const db = testEnv.authenticatedContext("new_user").firestore();
  const ref = db.collection(USERS).doc("new_user");
  await assertFails(ref.set({
    ...baseUserDoc("new_user"), email: "x".repeat(321),
  }));
  await assertFails(ref.set({
    ...baseUserDoc("new_user"), createdAt: new Date("2200-01-01T00:00:00.000Z"),
  }));
  await assertSucceeds(ref.set(baseUserDoc("new_user")));
});

test("the whole Create profile page can be saved at once", async () => {
  const page = {
    displayName: "Asha K",
    birthDate: "1998-05-04",
    zodiac: "Taurus",
    gender: "Female",
    occupation: "Student",
    country: "India",
    state: "Delhi",
    city: "New Delhi",
    lastSeen: firebase.firestore.FieldValue.serverTimestamp(),
  };
  const full = {
    ...baseUserDoc("me"),
    bio: "b".repeat(300),
    topics: Array.from({ length: 20 }, (_, i) => `topic ${i}`),
    languages: ["Hindi", "English"],
    following: Array.from({ length: 200 }, (_, i) => `user_${i}`),
    fcmTokens: Array.from({ length: 20 }, (_, i) => `token_${i}`),
    refundDebtCredits: 0,
    adminBlocked: false,
  };
  for (const start of [baseUserDoc("me"), full]) {
    await seedUser("me", start);
    const ref = testEnv.authenticatedContext("me").firestore()
      .collection(USERS).doc("me");
    await assertSucceeds(ref.set(page, { merge: true }));

    // Alone or hidden in the page, none of these may change or disappear.
    for (const field of [
      "credits", "reservedCredits", "earningsCredits",
      "platformRevenueCredits", "followersCount", "level", "ratingAvg",
      "ratingCount", "ratingSum", "activeCallId", "isOnCall", "email", "uid",
      "adminBlocked", "refundDebtCredits", "createdAt",
    ]) {
      const value = field === "adminBlocked" ? null : 777;
      await assertFails(ref.update({ [field]: value }));
      await assertFails(ref.set({ ...page, [field]: value }, { merge: true }));
      if (field in start) {
        await assertFails(ref.update({
          [field]: firebase.firestore.FieldValue.delete(),
        }));
      }
    }
  }
});

test("nobody can fill their own record with huge lists", async () => {
  const huge = (count, size) => Array.from({ length: count }, () => "x".repeat(size));
  await seedUser("me");
  const users = testEnv.authenticatedContext("me").firestore().collection(USERS);
  for (const [field, list] of [
    ["topics", huge(20, 45000)], ["languages", huge(1, 1201)],
    ["following", huge(2000, 450)], ["blocked", huge(2001, 1)],
    ["fcmTokens", huge(20, 45000)], ["favoriteListeners", huge(500, 1800)],
    ["topics", huge(21, 1)], ["topics", "text"], ["topics", { a: "b" }],
  ]) {
    await assertFails(users.doc("me").update({ [field]: list }));
  }
  await assertFails(users.doc("me").update({ lastSeen: "x".repeat(900000) }));

  // The most a real person can have still fits.
  await assertSucceeds(users.doc("me").update({
    topics: huge(20, 40), languages: huge(20, 30),
  }));
  await assertSucceeds(users.doc("me").update({ following: huge(2000, 28) }));
  await assertSucceeds(users.doc("me").update({ blocked: huge(2000, 28) }));
  await assertSucceeds(users.doc("me").update({ fcmTokens: huge(20, 200) }));
  await assertSucceeds(users.doc("me").update({ favoriteListeners: huge(500, 28) }));

  const fresh = testEnv.authenticatedContext("new_one", {
    email: "new_one@example.test",
  }).firestore().collection(USERS).doc("new_one");
  const doc = {
    ...baseUserDoc("new_one"),
    createdAt: firebase.firestore.FieldValue.serverTimestamp(),
    lastSeen: firebase.firestore.FieldValue.serverTimestamp(),
  };
  await assertFails(fresh.set({ ...doc, blocked: huge(20, 45000) }));
  await assertSucceeds(fresh.set(doc));
});
