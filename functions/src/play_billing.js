// Wallet top-ups bought through Google Play billing.
//
// The app buys a consumable pack (for example `credits_499`) and sends the
// purchase token here. We ask Google Play whether the purchase is real, then
// add the pack's credits to the wallet exactly once per purchase token.
const crypto = require("crypto");
const {GoogleAuth} = require("google-auth-library");
const {
  admin,
  functions,
  REGION,
  MAX_INSTANCES,
  strOr,
  intOr,
  walletTxRef,
  createWalletTxDoc,
  capEarningsToCredits,
  shortLogId,
  logEvent,
  logError,
} = require("./shared");

const PLAY_PACKAGE_NAME = "com.powerx.friendify";

// Product id in Play Console -> wallet credits (1 credit = Rs 1).
const PLAY_CREDIT_PACKS = Object.freeze({
  credits_99: 99,
  credits_199: 199,
  credits_499: 499,
  credits_999: 999,
});

function creditsForPlayProduct(productId) {
  const id = strOr(productId).trim();
  return Object.prototype.hasOwnProperty.call(PLAY_CREDIT_PACKS, id) ?
    PLAY_CREDIT_PACKS[id] :
    0;
}

function playPurchaseDocId(purchaseToken) {
  return crypto.createHash("sha256")
    .update(strOr(purchaseToken))
    .digest("hex");
}

function testPurchasesAllowed() {
  return strOr(process.env.ALLOW_PLAY_TEST_PURCHASES).trim() === "true";
}

/**
 * A new top-up first pays back money still owed from an earlier Google Play
 * refund. Returns the new balance, the debt left and how much was repaid.
 */
function applyRefundDebtToTopup({credits, debt, topup}) {
  const safeDebt = Math.max(0, intOr(debt, 0));
  const safeTopup = Math.max(0, intOr(topup, 0));
  const repaid = Math.min(safeDebt, safeTopup);
  return {
    newCredits: intOr(credits, 0) + safeTopup - repaid,
    newDebt: safeDebt - repaid,
    repaid,
  };
}

/**
 * Google refunded or voided a top-up: take the credits back. Only money the
 * user can freely spend is removed (not money held for a live call or a
 * withdrawal). Whatever can't be taken now becomes a debt that pauses
 * withdrawals and is repaid from the next top-up.
 */
function planPlayRefundReversal({user, purchaseCredits}) {
  const amount = Math.max(0, intOr(purchaseCredits, 0));
  const credits = Math.max(0, intOr(user && user.credits, 0));
  const reserved = Math.max(0, intOr(user && user.reservedCredits, 0));
  const pending = Math.max(0, intOr(user && user.pendingWithdrawalCredits, 0));
  const usable = Math.max(0, credits - reserved - pending);
  const deduct = Math.min(amount, usable);
  const newCredits = credits - deduct;
  const oldDebt = Math.max(0, intOr(user && user.refundDebtCredits, 0));
  return {
    deduct,
    debt: amount - deduct,
    newCredits,
    newEarningsCredits: capEarningsToCredits(
      user && user.earningsCredits,
      newCredits
    ),
    newRefundDebtCredits: oldDebt + (amount - deduct),
  };
}

/**
 * The caller spent refunded money on calls: works out what goes back from the
 * listeners. The newest calls come first. `spent` is the refunded money that
 * is no longer in the caller's wallet. `calls` are their charged calls since
 * the purchase, newest first, each with what its listener still has of it
 * (`unpaidEarning`); earnings already paid out stay with the listener.
 */
function planListenerReversals({spent, calls = []}) {
  let left = Math.max(0, intOr(spent, 0));
  const out = [];
  for (const call of calls) {
    if (left <= 0) break;
    const charge = Math.max(0, intOr(call.charge, 0));
    const open = Math.max(0, charge - intOr(call.reversedCharge, 0));
    const part = Math.min(left, open);
    if (part <= 0) continue;
    left -= part;
    const share = Math.floor(
      (part * Math.max(0, intOr(call.payout, 0))) / charge);
    out.push({
      callId: call.callId,
      listenerId: call.listenerId,
      chargeReversed: part,
      take: Math.min(share, Math.max(0, intOr(call.unpaidEarning, 0))),
    });
  }
  return out;
}

