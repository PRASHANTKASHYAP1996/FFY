// Remembers which phones an account signs in on, so a listener can't earn
// from calls made by their own second account on the same phone.
const {
  admin,
  functions,
  REGION,
  MAX_INSTANCES,
  strOr,
  shortLogId,
  logEvent,
} = require("./shared");

const MAX_DEVICE_KEYS = 5;
const DEVICE_KEY_PATTERN = /^[a-f0-9]{64}$/;

function deviceKeysOf(doc) {
  const keys = doc && Array.isArray(doc.keys) ? doc.keys : [];
  return keys.filter((k) => typeof k === "string" && DEVICE_KEY_PATTERN.test(k));
}

/** True when two accounts were used on the same phone. */
function sharesDevice(callerDoc, listenerDoc) {
  const mine = new Set(deviceKeysOf(callerDoc));
  if (!mine.size) return false;
  return deviceKeysOf(listenerDoc).some((k) => mine.has(k));
}

/** Newest key first, no duplicates, at most MAX_DEVICE_KEYS. */
function nextDeviceKeys(existing, key) {
  const rest = deviceKeysOf({keys: existing}).filter((k) => k !== key);
  return [key, ...rest].slice(0, MAX_DEVICE_KEYS);
}

const registerDevice_v1 = functions
  .region(REGION)
  .runWith({maxInstances: MAX_INSTANCES})
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in first.");
    }
    const key = strOr(data && data.deviceKey).trim().toLowerCase();
    if (!DEVICE_KEY_PATTERN.test(key)) {
      throw new functions.https.HttpsError("invalid-argument", "Bad device.");
    }
    const uid = context.auth.uid;
    const ref = admin.firestore().collection("user_devices").doc(uid);
    await admin.firestore().runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const keys = nextDeviceKeys(snap.exists ? snap.data().keys : [], key);
      tx.set(ref, {
        keys,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    });
    logEvent("device.registered", {userId: shortLogId(uid)});
    return {ok: true};
  });

module.exports = {
  sharesDevice,
  nextDeviceKeys,
  registerDevice_v1,
};
