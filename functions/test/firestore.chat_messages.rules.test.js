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

const PROJECT_ID = "friendify-chat-message-rules";
const CHAT_SESSIONS = "chat_sessions";
const MESSAGES = "messages";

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

async function seedSession(sessionId, data) {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await context.firestore().collection(CHAT_SESSIONS).doc(sessionId).set(data);
  });
}

function canonicalSessionDoc({ speakerId, listenerId }) {
  return {
    sessionId: `${speakerId}_${listenerId}`,
    speakerId,
    listenerId,
    pairUserA: speakerId,
    pairUserB: listenerId,
    participantIds: [speakerId, listenerId],
    pairKey: `${speakerId}_${listenerId}`,
  };
}

function messagePayload({ senderId, receiverId, overrides = {} }) {
  return {
    text: "hello",
    type: "text",
    senderId,
    receiverId,
    createdAt: firebase.firestore.FieldValue.serverTimestamp(),
    createdAtMs: 1713916800000,
    seen: false,
    ...overrides,
  };
}

test("valid canonical parent session allows legitimate message create", async () => {
  const sessionId = "speaker_a_listener_b";
  await seedSession(
    sessionId,
    canonicalSessionDoc({
      speakerId: "speaker_a",
      listenerId: "listener_b",
    }),
  );

  const senderDb = testEnv.authenticatedContext("speaker_a").firestore();
  const write = senderDb
    .collection(CHAT_SESSIONS)
    .doc(sessionId)
    .collection(MESSAGES)
    .doc("message_1")
    .set(
      messagePayload({
        senderId: "speaker_a",
        receiverId: "listener_b",
      }),
    );

  await assertSucceeds(write);
});

test("non-participant cannot create a chat message", async () => {
  const sessionId = "speaker_a_listener_b";
  await seedSession(
    sessionId,
    canonicalSessionDoc({
      speakerId: "speaker_a",
      listenerId: "listener_b",
    }),
  );

  const outsiderDb = testEnv.authenticatedContext("outsider_c").firestore();
  const write = outsiderDb
    .collection(CHAT_SESSIONS)
    .doc(sessionId)
    .collection(MESSAGES)
    .doc("message_outsider")
    .set(
      messagePayload({
        senderId: "outsider_c",
        receiverId: "listener_b",
      }),
    );

  await assertFails(write);
});

test("participant cannot spoof senderId or receiverId", async () => {
  const sessionId = "speaker_a_listener_b";
  await seedSession(
    sessionId,
    canonicalSessionDoc({
      speakerId: "speaker_a",
      listenerId: "listener_b",
    }),
  );

  const speakerDb = testEnv.authenticatedContext("speaker_a").firestore();
  const messagesRef = speakerDb
    .collection(CHAT_SESSIONS)
    .doc(sessionId)
    .collection(MESSAGES);

  await assertFails(
    messagesRef.doc("spoof_sender").set(
      messagePayload({
        senderId: "listener_b",
        receiverId: "speaker_a",
      }),
    ),
  );

  await assertFails(
    messagesRef.doc("spoof_receiver").set(
      messagePayload({
        senderId: "speaker_a",
        receiverId: "outsider_c",
      }),
    ),
  );
});

test("legacy parent session shape with canonical doc id still denies message create", async () => {
  const sessionId = "speaker_a_listener_b";
  await seedSession(sessionId, {
    sessionId,
    speakerId: "listener_b",
    listenerId: "speaker_a",
    pairUserA: "speaker_a",
    pairUserB: "listener_b",
    participantIds: ["speaker_a", "listener_b"],
    pairKey: sessionId,
  });

  const senderDb = testEnv.authenticatedContext("speaker_a").firestore();
  const write = senderDb
    .collection(CHAT_SESSIONS)
    .doc(sessionId)
    .collection(MESSAGES)
    .doc("message_legacy")
    .set(
      messagePayload({
        senderId: "speaker_a",
        receiverId: "listener_b",
      }),
    );

  await assertFails(write);
});

