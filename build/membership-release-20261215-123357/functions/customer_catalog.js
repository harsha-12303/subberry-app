const {isDeepStrictEqual} = require("node:util");
const {FieldPath} = require("firebase-admin/firestore");
const {database, getFirestore} = require("./firestore_database");

const {onDocumentWritten} = require("firebase-functions/v2/firestore");
const {onCall} = require("firebase-functions/v2/https");
const {
  availablePlan, checkoutIsTest, customerUid, enabledPlans, hasVerifiedBankAccount,
  identifier, isCustomerBusiness, membershipFeePaise, paymentVerificationRef, publicBusiness,
} = require("./customer_memberships");
const {collections} = require("./firestore_paths");
const {traceWorkflow} = require("./workflow_diagnostics");

const region = "asia-south1";

function catalogMetadata(db) {
  return db.collection(collections.customerCatalogMetadata).doc("current");
}

async function catalogEntry(doc, bank, readPlans) {
  const data = doc.data();
  if (!isCustomerBusiness(data) || !hasVerifiedBankAccount(data, bank.data())) return null;
  const business = publicBusiness(doc.id, data);
  if (!business.name) return null;
  const plan = availablePlan(await readPlans(enabledPlans(doc.ref)));
  return plan ? {...business, plans: [plan]} : null;
}

async function syncCatalogBusiness(db, businessId) {
  const business = db.collection(collections.businesses).doc(businessId);
  const listing = db.collection(collections.customerCatalog).doc(businessId);
  await db.runTransaction(async (transaction) => {
    const [profile, bank, existing] = await transaction.getAll(business, paymentVerificationRef(business), listing);
    const entry = await catalogEntry(profile, bank, (query) => transaction.get(query));
    if (entry && !isDeepStrictEqual(entry, existing.data())) transaction.set(listing, entry);
    if (!entry && existing.exists) transaction.delete(listing);
  });
}

async function listCatalog(request) {
  const db = getFirestore();
  const cursor = request.data?.cursor == null ? null : identifier(request.data.cursor);
  const pageSize = cursor ? 36 : 12;
  const [, metadata] = await Promise.all([customerUid(db, request), catalogMetadata(db).get()]);
  const ready = metadata.get("ready") === true;
  let query = db.collection(ready ? collections.customerCatalog : collections.businesses);
  if (!ready) query = query.where("published", "==", true);
  query = query.orderBy(FieldPath.documentId()).limit(pageSize + 1);
  if (cursor) query = query.startAfter(cursor);
  const result = await query.get();
  const docs = result.docs.slice(0, pageSize);
  let entries;
  if (ready) {
    entries = docs.map((doc) => doc.data());
  } else {
    const eligible = docs.filter((doc) => isCustomerBusiness(doc.data()));
    const banks = eligible.length > 0 ? await db.getAll(...eligible.map((doc) => paymentVerificationRef(doc.ref))) : [];
    entries = (await Promise.all(eligible.map((doc, index) =>
      catalogEntry(doc, banks[index], (plans) => plans.get())))).filter(Boolean);
  }
  return {
    businesses: entries.map((entry) => ({
      ...entry, checkoutTestMode: checkoutIsTest(),
      plans: entry.plans.map((plan) => ({...plan, pricePaise: membershipFeePaise})),
    })),
    cursor: result.size > pageSize ? docs.at(-1).id : null,
  };
}

const syncOnWrite = (document) => onDocumentWritten({database, document, region},
  (event) => syncCatalogBusiness(getFirestore(), event.params.businessId));

module.exports = {
  listCustomerCatalog: onCall({region, minInstances: 1}, traceWorkflow("customer_memberships", "listCatalog", listCatalog)),
  syncCustomerCatalogBusiness: syncOnWrite(`${collections.businesses}/{businessId}`),
  syncCustomerCatalogPlan: syncOnWrite(`${collections.businesses}/{businessId}/${collections.plans}/{planId}`),
  syncCustomerCatalogBank: syncOnWrite(`${collections.businesses}/{businessId}/${collections.businessVerification}/payment`),
  catalogMetadata, syncCatalogBusiness,
};
