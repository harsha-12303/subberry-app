const {createHash} = require("node:crypto");
const {FieldPath, FieldValue, Timestamp} = require("firebase-admin/firestore");
const {database, getFirestore} = require("./firestore_database");

const {getApps, initializeApp} = require("firebase-admin/app");
const {HttpsError, onCall} = require("firebase-functions/v2/https");
const {onDocumentUpdated, onDocumentWritten} = require("firebase-functions/v2/firestore");
const {businessReviewStatus} = require("./business_onboarding");
const {collections, documents} = require("./firestore_paths");
const {traceWorkflow} = require("./workflow_diagnostics");
const {decayProgress, discountForProgress, tierAt, tierNames} = require("./loyalty_tiers");
const {validRewardTerms, rewardDiscountAt} = require("./membership_rewards");

if (!getApps().length) initializeApp();
const options = {region: "asia-south1"};
const text = (value) => typeof value === "string" ? value.trim() : "";
const strings = (value) => (Array.isArray(value) ? value : [value]).map(text).filter(Boolean);
const positiveInt = (value) => Number.isSafeInteger(value) && value > 0;
const percent = (value) => Number.isFinite(value) && value >= 0 && value <= 100;
const image = (value) => /^https:\/\//i.test(text(value)) ? text(value) : "";
const checkoutIsTest = () => process.env.RAZORPAY_CHECKOUT_MODE !== "live";
const membershipFeePaise = 100;

function isCustomerBusiness(data) {
  return data != null && data.active !== false && data.enabled !== false && businessReviewStatus(data) === "approved";
}

function paymentVerificationRef(businessRef) {
  return businessRef.collection(collections.businessVerification).doc(documents.paymentVerification);
}

function hasVerifiedBankAccount(business, payment) {
  return business != null &&
    payment?.provider === "manual" && payment.status === "verified" &&
    (payment.registrationRevision ?? null) === (business.registrationRevision ?? null);
}

function publicPlan(id, data) {
  const validity = data?.validity ?? {value: data?.validityYears, unit: "years"};
  if (data?.enabled !== true || data.published === false || data.active === false ||
      (data.status != null && !["active", "published", "approved"].includes(data.status)) ||
      !text(data.name) || !Number.isSafeInteger(data.basePricePaise) || data.basePricePaise < 0 || !positiveInt(validity?.value) ||
      !["days", "months", "years"].includes(validity.unit) ||
      !percent(data.startingDiscountPercent) || !percent(data.maximumDiscountPercent) ||
      data.startingDiscountPercent > data.maximumDiscountPercent) return null;

  const rewardTerms = data.rewardTerms;
  if (rewardTerms !== undefined && (!validRewardTerms(rewardTerms) ||
      data.basePricePaise !== 0 || validity.value !== 1 || validity.unit !== "years" ||
      data.startingDiscountPercent !== 0 || data.maximumDiscountPercent !== 20 ||
      !Number.isSafeInteger(data.minimumBillPaise) || data.minimumBillPaise < 0)) return null;

  return {
    id, name: text(data.name), pricePaise: membershipFeePaise,
    validity: {value: validity.value, unit: validity.unit},
    description: text(data.description), benefits: strings(data.benefits),
    usageRules: strings(data.usageRules), terms: strings(data.termsAndConditions ?? data.terms),
    startingDiscount: data.startingDiscountPercent, maximumDiscount: data.maximumDiscountPercent,
    minimumBillPaise: positiveInt(data.minimumBillPaise) ? data.minimumBillPaise : 0,
    ...(rewardTerms ? {rewardTerms} : {
      maximumDiscountPaise: positiveInt(data.maximumDiscountPaise) ? data.maximumDiscountPaise : null,
      discountIncrease: percent(data.discountIncreasePercent) ? data.discountIncreasePercent : null,
      qualifyingPurchases: positiveInt(data.qualifyingPurchasesPerIncrease) ? data.qualifyingPurchasesPerIncrease : null,
      inactivityDays: positiveInt(data.inactivityPeriodDays) ? data.inactivityPeriodDays : null,
      discountDecrease: percent(data.discountDecreasePercent) ? data.discountDecreasePercent : null,
      ...([data.tierVisits?.silver, data.tierVisits?.gold, data.tierVisits?.platinum].every(positiveInt) ?
        {tierVisits: {silver: data.tierVisits.silver, gold: data.tierVisits.gold, platinum: data.tierVisits.platinum}} : {}),
    }),
  };
}

function enabledPlans(businessRef) {
  return businessRef.collection(collections.plans).where("enabled", "==", true).orderBy(FieldPath.documentId());
}

function availablePlan(snapshot) {
  for (const record of snapshot.docs) {
    const plan = publicPlan(record.id, record.data());
    if (plan) return plan;
  }
  return null;
}

