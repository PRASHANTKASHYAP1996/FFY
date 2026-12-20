// Removes a person's account and the personal data tied to it, after the
// Friendify team approves their delete-account request.
//
// Deleted: login, private profile and its sub-collections, public profile and
// the reviews shown on it, their posts (with likes, comments, shares, saves and
// images), their likes and comments on other people's posts, follower links,
// and their uploaded photos.
//
// Kept on purpose (payment, safety and legal records, as the privacy policy
// says): calls, wallet transactions, withdrawals, payment orders, reports,
// chat sessions, the delete request itself and the admin audit log.

const BATCH_SIZE = 250;

async function deleteQueryDocs(db, query, onEach) {
  let deleted = 0;
  while (true) {
    const snap = await query.limit(BATCH_SIZE).get();
    if (snap.empty) return deleted;
    const batch = db.batch();
    for (const doc of snap.docs) {
      if (onEach) onEach(doc, batch);
      batch.delete(doc.ref);
    }
    await batch.commit();
    deleted += snap.size;
    if (snap.size < BATCH_SIZE) return deleted;
  }
}

async function safeStep(summary, name, fn) {
  try {
    summary[name] = await fn();
  } catch (e) {
    summary.errors.push(`${name}: ${(e && e.message) || e}`);
  }
}

async function deleteUserAccountData({ db, auth, bucket, increment, userId }) {
  const uid = String(userId || "").trim();
  if (!uid) throw new Error("userId required");

  const summary = { errors: [] };
  const userRef = db.collection("users").doc(uid);
  const publicRef = db.collection("public_users").doc(uid);

  // A marker that stops the old sign-in from re-creating the profile.
  await safeStep(summary, "markerWritten", async () => {
    await db.collection("deleted_accounts").doc(uid).set({
      deletedAtMs: Date.now(),
    });
    return true;
  });

  // Emptying "following" lets the follower trigger remove this person from
  // everyone else's follower list and fix their follower counts; "deleted"
  // makes the public-profile trigger remove the public copy.
  await safeStep(summary, "followingCleared", async () => {
    const snap = await userRef.get();
    if (!snap.exists) return false;
    await userRef.set({ following: [], deleted: true }, { merge: true });
    return true;
  });

  // Sign-in goes first so the person cannot keep using the app while their
  // data is being removed.
  await safeStep(summary, "loginDeleted", async () => {
    try {
      await auth.deleteUser(uid);
      return true;
    } catch (e) {
      if (e && e.code === "auth/user-not-found") return "already-gone";
      throw e;
    }
  });

  await safeStep(summary, "postsDeleted", async () => {
    const posts = await db
      .collection("social_posts")
      .where("ownerId", "==", uid)
      .get();
    let count = 0;
    for (const post of posts.docs) {
      for (const child of ["likes", "comments", "shares"]) {
        await deleteQueryDocs(db, post.ref.collection(child));
      }
      await deleteQueryDocs(
        db,
        db.collectionGroup("saved_posts").where("postId", "==", post.id)
      );
      await post.ref.delete();
      count += 1;
    }
    return count;
  });

  await safeStep(summary, "commentsDeleted", () =>
    deleteQueryDocs(
      db,
      db.collectionGroup("comments").where("uid", "==", uid),
      (doc, batch) => {
        const postRef = doc.ref.parent.parent;
        if (postRef) batch.set(postRef, { commentCount: increment(-1) }, { merge: true });
      }
    )
  );

  await safeStep(summary, "likesDeleted", () =>
    deleteQueryDocs(
      db,
      db.collectionGroup("likes").where("uid", "==", uid),
      (doc, batch) => {
        const postRef = doc.ref.parent.parent;
        if (postRef) batch.set(postRef, { likeCount: increment(-1) }, { merge: true });
      }
    )
  );

  await safeStep(summary, "followersDeleted", async () => {
    const root = db.collection("user_followers").doc(uid);
    const n = await deleteQueryDocs(db, root.collection("followers"));
    await root.delete();
    return n;
  });

  await safeStep(summary, "publicProfileDeleted", async () => {
    await deleteQueryDocs(db, publicRef.collection("reviews"));
    await publicRef.delete();
    return true;
  });

  await safeStep(summary, "privateProfileDeleted", async () => {
    await deleteQueryDocs(db, userRef.collection("saved_posts"));
    await deleteQueryDocs(db, userRef.collection("notifications"));
    await userRef.delete();
    return true;
  });

  await safeStep(summary, "filesDeleted", async () => {
    if (!bucket) return false;
    await bucket.deleteFiles({ prefix: `profile_photos/${uid}/` });
    await bucket.deleteFiles({ prefix: `social_uploads/${uid}/` });
    return true;
  });

  summary.ok = summary.errors.length === 0;
  return summary;
}

// Things that must be settled before an account is removed: a live call,
// credits held for a call, or a withdrawal still being paid. Returns short
// reasons; empty means it is safe to go ahead. Wallet balance and unpaid
// earnings do not block, but are written into the audit record.
function deletionBlockers(user = {}, pendingWithdrawals = 0) {
  const out = [];
  if (String(user.activeCallId || "").trim() || user.isOnCall === true) {
    out.push("the person is on a call");
  }
  if (Number(user.reservedCredits || 0) > 0) {
    out.push("credits are held for a call");
  }
  if (pendingWithdrawals > 0) out.push("a withdrawal is still pending");
  return out;
}

module.exports = { deleteUserAccountData, deletionBlockers };
