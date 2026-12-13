const {Timestamp} = require("firebase-admin/firestore");
const {collections} = require("./firestore_paths");

const checkoutSource = "subberry_bill_checkout";
const membershipCheckoutSource = "subberry_membership_checkout";
const dayMs = 86400000;

function discountAt(discount, plan, lastActivity, now) {
  if (!Number.isFinite(lastActivity) || !plan.inactivityDays || !plan.discountDecrease ||
      !Number.isFinite(plan.startingDiscount) || now - lastActivity < plan.inactivityDays * dayMs) {
    return discount;
  }
  return Math.max(plan.startingDiscount, discount - plan.discountDecrease);
}

function billTotals(checkout, plan) {
  const {bill} = checkout;
  const amount = checkout.amountPaise;
  const refunded = Math.min(amount, checkout.refundedAmountPaise ?? 0);
  const retained = amount - refunded;
  const discount = Math.round(bill.discountPaise * retained / amount);
  const eligible = retained > 0 && bill.eligible && retained + discount >= (plan.minimumBillPaise ?? 0);
  return {refunded, retained, discount, eligible};
}

function paidAt(checkout) {
  return checkout.paidAt ?? checkout.verifiedAt ?? checkout.createdAt;
}

function summarizeBills(membership, checkouts) {
  const {plan} = membership;
  const bills = checkouts.filter((checkout) => checkout.bill && checkout.testMode === false &&
    checkout.status === "succeeded" && paidAt(checkout));
  bills.sort((a, b) => paidAt(a).toMillis() - paidAt(b).toMillis() || a.id.localeCompare(b.id));
  let currentDiscount = plan.startingDiscount ?? membership.currentDiscount;
  let totalSavingsPaise = 0;
  let completedVisits = 0;
  let lastActivity = membership.subscriptionDate ?? null;
  for (const checkout of bills) {
    const {retained, discount, eligible} = billTotals(checkout, plan);
    if (retained === 0) continue;
    const time = paidAt(checkout);
    currentDiscount = discountAt(currentDiscount, plan, lastActivity?.toMillis(), time.toMillis());
    lastActivity = time;
    totalSavingsPaise += discount;
    if (!eligible) continue;
    completedVisits++;
    if (plan.qualifyingPurchases && plan.discountIncrease && completedVisits % plan.qualifyingPurchases === 0) {
      currentDiscount = Math.min(plan.maximumDiscount ?? 100, currentDiscount + plan.discountIncrease);
    }
  }
  return {currentDiscount, totalSavingsPaise, completedVisits, discountLastActivityAt: lastActivity};
}

async function readBillSummary(transaction, db, checkout) {
  const member = db.collection(collections.customerMemberships).doc(checkout.membershipId);
  const [record, history] = await Promise.all([
    transaction.get(member),
    transaction.get(db.collection(collections.customerMembershipPayments)
      .where("membershipId", "==", checkout.membershipId).where("status", "==", "succeeded")),
  ]);
  const membership = record.data();
  if (!membership?.plan || membership.customerId !== checkout.customerId ||
      membership.businessId !== checkout.businessId) return null;
  const bills = history.docs.filter((doc) => doc.id !== checkout.id).map((doc) => ({...doc.data(), id: doc.id}));
  return {member, totals: summarizeBills(membership, [...bills, checkout])};
}

function transactionRecord(checkout) {
  const refunded = Math.min(checkout.amountPaise, checkout.refundedAmountPaise ?? 0);
  const bill = checkout.bill;
  const status = refunded === 0 ? "successful" :
    refunded === checkout.amountPaise ? "refunded" : "partially_refunded";
  return {
    source: bill ? checkoutSource : membershipCheckoutSource,
    type: bill ? "bill_payment" : "membership_purchase",
    customerId: checkout.customerId, businessId: checkout.businessId,
    ...(!bill ? {planId: checkout.planId, planName: checkout.plan?.name ?? "Membership"} : {}),
    membershipId: checkout.membershipId, businessName: checkout.businessName,
    status, paymentVerificationStatus: "verified", currency: "INR",
    razorpayPaymentId: checkout.paymentId, paymentMethod: checkout.paymentMethod ?? null,
    ...(bill ? {billAmountPaise: bill.amountPaise, originalDiscountPaise: bill.discountPaise,
      discountPaise: billTotals(checkout, checkout.plan).discount} : {}),
    finalAmountPaise: checkout.amountPaise, amountRefundedPaise: refunded,
    createdAt: paidAt(checkout) ?? Timestamp.now(),
    refunds: checkout.refunds?.map((refund) => ({...refund, status: "completed"})) ??
      (refunded ? [{amountPaise: refunded, status: "completed",
        createdAt: checkout.refundedAt ?? Timestamp.now()}] : []),
  };
}

function checkoutReceiptRef(db, checkoutId) {
  return db.collection(collections.transactions).doc(`subberry_${checkoutId}`);
}

module.exports = {discountAt, readBillSummary, summarizeBills, transactionRecord, checkoutReceiptRef, membershipCheckoutSource};
