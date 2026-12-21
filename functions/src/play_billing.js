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

let playAuth = null;
async function fetchPlayPurchase(productId, purchaseToken) {
  if (!playAuth) {
    playAuth = new GoogleAuth({
      scopes: ["https://www.googleapis.com/auth/androidpublisher"],
    });
  }
  const client = await playAuth.getClient();
  const url = "https://androidpublisher.googleapis.com/androidpublisher/v3/" +
    `applications/${PLAY_PACKAGE_NAME}/purchases/products/` +
    `${encodeURIComponent(productId)}/tokens/` +
    `${encodeURIComponent(purchaseToken)}`;
  const res = await client.request({url, method: "GET"});
  return res.data || {};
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
      const newCredits = intOr(user.credits, 0) + credits;
      tx.update(userRef, {
        credits: newCredits,
        lastSeen: admin.firestore.FieldValue.serverTimestamp(),
      });
      tx.set(purchaseRef, {
        userId: uid,
        productId,
        orderId,
        credits,
        testPurchase: check.test,
        status: "credited",
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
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

    logEvent("payment.play.credited", {
      userId: shortLogId(uid),
      productId,
      already: result.alreadyCredited,
      test: check.test,
    });
    return {ok: true, alreadyCredited: result.alreadyCredited, credits};
  });

module.exports = {
  PLAY_CREDIT_PACKS,
  creditsForPlayProduct,
  playPurchaseDocId,
  validatePlayPurchaseRecord,
  verifyPlayPurchase_v1,
};
