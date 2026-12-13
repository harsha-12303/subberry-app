const {initializeApp} = require("firebase-admin/app");
const {FieldPath, getFirestore} = require("firebase-admin/firestore");
const {parseArgs} = require("node:util");

async function eachPage(query, visit) {
  let cursor;
  do {
    const ordered = query.orderBy(FieldPath.documentId()).limit(40);
    const page = await (cursor ? ordered.startAfter(cursor) : ordered).get();
    for (let start = 0; start < page.size; start += 8) {
      await Promise.all(page.docs.slice(start, start + 8).map(visit));
    }
    cursor = page.size === 40 ? page.docs.at(-1) : null;
  } while (cursor);
}

async function main() {
  const {values: {project, apply, "membership-purchases": membershipPurchases}} = parseArgs({
    options: {project: {type: "string"}, apply: {type: "boolean"}, "membership-purchases": {type: "boolean"}},
  });
  if (!project || !/^[a-z][a-z0-9-]+$/.test(project)) throw new Error("Pass --project with the Firebase project ID.");
  if (Boolean(process.env.FIRESTORE_EMULATOR_HOST) !== project.startsWith("demo-")) {
    throw new Error("Use a demo project with the emulator and an explicit live project outside the emulator.");
  }
  initializeApp({projectId: project});
  const db = getFirestore();
  try {
    const backfill = membershipPurchases ? backfillMembershipPurchases : backfillCustomerData;
    console.log(JSON.stringify(await backfill(db, apply)));
  } finally {
    await db.terminate();
  }
}

async function backfillMembershipPurchases(db, apply) {
  const {collections} = require("../firestore_paths");
  const {checkoutReceiptRef, transactionRecord} = require("../customer_billing");
  const payments = db.collection(collections.customerMembershipPayments)
    .where("status", "==", "succeeded").where("testMode", "==", false);
  const eligible = (record) => record?.status === "succeeded" && record.testMode === false &&
    !record.bill && record.businessId && record.customerId && record.planId &&
    /^pay_[a-zA-Z0-9]+$/.test(record.paymentId ?? "") &&
    Number.isSafeInteger(record.amountPaise) && record.amountPaise > 0;
  let purchases = 0;
  let created = 0;
  await eachPage(payments, async (doc) => {
    if (!eligible(doc.data())) return;
    purchases++;
    if (!apply) return;
    const receipt = checkoutReceiptRef(db, doc.id);
    const repaired = await db.runTransaction(async (transaction) => {
      const [current, ledger] = await transaction.getAll(doc.ref, receipt);
      if (ledger.exists || !eligible(current.data())) return false;
      transaction.create(receipt, transactionRecord(current.data()));
      return true;
    });
    if (repaired) created++;
  });
  return {project: db.projectId, liveMembershipPurchases: purchases, receiptsCreated: created};
}

async function backfillCustomerData(db, apply) {
  const project = db.projectId;
  const {collections} = require("../firestore_paths");
  const {catalogMetadata, syncCatalogBusiness} = require("../customer_catalog");
  const {readBillSummary, transactionRecord} = require("../customer_billing");
  const businesses = db.collection(collections.businesses).where("published", "==", true);
  const payments = db.collection(collections.customerMembershipPayments)
    .where("status", "==", "succeeded").where("testMode", "==", false);

  if (!apply) {
    const [businessCount, paymentCount] = await Promise.all([businesses.count().get(), payments.count().get()]);
    return {project, publishedBusinesses: businessCount.data().count,
      successfulLiveCheckouts: paymentCount.data().count};
  }

  await eachPage(businesses, (doc) => syncCatalogBusiness(db, doc.id));
  await catalogMetadata(db).set({ready: true}, {merge: true});
  const membershipBills = new Map();
  await eachPage(payments, async (doc) => {
    if (!doc.get("bill") || !doc.get("membershipId") || !doc.get("paymentId")) return;
    const checkout = await db.runTransaction(async (transaction) => {
      const [current, ledger] = await transaction.getAll(doc.ref,
        db.collection(collections.transactions).doc(`subberry_${doc.id}`));
      const record = current.data();
      if (record?.status !== "succeeded" || record.testMode !== false || !record.bill) return null;
      if (!ledger.exists) transaction.create(ledger.ref, transactionRecord(record));
      return {...record, id: doc.id};
    });
    if (checkout) membershipBills.set(checkout.membershipId, doc.ref);
  });

  const references = [...membershipBills.values()];
  for (let start = 0; start < references.length; start += 8) {
    await Promise.all(references.slice(start, start + 8).map((ref) => db.runTransaction(async (transaction) => {
      const current = (await transaction.get(ref)).data();
      if (!current?.bill || current.status !== "succeeded") return;
      const summary = await readBillSummary(transaction, db, {...current, id: ref.id});
      if (summary) transaction.update(summary.member, summary.totals);
    })));
  }
  return {project, catalogReady: true, membershipsRefreshed: references.length};
}

if (require.main === module) {
  main().catch((error) => {
    console.error(error.message);
    process.exitCode = 1;
  });
}

module.exports = {backfillCustomerData, backfillMembershipPurchases};
