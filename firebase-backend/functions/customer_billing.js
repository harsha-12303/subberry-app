const {Timestamp} = require("firebase-admin/firestore");
const {collections} = require("./firestore_paths");
const {membershipMonth, loyaltyAtMonth, combinedDiscount, rewardSteps} = require("./membership_rewards");
const {decayProgress, discountForProgress, tierAt, tierNames} = require("./loyalty_tiers");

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

function billDiscountAt(membership, now) {
  const {plan} = membership;
  const lastActivity = (membership.discountLastActivityAt ?? membership.subscriptionDate)?.toMillis();
  if (plan.tierVisits && Number.isSafeInteger(membership.loyaltyProgress) && membership.loyaltyProgress >= 0) {
    return discountForProgress(decayProgress(membership.loyaltyProgress, plan, lastActivity, now), plan);
  }
  return discountAt(membership.currentDiscount, plan, lastActivity, now);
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

function summarizeBills(membership, checkouts, receipt) {
  const {plan} = membership;
  const bills = checkouts.filter((checkout) => checkout.bill && checkout.testMode === false &&
    checkout.status === "succeeded" && paidAt(checkout));
  bills.sort((a, b) => paidAt(a).toMillis() - paidAt(b).toMillis() || a.id.localeCompare(b.id));
  let currentDiscount = plan.startingDiscount ?? membership.currentDiscount;
  let totalSavingsPaise = 0;
  let completedVisits = 0;
  let loyaltyProgress = 0;
  let lastActivity = membership.subscriptionDate ?? null;
  let totalSpendingPaise = 0;
  let loyaltyLevel = 0;
  let lastLoyaltyVisitMonth = -1;
  const start = membership.subscriptionDate?.toMillis();
  const expiry = membership.expiryDate?.toMillis();
  for (const checkout of bills) {
    const {retained, discount, eligible} = billTotals(checkout, plan);
    const progress = receipt?.id === checkout.id ? receipt.progress : null;
    if (retained === 0) continue;
    const time = paidAt(checkout);
    if (plan.rewardTerms) {
      const paid = time.toMillis();
      const month = membershipMonth(start, paid);
      if (month < 0 || !(paid < expiry)) continue;
      const before = loyaltyAtMonth(loyaltyLevel, lastLoyaltyVisitMonth, month);
      const firstVisit = month !== lastLoyaltyVisitMonth;
      if (progress) {
        progress.spendPaise = retained;
        progress.discountBefore = combinedDiscount(plan.rewardTerms, totalSpendingPaise, before);
        progress.visit = !firstVisit ? "alreadyCounted" :
          before === rewardSteps ? "maximumReached" : "counted";
      }
      totalSpendingPaise += retained;
      totalSavingsPaise += discount;
      lastActivity = time;
      if (firstVisit) {
        loyaltyLevel = Math.min(rewardSteps, before + 1);
        lastLoyaltyVisitMonth = month;
        completedVisits++;
      }
      if (progress) {
        progress.discountAfter = combinedDiscount(plan.rewardTerms, totalSpendingPaise, loyaltyLevel);
      }
      continue;
    }
    if (plan.tierVisits) {
      loyaltyProgress = decayProgress(loyaltyProgress, plan, lastActivity?.toMillis(), time.toMillis());
      if (progress) progress.discountBefore = discountForProgress(loyaltyProgress, plan);
      if (eligible) loyaltyProgress++;
    } else {
      currentDiscount = discountAt(currentDiscount, plan, lastActivity?.toMillis(), time.toMillis());
      if (progress) progress.discountBefore = currentDiscount;
    }
    lastActivity = time;
    totalSavingsPaise += discount;
    if (progress) {
      progress.visit = eligible ? "counted" : "belowMinimum";
      progress.discountAfter = plan.tierVisits ? discountForProgress(loyaltyProgress, plan) : currentDiscount;
    }
    if (!eligible) continue;
    completedVisits++;
    if (!plan.tierVisits && plan.qualifyingPurchases && plan.discountIncrease &&
        completedVisits % plan.qualifyingPurchases === 0) {
      currentDiscount = Math.min(plan.maximumDiscount ?? 100, currentDiscount + plan.discountIncrease);
      if (progress) progress.discountAfter = currentDiscount;
    }
  }
  if (plan.rewardTerms) {
    currentDiscount = combinedDiscount(plan.rewardTerms, totalSpendingPaise, loyaltyLevel);
    return {currentDiscount, totalSpendingPaise, loyaltyLevel, lastLoyaltyVisitMonth, loyaltyCalendarMonths: true,
      loyaltyCountsAllPaidBills: true, totalSavingsPaise, completedVisits, discountLastActivityAt: lastActivity};
  }
  if (plan.tierVisits) {
    return {currentDiscount: discountForProgress(loyaltyProgress, plan), loyaltyProgress,
      currentTier: tierNames[tierAt(loyaltyProgress, plan.tierVisits)], legacyTierBilling: true,
      totalSavingsPaise, completedVisits, discountLastActivityAt: lastActivity};
  }
  return {currentDiscount, totalSavingsPaise, completedVisits, discountLastActivityAt: lastActivity};
}

function successfulBillHistory(db, membershipId) {
  return db.collection(collections.customerMembershipPayments)
    .where("membershipId", "==", membershipId).where("status", "==", "succeeded");
}

async function currentBillMembership(reader, db, membershipId, membership) {
  const streakUpgrade = membership.plan.rewardTerms && membership.loyaltyCountsAllPaidBills !== true;
  const tierUpgrade = !membership.plan.rewardTerms && membership.plan.tierVisits &&
    membership.legacyTierBilling !== true && membership.completedVisits > 0;
  if (!streakUpgrade && !tierUpgrade) return membership;
  const query = successfulBillHistory(db, membershipId);
  const history = await (reader === db ? query.get() : reader.get(query));
  const bills = history.docs.map((doc) => ({...doc.data(), id: doc.id}));
  if ((tierUpgrade || membership.completedVisits > 0) &&
      !bills.some((bill) => bill.bill && bill.testMode === false)) return membership;
  return {...membership, ...summarizeBills(membership, bills)};
}

async function readBillSummary(transaction, db, checkout) {
  const member = db.collection(collections.customerMemberships).doc(checkout.membershipId);
  const [record, history] = await Promise.all([
    transaction.get(member),
    transaction.get(successfulBillHistory(db, checkout.membershipId)),
  ]);
  const membership = record.data();
  if (!membership?.plan || membership.customerId !== checkout.customerId ||
      membership.businessId !== checkout.businessId) return null;
  const bills = history.docs.filter((doc) => doc.id !== checkout.id).map((doc) => ({...doc.data(), id: doc.id}));
  const progress = checkout.testMode === false ? {
    spendPaise: membership.plan.rewardTerms ? 0 : null,
    visit: (checkout.refundedAmountPaise ?? 0) >= checkout.amountPaise ? "refunded" : "outsideMembership",
    discountBefore: null,
    discountAfter: null,
  } : null;
  const receipt = progress ? {id: checkout.id, progress} : null;
  return {member, totals: summarizeBills(membership, [...bills, checkout], receipt), progress};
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
    ...(checkout.planId ? {planId: checkout.planId} : {}),
    ...(!bill ? {planName: checkout.plan?.name ?? "Membership"} : {}),
    membershipId: checkout.membershipId, businessName: checkout.businessName,
    status, paymentVerificationStatus: "verified", currency: "INR",
    razorpayPaymentId: checkout.paymentId, paymentMethod: checkout.paymentMethod ?? null,
    ...(bill ? {billAmountPaise: bill.amountPaise, originalDiscountPaise: bill.discountPaise,
      discountPaise: billTotals(checkout, checkout.plan).discount,
      ...(checkout.rewardProgress ? {rewardProgress: checkout.rewardProgress} : {})} : {}),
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

module.exports = {discountAt, billDiscountAt, currentBillMembership, readBillSummary, summarizeBills, transactionRecord,
  checkoutReceiptRef, membershipCheckoutSource};