/**
 * How much of one call's earning its listener still has. Payouts use up the
 * oldest earnings first, so the balance is made of the newest ones.
 * `transactions` are the listener's since that earning.
 */
function unpaidEarningOfCall({user, callId, transactions = []}) {
  const millis = (tx) =>
    tx.createdAt && typeof tx.createdAt.toMillis === "function" ?
      tx.createdAt.toMillis() : 0;
  const earnings = transactions.filter((tx) => tx.type === "call_earning");
  const own = earnings.find((tx) => tx.callId === callId);
  if (!own) return 0;
  const newer = new Set(earnings
    .filter((tx) => tx !== own && millis(tx) > millis(own))
    .map((tx) => tx.callId));
  let ownAmount = 0;
  let newerAmount = 0;
  for (const tx of transactions) {
    if (tx.type !== "call_earning" && tx.type !== "earning_reversal") continue;
    if (tx.callId === callId) ownAmount += intOr(tx.amount, 0);
    else if (newer.has(tx.callId)) newerAmount += intOr(tx.amount, 0);
  }
  const pending = Math.max(0, intOr(user.pendingWithdrawalCredits, 0));
  const reserved = Math.max(0, intOr(user.reservedCredits, 0));
  const inBalance = Math.min(
    intOr(user.earningsCredits, 0) - pending - newerAmount,
    intOr(user.credits, 0) - pending - reserved
  );
  return Math.max(0, Math.min(ownAmount, inBalance));
}

/** Reads the calls a refunded top-up was spent on. Writes nothing. */
async function readCallsSpentSinceTx({tx, db, callerId, since}) {
  const walletSince = (userId, from) => tx.get(
    db.collection("wallet_transactions")
      .where("userId", "==", userId)
      .where("createdAt", ">=", from)
      // Newest first is the only order the live database has an index for.
      .orderBy("createdAt", "desc"));
  if (!since) return {calls: [], listeners: new Map()};

  const chargeSnap = await walletSince(callerId, since);
  const callIds = chargeSnap.docs
    .map((d) => d.data())
    .filter((t) => t.type === "call_charge" && intOr(t.amount, 0) < 0)
    .map((t) => strOr(t.callId).trim())
    .filter(Boolean);
  if (!callIds.length) return {calls: [], listeners: new Map()};

  const callSnaps = await tx.getAll(
    ...callIds.map((id) => db.collection("calls").doc(id)));
  const calls = callSnaps.filter((s) => s.exists).map((s) => {
    const c = s.data() || {};
    return {
      callId: s.id,
      listenerId: strOr(c.calleeId).trim(),
      charge: intOr(c.speakerCharge, 0),
      payout: intOr(c.listenerPayout, 0),
      reversedCharge: intOr(c.refundReversedCharge, 0),
      unpaidEarning: 0,
    };
  });

  const listeners = new Map();
  for (const listenerId of new Set(calls.map((c) => c.listenerId))) {
    if (!listenerId || listenerId === callerId) continue;
    const ref = db.collection("users").doc(listenerId);
    const [userSnap, txSnap] = await Promise.all([
      tx.get(ref), walletSince(listenerId, since),
    ]);
    if (!userSnap.exists) continue;
    const user = userSnap.data() || {};
    const transactions = txSnap.docs.map((d) => d.data() || {});
    listeners.set(listenerId, {ref, user});
    for (const call of calls) {
      if (call.listenerId !== listenerId) continue;
      call.unpaidEarning = unpaidEarningOfCall({
        user, callId: call.callId, transactions,
      });
    }
  }
  return {calls, listeners};
}

