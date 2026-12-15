const {isDeepStrictEqual} = require("node:util");
const {Timestamp} = require("firebase-admin/firestore");
const {onDocumentWritten} = require("firebase-functions/v2/firestore");
const {database, getFirestore} = require("./firestore_database");
const {collections} = require("./firestore_paths");
const sourceName = "subberry_customer_membership";

function validId(value) {
  return typeof value === "string" && value.length > 0 && !value.includes("/");
}

function businessSubscription(membership) {
  if (!membership || membership.testMode !== false ||
      ![membership.businessId, membership.customerId, membership.planId].every(validId) ||
      !(membership.subscriptionDate instanceof Timestamp) || !(membership.expiryDate instanceof Timestamp)) {
    return null;
  }

  const {businessId, customerId, planId, paidAmountPaise, subscriptionDate, expiryDate} = membership;
  const paid = Number.isSafeInteger(paidAmountPaise) && paidAmountPaise > 0;
  const refunded = membership.status === "refunded" || (paid && membership.refundedAmountPaise >= paidAmountPaise);
  const cancelledAt = membership.cancelledAt ?? (refunded ? membership.refundedAt : null);
  const progressFields = ["totalSpendingPaise", "loyaltyLevel", "lastLoyaltyVisitMonth", "loyaltyCalendarMonths", "currentTier"];
  return {
    businessId, customerId, planId,
    source: sourceName,
    businessName: membership.businessName || "Business",
    planName: membership.plan?.name || "Membership",
    billingPeriod: "One-time",
    startedAt: subscriptionDate,
    expiresAt: expiryDate,
    status: refunded ? "cancelled" : membership.status || "unknown",
    ...(paid ? {amountPaise: paidAmountPaise} : {}),
    ...(refunded ? {paymentStatus: "refunded"} : paid ? {paymentStatus: "paid"} : {}),
    ...(typeof membership.isRenewal === "boolean" ? {isRenewal: membership.isRenewal} : {}),
    ...(cancelledAt instanceof Timestamp ? {cancelledAt} : {}),
    ...Object.fromEntries(progressFields.filter((field) => membership[field] != null)
      .map((field) => [field, membership[field]])),
  };
}

async function syncBusinessMembershipRecord(db, membershipRef) {
  const subscriptionRef = db.collection(collections.subscriptions).doc(`subberry_${membershipRef.id}`);
  return db.runTransaction(async (transaction) => {
    const [source, subscription] = await transaction.getAll(membershipRef, subscriptionRef);
    const membership = source.data();
    const record = businessSubscription(membership);
    if (!record) {
      if (subscription.get("source") === sourceName) transaction.delete(subscriptionRef);
      return false;
    }

    const {businessId, customerId} = membership;
    const customerRef = db.collection(collections.businesses).doc(businessId)
      .collection(collections.customers).doc(customerId);
    const profileRef = db.collection(collections.portalProfiles).doc(customerId);
    const legacyReceipt = record.paymentStatus === "refunded" && !record.cancelledAt
      ? db.collection(collections.transactions).doc(`subberry_${membershipRef.id}`) : null;
    const [customer, profile, receipt] = await transaction.getAll(customerRef, profileRef,
      ...(legacyReceipt ? [legacyReceipt] : []));
    if (receipt?.get("source") === "subberry_membership_checkout" && receipt.get("status") === "refunded") {
      const dates = (receipt.get("refunds") ?? []).map((refund) => refund.createdAt)
        .filter((date) => date instanceof Timestamp).sort((a, b) => b.toMillis() - a.toMillis());
      if (dates.length) record.cancelledAt = dates[0];
    }
    record.membershipId = membershipRef.id;
    const name = customer.get("displayName") || customer.get("name") || profile.get("name");
    const displayName = typeof name === "string" ? name.trim() : "";
    record.customerName = displayName || "Customer";
    if (!customer.exists) {
      transaction.create(customerRef, {
        businessId, customerId,
        ...(displayName ? {displayName} : {}),
      });
    }
    if (!isDeepStrictEqual(subscription.data(), record)) {
      transaction.set(subscriptionRef, record);
    }
    return true;
  });
}

const syncBusinessMembership = onDocumentWritten({
  database, document: `${collections.customerMemberships}/{membershipId}`, region: "asia-south1", retry: true,
}, (event) => {
  const db = getFirestore();
  return syncBusinessMembershipRecord(db, db.collection(collections.customerMemberships).doc(event.params.membershipId));
});

module.exports = {businessSubscription, syncBusinessMembership, syncBusinessMembershipRecord};
