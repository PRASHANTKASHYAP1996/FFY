"use strict";

// One-time clean-up of the public profiles, after the server stopped writing
// these: the gender field, and reviews whose id holds the reviewer's user id.
// Shows only counts. Changes nothing without --apply. Safe to run again.
//
//   node scripts/clean_public_profiles.js --project <id> [--apply]

const admin = require("firebase-admin");
const {publicReviewId} = require("../src/shared");

const APPLY = process.argv.includes("--apply");
const projectId = process.argv[process.argv.indexOf("--project") + 1];
if (!process.argv.includes("--project") || !projectId) {
  console.error("--project <id> is required");
  process.exit(1);
}
if (!admin.apps.length) admin.initializeApp({projectId});

async function main() {
  const db = admin.firestore();
  const counts = {profiles: 0, genderRemoved: 0, reviews: 0, reviewsMoved: 0};

  // listDocuments also finds hidden profiles that only have reviews left.
  for (const ref of await db.collection("public_users").listDocuments()) {
    counts.profiles += 1;
    const snap = await ref.get();
    if (snap.exists && snap.get("gender") !== undefined) {
      counts.genderRemoved += 1;
      if (APPLY) {
        await ref.update({gender: admin.firestore.FieldValue.delete()});
      }
    }

    const reviews = await ref.collection("reviews").get();
    for (const doc of reviews.docs) {
      counts.reviews += 1;
      if (/^[0-9a-f]{40}$/.test(doc.id)) continue;
      counts.reviewsMoved += 1;
      if (!APPLY) continue;
      const batch = db.batch();
      batch.set(ref.collection("reviews").doc(publicReviewId(doc.id)), doc.data());
      batch.delete(doc.ref);
      await batch.commit();
    }
  }
  console.log(APPLY ? "Done:" : "Would change (nothing changed yet):", counts);
}

main().catch((e) => {
  console.error("Failed:", e && e.code, e && e.message);
  process.exit(1);
});
