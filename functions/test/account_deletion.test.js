const test = require("node:test");
const assert = require("node:assert/strict");
const { deleteUserAccountData, deletionBlockers } = require("../src/account_deletion");

// Tiny in-memory Firestore: enough for the deletion helper.
function fakeDb(seed) {
  const store = new Map(Object.entries(seed));
  const docRef = (path) => {
    const parts = path.split("/");
    return {
      id: parts[parts.length - 1],
      path,
      get parent() {
        const colPath = parts.slice(0, -1).join("/");
        return { parent: parts.length > 2 ? docRef(parts.slice(0, -2).join("/")) : null, path: colPath };
      },
      collection: (name) => colRef(`${path}/${name}`),
      async get() {
        return { exists: store.has(path), data: () => ({ ...(store.get(path) || {}) }) };
      },
      async set(data, opts) {
        store.set(path, opts && opts.merge ? { ...(store.get(path) || {}), ...data } : { ...data });
      },
      async delete() { store.delete(path); },
    };
  };
  const query = (match, filters = []) => ({
    where: (f, _op, v) => query(match, [...filters, [f, v]]),
    limit: () => query(match, filters),
    async get() {
      const docs = [...store.keys()]
        .filter(match)
        .filter((p) => filters.every(([f, v]) => (store.get(p) || {})[f] === v))
        .map((p) => ({ id: docRef(p).id, ref: docRef(p) }));
      return { empty: docs.length === 0, size: docs.length, docs };
    },
  });
  const colRef = (colPath) => ({
    doc: (id) => docRef(`${colPath}/${id}`),
    ...query((p) => p.startsWith(`${colPath}/`) && p.split("/").length === colPath.split("/").length + 1),
  });
  return {
    store,
    collection: (name) => colRef(name),
    collectionGroup: (name) => query((p) => { const s = p.split("/"); return s.length >= 2 && s[s.length - 2] === name; }),
    batch() {
      const ops = [];
      return {
        delete: (ref) => ops.push(() => ref.delete()),
        set: (ref, data) => ops.push(() => {
          const prev = store.get(ref.path);
          if (!prev) return;
          const next = { ...prev };
          for (const [k, v] of Object.entries(data)) next[k] = v && v.inc !== undefined ? (prev[k] || 0) + v.inc : v;
          store.set(ref.path, next);
        }),
        commit: async () => { for (const op of ops) await op(); },
      };
    },
  };
}

test("approved deletion removes the person's data and keeps payment and safety records", async () => {
  const db = fakeDb({
    "users/u1": { following: ["u2"], displayName: "Gone" },
    "users/u1/notifications/n1": { text: "x" },
    "users/u1/saved_posts/p9": { postId: "p9" },
    "public_users/u1": { displayName: "Gone" },
    "public_users/u1/reviews/r1": { stars: 5 },
    "social_posts/p1": { ownerId: "u1" },
    "social_posts/p1/likes/u2": { uid: "u2" },
    "social_posts/p1/comments/c1": { uid: "u2" },
    "users/u2/saved_posts/p1": { postId: "p1" },
    "social_posts/p2": { ownerId: "u2", likeCount: 3, commentCount: 2 },
    "social_posts/p2/likes/u1": { uid: "u1" },
    "social_posts/p2/comments/c2": { uid: "u1" },
    "social_posts/p2/comments/c3": { uid: "u3" },
    "user_followers/u1/followers/u2": { followerId: "u2" },
    "users/u2": { following: ["u1"] },
    "calls/call1": { callerId: "u1" },
    "wallet_transactions/t1": { userId: "u1" },
    "reports/rep1": { reportedUserId: "u1" },
  });
  const deletedLogins = [];
  const deletedPrefixes = [];

  const res = await deleteUserAccountData({
    db,
    auth: { deleteUser: async (uid) => deletedLogins.push(uid) },
    bucket: { deleteFiles: async ({ prefix }) => deletedPrefixes.push(prefix) },
    increment: (n) => ({ inc: n }),
    userId: "u1",
  });

  assert.equal(res.ok, true, res.errors.join("; "));
  const left = [...db.store.keys()].sort();
  assert.deepEqual(left, [
    "calls/call1",
    "deleted_accounts/u1",
    "reports/rep1",
    "social_posts/p2",
    "social_posts/p2/comments/c3",
    "users/u2",
    "wallet_transactions/t1",
  ]);
  assert.equal(db.store.get("social_posts/p2").likeCount, 2);
  assert.equal(db.store.get("social_posts/p2").commentCount, 1);
  assert.deepEqual(deletedLogins, ["u1"]);
  assert.deepEqual(deletedPrefixes, ["profile_photos/u1/", "social_uploads/u1/"]);
});

test("a missing login is not treated as a failure", async () => {
  const db = fakeDb({ "users/u1": {} });
  const res = await deleteUserAccountData({
    db,
    auth: { deleteUser: async () => { const e = new Error("gone"); e.code = "auth/user-not-found"; throw e; } },
    bucket: { deleteFiles: async () => {} },
    increment: (n) => ({ inc: n }),
    userId: "u1",
  });
  assert.equal(res.ok, true);
  assert.equal(res.loginDeleted, "already-gone");
});

test("deletion waits for a live call, held credits or a pending withdrawal", () => {
  assert.deepEqual(deletionBlockers({ credits: 200, earningsCredits: 50 }, 0), []);
  assert.equal(deletionBlockers({ activeCallId: "c1" }, 0).length, 1);
  assert.equal(deletionBlockers({ reservedCredits: 30 }, 0).length, 1);
  assert.equal(deletionBlockers({}, 1).length, 1);
});
