const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const { admin } = require("../src/shared");
const {
  _assertNotBanned,
  _buildSocialPostDoc,
  _notificationReadPatch,
  _requireCreatePostDraft,
  _savedPostDoc,
} = require("../src/social");

test("social post draft requires authenticated owner storage path", () => {
  const draft = _requireCreatePostDraft({
    postId: "post_123",
    caption: "Hello Friendify",
    imageURL: "https://firebasestorage.googleapis.com/post.jpg",
    imagePath: "social_uploads/user_123/post_123.jpg",
    isStory: false,
  }, "user_123");

  assert.equal(draft.postId, "post_123");
  assert.equal(draft.caption, "Hello Friendify");
  assert.equal(draft.isStory, false);

  assert.throws(
    () => _requireCreatePostDraft({
      postId: "post_123",
      caption: "Hello Friendify",
      imageURL: "https://firebasestorage.googleapis.com/post.jpg",
      imagePath: "social_uploads/other_user/post_123.jpg",
      isStory: false,
    }, "user_123"),
    (err) => err && err.code === "invalid-argument" &&
      err.message === "invalid_image_path"
  );
});

test("social post builder uses server owner profile and zero counters", () => {
  const now = 1770000000000;
  const post = _buildSocialPostDoc({
    draft: {
      postId: "post_123",
      caption: "A post",
      imageURL: "https://example.com/post.jpg",
      imagePath: "social_uploads/user_123/post_123.jpg",
      isStory: false,
    },
    uid: "user_123",
    owner: {
      displayName: "Server Name",
      photoURL: "https://example.com/me.jpg",
    },
    now,
  });

  assert.equal(post.ownerId, "user_123");
  assert.equal(post.ownerName, "Server Name");
  assert.equal(post.caption, "A post");
  assert.equal(post.likeCount, 0);
  assert.equal(post.commentCount, 0);
  assert.equal(post.shareCount, 0);
  assert.equal(post.createdAtMs, now);
  assert.equal(post.expiresAtMs, 0);
});

test("saved post doc stores only bookmark fields", () => {
  const doc = _savedPostDoc("post_123", 1770000000000);
  assert.deepEqual(Object.keys(doc).sort(), [
    "postId",
    "savedAt",
    "savedAtMs",
  ]);
  assert.equal(doc.postId, "post_123");
  assert.equal(doc.savedAtMs, 1770000000000);
});

test("notification read patch only marks read metadata", () => {
  const patch = _notificationReadPatch(1770000000000);
  assert.deepEqual(Object.keys(patch).sort(), [
    "read",
    "readAt",
    "readAtMs",
  ]);
  assert.equal(patch.read, true);
  assert.equal(patch.readAtMs, 1770000000000);
});


// ---------- public review mirror writer contract ----------
// aggregateReviewToUser_v2 is a Firestore onCreate trigger, so its write is
// asserted here as a source contract: the mirror payload must be an explicit
// anonymous allowlist, never a spread of the client-authored review document.

function publicReviewMirrorWriteBlock() {
  const source = fs.readFileSync(
    path.join(__dirname, "..", "src", "triggers.js"),
    "utf8"
  );
  const start = source.indexOf('.collection("public_users")');
  assert.ok(start > -1, "public review mirror write must exist");
  const reviewsAt = source.indexOf('.collection("reviews")', start);
  assert.ok(reviewsAt > -1, "mirror must target the reviews subcollection");
  const setAt = source.indexOf(".set(", reviewsAt);
  assert.ok(setAt > -1, "mirror must perform a set()");

  // Bound the slice to the balanced set(...) call so the assertions cannot
  // read into unrelated code that follows this trigger.
  const open = source.indexOf("(", setAt);
  let depth = 0;
  let end = -1;
  for (let i = open; i < source.length; i += 1) {
    if (source[i] === "(") depth += 1;
    else if (source[i] === ")") {
      depth -= 1;
      if (depth === 0) {
        end = i + 1;
        break;
      }
    }
  }
  assert.ok(end > -1, "mirror set() call must be balanced");
  return source.slice(open, end);
}

test("public review mirror writes only the anonymous allowlisted schema", () => {
  const block = publicReviewMirrorWriteBlock();
  for (const field of ["stars", "comment", "createdAt", "createdAtMs"]) {
    assert.ok(block.includes(field), `mirror must write ${field}`);
  }
});

test("public review mirror never writes identifying or private fields", () => {
  const block = publicReviewMirrorWriteBlock();
  const forbidden = [
    "reviewerId",
    "reviewedUserId",
    "uid",
    "email",
    "phone",
    "callId",
    "chatSessionId",
    "sessionId",
    "ip",
    "device",
    "invalidReason",
    "aggregationSkipped",
    "amount",
    "paymentId",
    "orderId",
  ];
  for (const field of forbidden) {
    assert.ok(
      !block.includes(field),
      `mirror must not write forbidden field ${field}`
    );
  }
});

test("public review mirror cannot copy client-supplied extra fields", () => {
  const block = publicReviewMirrorWriteBlock();
  // A spread of the source review document would leak arbitrary client fields.
  assert.ok(!block.includes("...data"), "mirror must not spread review data");
  assert.ok(!block.includes("...snap"), "mirror must not spread the snapshot");
  assert.ok(
    !/\.\.\.[A-Za-z_$]/.test(block),
    "mirror payload must not use any spread"
  );
  // The comment is sanitized and length-capped rather than passed through raw.
  assert.ok(block.includes("slice("), "comment must be length-capped");
});