function publicBusiness(id, data) {
  const location = data.location;
  const hours = data.openingHours;
  return {
    id, name: text(data.name), category: text(data.category),
    logo: image(data.imageUrl ?? data.logoUrl), cover: image(data.coverImageUrl),
    about: text(data.about ?? data.description), address: text(data.address),
    city: text(data.city ?? location?.city), phone: text(data.phone), email: text(data.contactEmail),
    latitude: Number.isFinite(location?.latitude ?? data.latitude) ? (location?.latitude ?? data.latitude) : null,
    longitude: Number.isFinite(location?.longitude ?? data.longitude) ? (location?.longitude ?? data.longitude) : null,
    openingHours: typeof hours === "string" ? [hours] : hours && !Array.isArray(hours) ?
      Object.entries(hours).filter(([, value]) => typeof value === "string" && value.trim()).map(([day, value]) => `${day}: ${value.trim()}`) : strings(hours),
    branches: Array.isArray(data.branches) ? data.branches.filter((branch) => typeof branch === "string").map(text).filter(Boolean) : [],
    createdAt: data.createdAt?.toMillis?.() ?? null,
    featured: data.featured === true || data.topPick === true,
    trending: data.trending === true,
    popularity: [data.popularity, data.membershipCount, data.reviewCount].find(positiveInt) ?? null,
  };
}

function identifier(value) {
  if (typeof value !== "string" || !value.trim() || value.length > 200 || value.includes("/") || value === "." || value === "..") {
    throw new HttpsError("invalid-argument", "Choose a valid business or membership.");
  }
  return value;
}

async function customerUid(db, request) {
  const uid = request.auth?.uid;
  if (!uid || request.auth.token?.firebase?.sign_in_provider === "anonymous") {
    throw new HttpsError("unauthenticated", "Sign in with your customer account.");
  }
  const profile = await db.collection(collections.portalProfiles).doc(uid).get();
  if (profile.get("role") !== "customer") {
    throw new HttpsError("permission-denied", "Complete your customer profile first.");
  }
  return uid;
}

function isTestEnvironment() {
  const project = getApps()[0]?.options.projectId ?? process.env.GCLOUD_PROJECT ?? "";
  return process.env.FUNCTIONS_EMULATOR === "true" && Boolean(process.env.FIRESTORE_EMULATOR_HOST) && project.startsWith("demo-");
}

function requireTestEnvironment() {
  if (!isTestEnvironment()) {
    throw new HttpsError("failed-precondition", "Test activation is available only in the development emulator.");
  }
}

function membershipExpiry(start, validity) {
  const date = new Date(start.getTime());
  if (validity.unit === "days") {
    date.setUTCDate(date.getUTCDate() + validity.value);
  } else {
    const day = date.getUTCDate();
    date.setUTCDate(1);
    date.setUTCMonth(date.getUTCMonth() + validity.value * (validity.unit === "years" ? 12 : 1));
    const lastDay = new Date(Date.UTC(date.getUTCFullYear(), date.getUTCMonth() + 1, 0)).getUTCDate();
    date.setUTCDate(Math.min(day, lastDay));
  }
  return date;
}

function membershipKeyRef(db, uid, businessId, planId, testMode = true) {
  const identity = testMode ? [uid, businessId, planId] : [uid, businessId, planId, "live"];
  const key = createHash("sha256").update(JSON.stringify(identity)).digest("hex");
  return db.collection(collections.customerMembershipKeys).doc(key);
}

function createMembership(transaction, db, {membershipRef, keyRef, uid, businessId, businessName, businessLogo, plan, now, testMode, payment, isRenewal = false}) {
  const expiry = membershipExpiry(now.toDate(), plan.validity);
  if (!Number.isFinite(expiry.getTime()) || expiry.getUTCFullYear() > 9999) {
    throw new HttpsError("failed-precondition", "This membership has an invalid validity period.");
  }
  const expiryDate = Timestamp.fromDate(expiry);
  const expiryReminder = Timestamp.fromMillis(Math.max(now.toMillis(), expiryDate.toMillis() - 7 * 86400000));
  const notifications = db.collection(collections.portalProfiles).doc(uid).collection(collections.notifications);
  transaction.create(membershipRef, {
    customerId: uid, businessId, planId: plan.id, businessName, businessLogo, plan,
    subscriptionDate: plan.rewardTerms ? now : FieldValue.serverTimestamp(), expiryDate,
    status: "active", testMode, isRenewal, currentDiscount: plan.startingDiscount,
    totalSavingsPaise: 0, completedVisits: 0,
    ...(plan.rewardTerms ? {loyaltyLevel: 0, lastLoyaltyVisitMonth: -1, loyaltyCalendarMonths: true,
      loyaltyCountsAllPaidBills: true, totalSpendingPaise: 0} :
      plan.tierVisits ? {currentTier: "bronze", loyaltyProgress: 0, totalSpendingPaise: 0} : {}),
    ...(payment ? {paidAmountPaise: payment.amount, razorpayPaymentId: payment.id,
      refundedAmountPaise: payment.amount_refunded ?? 0} : {}),
  });
  transaction.set(keyRef, {membershipId: membershipRef.id, expiryDate}, {merge: true});
  transaction.create(notifications.doc(`${membershipRef.id}-activated`), {
    type: "membership_activation", title: testMode ? "Test membership activated" : "Membership activated",
    body: `${plan.name} at ${businessName} is ready to explore.`,
    membershipId: membershipRef.id, visibleAt: FieldValue.serverTimestamp(), read: false,
  });
  transaction.create(notifications.doc(`${membershipRef.id}-expiry`), {
    type: "membership_expiry", title: "Membership expiry reminder",
    body: `Check the expiry date for ${plan.name} at ${businessName}.`,
    membershipId: membershipRef.id, visibleAt: expiryReminder, read: false,
  });
  return expiryDate;
}