/** Takes the listeners' share back. Every read must be done by then. */
function writeListenerReversals({tx, db, docId, plans, listeners}) {
  let taken = 0;
  const left = new Map();
  for (const plan of plans) {
    tx.update(db.collection("calls").doc(plan.callId), {
      refundReversedCharge:
        admin.firestore.FieldValue.increment(plan.chargeReversed),
      refundReversedPayout: admin.firestore.FieldValue.increment(plan.take),
    });
    const listener = listeners.get(plan.listenerId);
    if (!listener || plan.take <= 0) continue;
    const now = left.get(plan.listenerId) || {
      credits: intOr(listener.user.credits, 0),
      earnings: intOr(listener.user.earningsCredits, 0),
    };
    now.credits -= plan.take;
    now.earnings -= plan.take;
    left.set(plan.listenerId, now);
    taken += plan.take;
    const txId = `play_${docId}_reversal_${plan.callId}`;
    tx.set(walletTxRef(db, txId), createWalletTxDoc({
      userId: plan.listenerId,
      type: "earning_reversal",
      amount: -plan.take,
      balanceAfter: now.credits,
      callId: plan.callId,
      status: "completed",
      method: "system",
      notes: "Google refunded the caller's payment for this call",
      source: "gateway",
      currency: "INR",
      direction: "debit",
      idempotencyKey: txId,
      metadata: {callId: plan.callId},
    }));
  }
  for (const [listenerId, now] of left) {
    tx.update(listeners.get(listenerId).ref, {
      credits: now.credits,
      earningsCredits: now.earnings,
    });
  }
  return taken;
}

/**
 * Checks a Google Play products.get record. Returns {ok, reason, test}.
 * purchaseState: 0 purchased, 1 cancelled, 2 pending.
 * purchaseType: missing for real money, 0 for license-tester purchases.
 */
function validatePlayPurchaseRecord(record, {uid, allowTest}) {
  if (!record || typeof record !== "object") {
    return {ok: false, reason: "missing_record"};
  }
  const state = intOr(record.purchaseState, -1);
  if (state === 2) return {ok: false, reason: "pending"};
  if (state !== 0) return {ok: false, reason: "not_purchased"};
  const test = record.purchaseType !== undefined &&
    record.purchaseType !== null &&
    intOr(record.purchaseType, -1) === 0;
  if (record.purchaseType !== undefined && record.purchaseType !== null &&
    !test) {
    // Promo codes and rewarded purchases are not sold credits.
    return {ok: false, reason: "unsupported_type"};
  }
  if (test && !allowTest) return {ok: false, reason: "test_not_allowed"};
  const owner = strOr(record.obfuscatedExternalAccountId).trim();
  if (!owner || owner !== strOr(uid).trim()) {
    return {ok: false, reason: "wrong_account"};
  }
  return {ok: true, reason: "", test};
}

const PLAY_API_BASE =
  "https://androidpublisher.googleapis.com/androidpublisher/v3/" +
  `applications/${PLAY_PACKAGE_NAME}/purchases/`;

let playAuth = null;
async function playRequest(options) {
  if (!playAuth) {
    playAuth = new GoogleAuth({
      scopes: ["https://www.googleapis.com/auth/androidpublisher"],
    });
  }
  const client = await playAuth.getClient();
  const res = await client.request(options);
  return res.data || {};
}

function playProductTokenUrl(productId, purchaseToken) {
  return `${PLAY_API_BASE}products/${encodeURIComponent(productId)}/tokens/` +
    `${encodeURIComponent(purchaseToken)}`;
}

async function fetchPlayPurchase(productId, purchaseToken) {
  return playRequest({
    url: playProductTokenUrl(productId, purchaseToken),
    method: "GET",
  });
}

// Only a clear refusal is final; busy, offline or sign-in errors are retried.
function playAckStateForError(status) {
  return [400, 404, 410].includes(status) ? "rejected" : "pending";
}