test("spam limit: comments stop after the per-minute cap and reset next minute", () => {
  const { nextSocialRateState, SOCIAL_RATE_LIMITS } = require("../src/social");
  const limits = SOCIAL_RATE_LIMITS.comment;
  const t0 = 1_800_000_000_000;
  let state = null;
  for (let i = 0; i < limits.perMinute; i += 1) {
    const next = nextSocialRateState(state, t0 + i, limits);
    assert.equal(next.allowed, true);
    state = next.state;
  }
  assert.equal(nextSocialRateState(state, t0 + 100, limits).allowed, false);
  assert.equal(nextSocialRateState(state, t0 + 60_000, limits).allowed, true);
  const hourFull = { minute: -1, minuteCount: 0, hour: Math.floor(t0 / 3600000), hourCount: limits.perHour };
  assert.equal(nextSocialRateState(hourFull, t0, limits).allowed, false);
});

test("social post draft allows a text-only thought, but still needs words", () => {
  const draft = _requireCreatePostDraft({ postId: "post_9", caption: "Breathing helps." }, "user_123");
  assert.equal(draft.imageURL, "");
  assert.equal(draft.imagePath, "");
  assert.throws(() => _requireCreatePostDraft({ postId: "post_9", caption: "" }, "user_123"));
  assert.throws(() => _requireCreatePostDraft(
    { postId: "post_9", caption: "x", imageURL: "https://a/b.jpg" }, "user_123"));
});

test("public profile leaves the gender out", () => {
  const { _buildPublicUserProjection } = require("../src/triggers");
  const profile = _buildPublicUserProjection("u1", { gender: "Female" });
  assert.ok(!("gender" in profile), "others never see gender");
});

test("a banned person can't post, like, share or comment", async (t) => {
  const users = { banned: { adminBlocked: true }, fine: {} };
  t.mock.getter(admin, "firestore", () => () => ({
    collection: () => ({
      doc: (uid) => ({
        get: async () => ({
          exists: uid in users,
          data: () => users[uid],
        }),
      }),
    }),
  }));
  await assert.rejects(_assertNotBanned("banned"), /account_restricted/);
  await _assertNotBanned("fine");
  await _assertNotBanned("no_profile");

  const source = fs.readFileSync(
    path.join(__dirname, "..", "src", "social.js"), "utf8");
  for (const name of ["createSocialPost_v1", "likeSocialPost_v1",
    "shareSocialPost_v1", "addSocialPostComment_v1"]) {
    const start = source.indexOf(`const ${name} =`);
    const body = source.slice(start, source.indexOf("runTransaction", start));
    assert.ok(body.includes("await assertNotBanned(uid)"), name);
  }
});

test("a banned person can't ask for a withdrawal", () => {
  const source = fs.readFileSync(
    path.join(__dirname, "..", "src", "payments.js"), "utf8");
  const start = source.indexOf('"requestWithdrawal_v1"');
  const banAt = source.indexOf("user.adminBlocked === true", start);
  const writeAt = source.indexOf("tx.set(", start);
  assert.ok(start > 0 && banAt > start && banAt < writeAt);
});

test("deleting reported content keeps the reports open, with a copy", async (t) => {
  const reports = {
    open_post: { type: "social_post", postId: "p1" },
    has_copy: {
      type: "social_post", postId: "p1", status: "open",
      evidenceImagePath: "report_evidence/p1/1.jpg", postCaption: "old words",
    },
    open_comment: { type: "social_comment", postId: "p1", commentId: "c1" },
    closed: { type: "social_post", postId: "p1", status: "reviewed" },
  };
  const patches = {};
  const copies = [];
  const docs = Object.entries(reports).map(([id, data]) => ({
    id, ref: id, data: () => data, get: (field) => data[field],
  }));
  const firestore = Object.assign(() => ({
    collection: () => ({ where: () => ({ get: async () => ({ docs }) }) }),
    batch: () => ({
      update: (ref, patch) => { patches[ref] = patch; },
      commit: async () => {},
    }),
  }), { FieldValue: { serverTimestamp: () => "now" } });
  t.mock.getter(admin, "firestore", () => firestore);
  t.mock.getter(admin, "storage", () => () => ({
    bucket: () => ({
      file: (name) => ({
        name,
        getMetadata: async () => [{ generation: "77", contentType: "image/png" }],
        copy: async (to, options) => { copies.push([name, to.name, options]); },
      }),
    }),
  }));
  const { markReportsContentDeleted } = require("../src/shared");
  const post = {
    ownerId: "bad", caption: "the words", imagePath: "social_uploads/bad/p1.jpg",
  };

  assert.equal(
    await markReportsContentDeleted({ postId: "p1", deletedBy: "bad", post }), 3);
  assert.deepEqual(Object.keys(patches).sort(),
    ["has_copy", "open_comment", "open_post"]);
  for (const patch of Object.values(patches)) {
    assert.ok(!("status" in patch), "still open for the admin");
    assert.equal(patch.contentDeletedBy, "bad");
  }
  assert.equal(patches.open_post.postCaption, "the words");
  assert.equal(patches.open_post.evidenceImagePath, "report_evidence/p1/77.jpg");
  assert.ok(!("evidenceImagePath" in patches.has_copy), "the first copy stays");
  assert.deepEqual(copies, [[
    "social_uploads/bad/p1.jpg", "report_evidence/p1/77.jpg",
    { contentType: "image/png", metadata: { source: "report" } },
  ]]);

  for (const key of Object.keys(patches)) delete patches[key];
  assert.equal(await markReportsContentDeleted(
    { postId: "p1", commentId: "c1", deletedBy: "bad" }), 1);
  assert.deepEqual(Object.keys(patches), ["open_comment"]);
});