async function activateTestMembership(request) {
  requireTestEnvironment();
  const db = getFirestore();
  const uid = await customerUid(db, request);
  const businessId = identifier(request.data?.businessId);
  const planId = identifier(request.data?.planId);
  const businessRef = db.collection(collections.businesses).doc(businessId);
  const membershipRef = db.collection(collections.customerMemberships).doc();
  const keyRef = membershipKeyRef(db, uid, businessId, planId);

  return db.runTransaction(async (transaction) => {
    const [business, membershipKey, payment] = await transaction.getAll(
      businessRef, keyRef, paymentVerificationRef(businessRef),
    );
    const businessData = business.data();
    if (!isCustomerBusiness(businessData) || !hasVerifiedBankAccount(businessData, payment.data())) {
      throw new HttpsError("failed-precondition", "This membership is no longer available.");
    }
    const plan = availablePlan(await transaction.get(enabledPlans(businessRef)));
    if (plan?.id !== planId) {
      throw new HttpsError("failed-precondition", "This membership is no longer available.");
    }
    const now = Timestamp.now();
    const existingId = membershipKey.get("membershipId");
    if (existingId && membershipKey.get("expiryDate")?.toMillis() > now.toMillis()) {
      return {membershipId: existingId, alreadyActive: true};
    }
    createMembership(transaction, db, {
      membershipRef, keyRef, uid, businessId, plan, now,
      testMode: true,
      businessName: text(businessData.name),
      businessLogo: image(businessData.imageUrl ?? businessData.logoUrl),
    });
    return {membershipId: membershipRef.id, alreadyActive: false};
  });
}

async function activateFreeMembership(request) {
  await customerUid(getFirestore(), request);
  throw new HttpsError("failed-precondition", "Update Subberry to pay the membership fee.");
}

function calculateBill(amountPaise, discount, plan) {
  if (!positiveInt(amountPaise) || amountPaise > 100000000) {
    throw new HttpsError("invalid-argument", "Enter a bill amount between ₹0.01 and ₹10,00,000.");
  }
  const eligible = amountPaise >= plan.minimumBillPaise;
  const savings = eligible ? Math.round(amountPaise * discount / 100) : 0;
  const discountPaise = Math.min(savings, plan.maximumDiscountPaise ?? savings);
  return {amountPaise, discountPaise, payablePaise: amountPaise - discountPaise, eligible};
}

async function quoteTestBill(request) {
  requireTestEnvironment();
  const db = getFirestore();
  const uid = await customerUid(db, request);
  const id = identifier(request.data?.membershipId);
  const membership = (await db.collection(collections.customerMemberships).doc(id).get()).data();
  if (!membership || membership.customerId !== uid) {
    throw new HttpsError("not-found", "Membership not found.");
  }
  if (membership.testMode !== true || membership.status !== "active" || membership.expiryDate.toMillis() <= Date.now()) {
    throw new HttpsError("failed-precondition", "An active test membership is required.");
  }
  const discount = membership.plan.rewardTerms ?
    rewardDiscountAt(membership, Date.now()) : membership.currentDiscount;
  return calculateBill(request.data?.amountPaise, discount, membership.plan);
}