/**
 * Acknowledges the purchase on the server, so Google does not refund it
 * after 3 days even if the app never finishes the purchase on the phone.
 * Returns "done", "pending" (try again later) or "rejected" (Google will
 * never accept it).
 */
async function acknowledgePlayPurchase(productId, purchaseToken) {
  try {
    await playRequest({
      url: `${playProductTokenUrl(productId, purchaseToken)}:acknowledge`,
      method: "POST",
      data: {},
    });
    return "done";
  } catch (e) {
    const status = intOr(e && e.response && e.response.status, 0);
    const text = JSON.stringify((e && e.response && e.response.data) || {});
    // Already consumed or acknowledged by the phone: nothing left to do.
    if (status === 400 && /consum|acknowledg/i.test(text)) return "done";
    logError("payment.play.ack_failed", e, {status});
    return playAckStateForError(status);
  }
}

async function listVoidedPlayPurchases(startTimeMs) {
  const out = [];
  let pageToken = "";
  for (let page = 0; page < 20; page += 1) {
    const params = {
      startTime: String(startTimeMs),
      type: "0",
      maxResults: "1000",
    };
    if (pageToken) params.token = pageToken;
    const data = await playRequest({
      url: `${PLAY_API_BASE}voidedpurchases`,
      method: "GET",
      params,
    });
    for (const v of data.voidedPurchases || []) out.push(v);
    pageToken = strOr(data.tokenPagination &&
      data.tokenPagination.nextPageToken).trim();
    if (!pageToken) break;
  }
  return out;
}

const verifyPlayPurchase_v1 = functions
  .region(REGION)
  .runWith({maxInstances: MAX_INSTANCES})
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in first.");
    }
    const uid = context.auth.uid;
    const productId = strOr(data && data.productId).trim();
    const purchaseToken = strOr(data && data.purchaseToken).trim();
    const credits = creditsForPlayProduct(productId);
    if (!credits) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "Unknown pack."
      );
    }
    if (purchaseToken.length < 10 || purchaseToken.length > 4096) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "Invalid purchase."
      );
    }

    const db = admin.firestore();
    const docId = playPurchaseDocId(purchaseToken);
    const purchaseRef = db.collection("play_purchases").doc(docId);

    const existing = await purchaseRef.get();
    if (existing.exists) {
      const prev = existing.data() || {};
      if (prev.userId !== uid) {
        throw new functions.https.HttpsError(
          "permission-denied",
          "This purchase belongs to another account."
        );
      }
      return {ok: true, alreadyCredited: true, credits: intOr(prev.credits, 0)};
    }

    let record;
    try {
      record = await fetchPlayPurchase(productId, purchaseToken);
    } catch (e) {
      logError("payment.play.fetch_failed", e, {userId: shortLogId(uid)});
      throw new functions.https.HttpsError(
        "unavailable",
        "Couldn't check the payment with Google Play. Try again."
      );
    }

    const check = validatePlayPurchaseRecord(record, {
      uid,
      allowTest: testPurchasesAllowed(),
    });
    if (!check.ok) {
      logEvent("payment.play.rejected", {
        userId: shortLogId(uid),
        reason: check.reason,
      });
      const pending = check.reason === "pending";
      throw new functions.https.HttpsError(
        "failed-precondition",
        pending ?
          "Payment is still pending. Your wallet updates once it completes." :
          "This payment couldn't be confirmed.",
        {reason: check.reason}
      );
    }

    const userRef = db.collection("users").doc(uid);
    const txRef = walletTxRef(db, `play_${docId}_topup`);
    const orderId = strOr(record.orderId).trim();

    const result = await db.runTransaction(async (tx) => {
      const [purchaseSnap, userSnap] = await Promise.all([
        tx.get(purchaseRef),
        tx.get(userRef),
      ]);
      if (purchaseSnap.exists) {
        return {alreadyCredited: true};
      }
      if (!userSnap.exists) {
        throw new functions.https.HttpsError(
          "failed-precondition",
          "User profile missing"
        );
      }
      const user = userSnap.data() || {};
      const topup = applyRefundDebtToTopup({
        credits: user.credits,
        debt: user.refundDebtCredits,
        topup: credits,
      });
      const newCredits = topup.newCredits;
      const userUpdate = {
        credits: newCredits,
        lastSeen: admin.firestore.FieldValue.serverTimestamp(),
      };
      if (topup.repaid > 0) userUpdate.refundDebtCredits = topup.newDebt;
      tx.update(userRef, userUpdate);
      tx.set(purchaseRef, {
        userId: uid,
        productId,
        orderId,
        credits,
        refundDebtRepaid: topup.repaid,
        testPurchase: check.test,
        status: "credited",
        // Kept server-side only, so a retry job can acknowledge it.
        purchaseToken,
        ackState: intOr(record.acknowledgementState, 0) === 1 ?
          "done" : "pending",
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        createdAtMs: Date.now(),
      });
      tx.set(txRef, createWalletTxDoc({
        userId: uid,
        type: "topup",
        amount: credits,
        balanceAfter: newCredits,
        status: "completed",
        method: "google_play",
        notes: "Added money with Google Play",
        source: "gateway",
        currency: "INR",
        direction: "credit",
        paymentId: orderId,
        gateway: "google_play",
        idempotencyKey: `play_${docId}`,
        metadata: {productId, testPurchase: check.test},
      }));
      return {alreadyCredited: false};
    });

    if (!result.alreadyCredited &&
      intOr(record.acknowledgementState, 0) !== 1) {
      const ackState = await acknowledgePlayPurchase(productId, purchaseToken);
      await purchaseRef.set({ackState}, {merge: true}).catch((e) => {
        logError("payment.play.ack_state_write_failed", e, {});
      });
    }

    logEvent("payment.play.credited", {
      userId: shortLogId(uid),
      productId,
      already: result.alreadyCredited,
      test: check.test,
    });
    return {ok: true, alreadyCredited: result.alreadyCredited, credits};
  });