test("message create rejects empty, oversized, non-text, and missing timestamp payloads", async () => {
  const sessionId = "speaker_a_listener_b";
  await seedSession(
    sessionId,
    canonicalSessionDoc({
      speakerId: "speaker_a",
      listenerId: "listener_b",
    }),
  );

  const senderDb = testEnv.authenticatedContext("speaker_a").firestore();
  const messagesRef = senderDb
    .collection(CHAT_SESSIONS)
    .doc(sessionId)
    .collection(MESSAGES);

  async function assertRejected(messageId, overrides, omittedKeys = []) {
    const payload = messagePayload({
      senderId: "speaker_a",
      receiverId: "listener_b",
      overrides,
    });
    for (const key of omittedKeys) {
      delete payload[key];
    }

    await assertFails(messagesRef.doc(messageId).set(payload));
  }

  await assertRejected("empty_text", { text: "" });
  await assertRejected("huge_text", { text: "x".repeat(2001) });
  await assertRejected("system_type", { type: "system" });
  await assertRejected("missing_created_at", {}, ["createdAt"]);
  await assertRejected("missing_created_at_ms", {}, ["createdAtMs"]);
  await assertRejected("invalid_created_at_ms", { createdAtMs: 0 });
  // A made-up date: it breaks the page or stays on top for ever.
  await assertRejected("far_ms", { createdAtMs: 9000000000000000 });
  await assertRejected("next_week", { createdAtMs: Date.now() + 7 * 86400000 });
  await assertRejected("far_date", { createdAt: new Date("9999-01-01T00:00:00.000Z") });

  // A phone clock that runs an hour fast, or a message that waited offline.
  for (const [id, createdAtMs] of [
    ["fast_clock", Date.now() + 3600000],
    ["waited", Date.now() - 30 * 86400000],
  ]) {
    await assertSucceeds(messagesRef.doc(id).set(messagePayload({
      senderId: "speaker_a",
      receiverId: "listener_b",
      overrides: { createdAtMs },
    })));
  }
});

async function seedUser(userId, data) {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await context.firestore().collection("users").doc(userId).set(data);
  });
}

function sendAsSpeaker(sessionId, id) {
  return testEnv
    .authenticatedContext("speaker_a")
    .firestore()
    .collection(CHAT_SESSIONS)
    .doc(sessionId)
    .collection(MESSAGES)
    .doc(id)
    .set(messagePayload({ senderId: "speaker_a", receiverId: "listener_b" }));
}

test("cannot message someone who blocked you", async () => {
  const sessionId = "speaker_a_listener_b";
  await seedSession(sessionId, canonicalSessionDoc({ speakerId: "speaker_a", listenerId: "listener_b" }));
  await seedUser("speaker_a", { blocked: [] });
  await seedUser("listener_b", { blocked: ["speaker_a"] });
  await assertFails(sendAsSpeaker(sessionId, "m_blocked_by_receiver"));
});

test("cannot message someone you blocked", async () => {
  const sessionId = "speaker_a_listener_b";
  await seedSession(sessionId, canonicalSessionDoc({ speakerId: "speaker_a", listenerId: "listener_b" }));
  await seedUser("speaker_a", { blocked: ["listener_b"] });
  await seedUser("listener_b", { blocked: [] });
  await assertFails(sendAsSpeaker(sessionId, "m_sender_blocked"));
});

test("cannot message in a chat closed as blocked", async () => {
  const sessionId = "speaker_a_listener_b";
  await seedSession(sessionId, {
    ...canonicalSessionDoc({ speakerId: "speaker_a", listenerId: "listener_b" }),
    status: "blocked",
  });
  await assertFails(sendAsSpeaker(sessionId, "m_closed"));
});

test("unrelated block lists still allow messages", async () => {
  const sessionId = "speaker_a_listener_b";
  await seedSession(sessionId, canonicalSessionDoc({ speakerId: "speaker_a", listenerId: "listener_b" }));
  await seedUser("speaker_a", { blocked: ["someone_else"] });
  await seedUser("listener_b", { blocked: ["another_person"] });
  await assertSucceeds(sendAsSpeaker(sessionId, "m_ok"));
});

test("a person banned by an admin cannot message, the other one still can", async () => {
  const sessionId = "speaker_a_listener_b";
  await seedSession(sessionId, canonicalSessionDoc({ speakerId: "speaker_a", listenerId: "listener_b" }));
  await seedUser("speaker_a", { adminBlocked: true });
  await seedUser("listener_b", { adminBlocked: false });
  await assertFails(sendAsSpeaker(sessionId, "m_banned"));
  await assertSucceeds(
    testEnv.authenticatedContext("listener_b").firestore()
      .collection(CHAT_SESSIONS).doc(sessionId)
      .collection(MESSAGES).doc("m_reply")
      .set(messagePayload({ senderId: "listener_b", receiverId: "speaker_a" }))
  );
});