// A visit is simulated explicitly; opening an unverified UPI intent never
// records one. This callable is unavailable outside the demo emulators.
async function simulateQualifyingVisit(request) {
  requireTestEnvironment();
  const db = getFirestore();
  const uid = await customerUid(db, request);
  const id = identifier(request.data?.membershipId);
  const ref = db.collection(collections.customerMemberships).doc(id);
  return db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(ref);
    const member = snapshot.data();
    if (!member || member.customerId !== uid) {
      throw new HttpsError("not-found", "Membership not found.");
    }
    const plan = member.plan;
    const visits = plan?.tierVisits;
    if (member.status !== "active" || !(member.expiryDate?.toMillis() > Date.now()) ||
        !visits || ![visits.silver, visits.gold, visits.platinum].every(positiveInt) ||
        !positiveInt(plan.inactivityDays) || !percent(plan.startingDiscount) || !percent(plan.maximumDiscount)) {
      throw new HttpsError("failed-precondition", "An active tier membership is required.");
    }
    const now = Timestamp.now();
    const activity = member.discountLastActivityAt ?? member.subscriptionDate;
    const progress = decayProgress(member.loyaltyProgress ?? 0, plan, activity?.toMillis(), now.toMillis()) + 1;
    const currentTier = tierNames[tierAt(progress, visits)];
    const currentDiscount = discountForProgress(progress, plan);
    transaction.update(ref, {loyaltyProgress: progress, currentTier, currentDiscount,
      completedVisits: (member.completedVisits ?? 0) + 1, discountLastActivityAt: now});
    return {loyaltyProgress: progress, currentTier, currentDiscount};
  });
}

async function createNotice(db, uid, id, data) {
  const notice = db.collection(collections.portalProfiles).doc(uid)
    .collection(collections.notifications).doc(id);
  try {
    await notice.create({...data, visibleAt: FieldValue.serverTimestamp(), read: false});
  } catch (error) {
    if (error.code !== 6) throw error;
  }
}

async function notifyPlanUpdate(event) {
  if (!isTestEnvironment()) return;
  const {businessId, planId} = event.params;
  const before = publicPlan(planId, event.data?.before.data());
  const after = publicPlan(planId, event.data?.after.data());
  if (!before || JSON.stringify(before) === JSON.stringify(after)) return;

  const db = getFirestore();
  const now = Timestamp.now();
  const query = db.collection(collections.customerMemberships)
    .where("businessId", "==", businessId).where("planId", "==", planId)
    .orderBy(FieldPath.documentId()).limit(50);
  const eventKey = createHash("sha256").update(event.id).digest("hex");
  let cursor;
  let page;
  do {
    page = await (cursor ? query.startAfter(cursor) : query).get();
    await Promise.all(page.docs.map(async (doc) => {
      const membership = doc.data();
      if (membership.testMode !== true || membership.status !== "active" ||
          membership.expiryDate.toMillis() <= now.toMillis()) return;
      const body = after ?
        `${membership.businessName} updated the plan offered to new subscribers. Your saved membership terms are still available in My Subscriptions.` :
        `${membership.businessName} removed this plan from the catalog. Your saved membership terms are still available in My Subscriptions.`;
      await createNotice(db, membership.customerId, `${doc.id}-${eventKey}`, {
        type: "business_update", title: `${membership.plan.name} update`, body,
        membershipId: doc.id,
      });
    }));
    cursor = page.docs.at(-1);
  } while (page.size === 50);
}

async function notifyCustomerProfileUpdate(event) {
  const before = event.data?.before.data();
  const after = event.data?.after.data();
  if (after?.role !== "customer" || before?.name === after.name) return;
  const eventKey = createHash("sha256").update(event.id).digest("hex");
  await createNotice(getFirestore(), event.params.uid, `account-${eventKey}`, {
    type: "account_update", title: "Profile name updated",
    body: "The name on your Subberry customer profile was changed.",
  });
}

const customerCallable = (operation, handler) =>
  onCall(options, traceWorkflow("customer_memberships", operation, handler));

module.exports = {
  activateCustomerTestMembership: customerCallable("activateTestMembership", activateTestMembership),
  activateFreeCustomerMembership: customerCallable("activateFreeMembership", activateFreeMembership),
  quoteCustomerTestBill: customerCallable("quoteTestBill", quoteTestBill),
  simulateCustomerQualifyingVisit: customerCallable("simulateQualifyingVisit", simulateQualifyingVisit),
  notifyCustomerPlanUpdate: onDocumentWritten({
    ...options, database, document: `${collections.businesses}/{businessId}/${collections.plans}/{planId}`, retry: true,
  }, notifyPlanUpdate),
  notifyCustomerProfileUpdate: onDocumentUpdated({
    ...options, database, document: `${collections.portalProfiles}/{uid}`, retry: true,
  }, notifyCustomerProfileUpdate),
  isCustomerBusiness, publicPlan, publicBusiness, enabledPlans, availablePlan, membershipExpiry, calculateBill,
  identifier, paymentVerificationRef, hasVerifiedBankAccount,
  customerUid, membershipKeyRef, createMembership, checkoutIsTest, membershipFeePaise,
};