/**
 * Takes back one refunded or voided Google Play top-up. Safe to run again:
 * a purchase is reversed only once.
 */
async function reversePlayPurchase(db, voided) {
  const token = strOr(voided && voided.purchaseToken).trim();
  if (!token) return "no_token";
  const docId = playPurchaseDocId(token);
  const purchaseRef = db.collection("play_purchases").doc(docId);
  return db.runTransaction(async (tx) => {
    const purchaseSnap = await tx.get(purchaseRef);
    if (!purchaseSnap.exists) return "unknown_purchase";
    const purchase = purchaseSnap.data() || {};
    if (purchase.status === "reversed") return "already_reversed";
    const uid = strOr(purchase.userId).trim();
    const userRef = db.collection("users").doc(uid);
    const userSnap = uid ? await tx.get(userRef) : null;
    const voidedInfo = {
      voidedTimeMs: intOr(voided.voidedTimeMillis, 0),
      voidedSource: intOr(voided.voidedSource, -1),
      voidedReason: intOr(voided.voidedReason, -1),
    };
    if (!userSnap || !userSnap.exists) {
      tx.set(purchaseRef, {
        status: "reversed",
        reversedCredits: 0,
        refundDebtAdded: 0,
        reversedAt: admin.firestore.FieldValue.serverTimestamp(),
        reverseNote: "user_missing",
        ...voidedInfo,
      }, {merge: true});
      return "user_missing";
    }
    const user = userSnap.data() || {};
    const plan = planPlayRefundReversal({
      user,
      purchaseCredits: purchase.credits,
    });
    const spentOn = plan.debt > 0 ?
      await readCallsSpentSinceTx({
        tx, db, callerId: uid, since: purchase.createdAt,
      }) :
      {calls: [], listeners: new Map()};
    const earningsTakenBack = writeListenerReversals({
      tx,
      db,
      docId,
      plans: planListenerReversals({spent: plan.debt, calls: spentOn.calls}),
      listeners: spentOn.listeners,
    });
    tx.update(userRef, {
      credits: plan.newCredits,
      earningsCredits: plan.newEarningsCredits,
      refundDebtCredits: plan.newRefundDebtCredits,
      lastSeen: admin.firestore.FieldValue.serverTimestamp(),
    });
    tx.set(purchaseRef, {
      status: "reversed",
      reversedCredits: plan.deduct,
      refundDebtAdded: plan.debt,
      listenerEarningsTakenBack: earningsTakenBack,
      reversedAt: admin.firestore.FieldValue.serverTimestamp(),
      ...voidedInfo,
    }, {merge: true});
    tx.set(walletTxRef(db, `play_${docId}_refund`), createWalletTxDoc({
      userId: uid,
      type: "refund",
      amount: -plan.deduct,
      balanceAfter: plan.newCredits,
      status: "completed",
      method: "google_play",
      notes: plan.debt > 0 ?
        `Google Play refund: Rs ${plan.deduct} removed, ` +
          `Rs ${plan.debt} still owed` :
        "Google Play refund: top-up removed",
      source: "gateway",
      currency: "INR",
      direction: "debit",
      paymentId: strOr(purchase.orderId),
      gateway: "google_play",
      idempotencyKey: `play_${docId}_refund`,
      metadata: {
        productId: strOr(purchase.productId),
        refundDebtAdded: plan.debt,
      },
    }));
    return "reversed";
  });
}

