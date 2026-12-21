const {initializeApp} = require("firebase-admin/app");
const {FieldPath, getFirestore} = require("firebase-admin/firestore");
const {parseArgs} = require("node:util");
const {normalizeBusinessCategory} = require("../business_categories");
const {collections} = require("../firestore_paths");

const categoryFields = [
  [collections.businesses, ["category"]],
  [collections.businessDetails, ["category"]],
  [collections.businessRegistrations, ["category"]],
  [collections.businessApplicationDrafts, ["registration.category"]],
  [collections.businessProfileEditRequests, ["publicFields.category", "details.category"]],
  [collections.customerCatalog, ["category"]],
];

async function backfillBusinessCategories(db, apply) {
  const totals = {};
  for (const [collection, fields] of categoryFields) {
    const counts = {scanned: 0, changed: 0, movedToMore: 0};
    const query = db.collection(collection).select(...fields).orderBy(FieldPath.documentId()).limit(100);
    let cursor;
    do {
      const page = await (cursor ? query.startAfter(cursor) : query).get();
      for (const doc of page.docs) {
        counts.scanned++;
        const changes = {};
        for (const field of fields) {
          const value = doc.get(field);
          if (value == null) continue;
          const category = normalizeBusinessCategory(value);
          if (category === value) continue;
          changes[field] = category ?? "More";
        }
        if (Object.keys(changes).length === 0) continue;
        if (apply) await doc.ref.update(changes, {lastUpdateTime: doc.updateTime});
        counts.changed++;
        if (Object.values(changes).includes("More")) counts.movedToMore++;
      }
      cursor = page.size === 100 ? page.docs.at(-1) : null;
    } while (cursor);
    totals[collection] = counts;
  }
  return totals;
}

async function main() {
  const {values: {project, database, apply = false}} = parseArgs({
    options: {project: {type: "string"}, database: {type: "string"}, apply: {type: "boolean"}},
  });
  if (!project || !/^[a-z][a-z0-9-]+$/.test(project) || !database) {
    throw new Error("Pass --project and --database for the Firestore database to update.");
  }
  if (Boolean(process.env.FIRESTORE_EMULATOR_HOST) !== project.startsWith("demo-")) {
    throw new Error("Use a demo project with the emulator and an explicit live project outside the emulator.");
  }
  const app = initializeApp({projectId: project});
  const db = database === "(default)" ? getFirestore(app) : getFirestore(app, database);
  try {
    const collections = await backfillBusinessCategories(db, apply);
    console.log(JSON.stringify({project, database, applied: apply, collections}, null, 2));
  } finally {
    await db.terminate();
  }
}

if (require.main === module) {
  main().catch((error) => {
    console.error(error.message);
    process.exitCode = 1;
  });
}

module.exports = {backfillBusinessCategories};