const PLAY_ACK_WINDOW_MS = 3 * 24 * 60 * 60 * 1000;
// Google only keeps 30 days of voided purchases; stay just inside it.
const VOIDED_LOOKBACK_MS = 29 * 24 * 60 * 60 * 1000;

const reconcilePlayPurchases_v1 = functions
  .region(REGION)
  .pubsub.schedule("every 60 minutes")
  .onRun(async () => {
    const db = admin.firestore();
    const nowMs = Date.now();

    // 1. Retry acknowledgements that failed during the purchase.
    const pending = await db.collection("play_purchases")
      // "failed" is what older versions saved after a single failed try.
      .where("ackState", "in", ["pending", "failed"])
      .limit(100)
      .get();
    let acked = 0;
    for (const doc of pending.docs) {
      const p = doc.data() || {};
      const token = strOr(p.purchaseToken).trim();
      const createdAtMs = intOr(p.createdAtMs, 0);
      if (!token || (createdAtMs && nowMs - createdAtMs > PLAY_ACK_WINDOW_MS)) {
        await doc.ref.set({ackState: "expired"}, {merge: true});
        continue;
      }
      const ackState = await acknowledgePlayPurchase(p.productId, token);
      if (ackState === "done") acked += 1;
      await doc.ref.set({ackState}, {merge: true});
    }

    // 2. Take back credits for refunded or voided purchases.
    let voided = [];
    try {
      voided = await listVoidedPlayPurchases(nowMs - VOIDED_LOOKBACK_MS);
    } catch (e) {
      logError("payment.play.voided_list_failed", e, {});
      return null;
    }
    const counts = {};
    for (const v of voided) {
      try {
        const outcome = await reversePlayPurchase(db, v);
        counts[outcome] = (counts[outcome] || 0) + 1;
      } catch (e) {
        logError("payment.play.reverse_failed", e, {});
      }
    }
    logEvent("payment.play.reconcile", {
      ackRetried: pending.size,
      acked,
      voided: voided.length,
      ...counts,
    });
    return null;
  });

module.exports = {
  PLAY_CREDIT_PACKS,
  creditsForPlayProduct,
  playPurchaseDocId,
  validatePlayPurchaseRecord,
  applyRefundDebtToTopup,
  planListenerReversals,
  planPlayRefundReversal,
  playAckStateForError,
  reversePlayPurchase,
  unpaidEarningOfCall,
  verifyPlayPurchase_v1,
  reconcilePlayPurchases_v1,
};
