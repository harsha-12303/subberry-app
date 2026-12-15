const assert = require("node:assert/strict");
const {test} = require("node:test");
const {isCustomerBusiness, publicPlan, publicBusiness, createMembership, membershipExpiry, calculateBill} = require("./customer_memberships");
const {Timestamp} = require("firebase-admin/firestore");
const {newMembershipPlan} = require("./business_plans");

const plan = {
  enabled: true, name: "Annual membership", basePricePaise: 100,
  validity: {value: 1, unit: "years"}, minimumBillPaise: 1000,
  startingDiscountPercent: 5, maximumDiscountPercent: 20,
  maximumDiscountPaise: 400,
};

test("catalog honors published business and enabled plan status, including legacy flags", () => {
  assert.equal(isCustomerBusiness({published: true}), true);
  assert.equal(isCustomerBusiness({published: true, status: "pending"}), false);
  assert.equal(isCustomerBusiness({published: true, active: false}), false);
  assert.equal(isCustomerBusiness({published: false}), false);
  assert.equal(publicPlan("annual", plan).pricePaise, 100);
  const standard = publicPlan("standard", {...plan, basePricePaise: 0, tierVisits: {silver: 5, gold: 5, platinum: 10}});
  assert.equal(standard.pricePaise, 100);
  assert.equal(publicPlan("legacy", {...plan, basePricePaise: 29900}).pricePaise, 100);
  assert.deepEqual(standard.tierVisits, {silver: 5, gold: 5, platinum: 10});
  assert.equal(publicPlan("invalid", {...plan, tierVisits: {silver: 0, gold: 5, platinum: 10}}).tierVisits, undefined);
  assert.deepEqual(publicPlan("legacy", {...plan, validity: null, validityYears: 2}).validity, {value: 2, unit: "years"});
  assert.equal(publicPlan("annual", {...plan, published: false}), null);
  assert.equal(publicPlan("annual", {...plan, startingDiscountPercent: 25}), null);
});

test("public business data contains only public branch names", () => {
  const business = publicBusiness("shop", {name: "Shop", branches: ["Central", {bankAccount: "private"}], kyc: "private", bankAccount: "private"});
  assert.deepEqual(business.branches, ["Central"]);
  assert.equal(business.kyc, undefined);
  assert.equal(business.bankAccount, undefined);
});

test("activation of a visit-based membership initializes bronze and zero totals", () => {
  const writes = [];
  const transaction = {create: (ref, data) => writes.push({ref, data}), set: () => {}};
  const db = {collection: () => ({doc: () => ({collection: () => ({doc: (id) => id})})})};
  const start = Timestamp.fromDate(new Date("2026-01-01T00:00:00Z"));
  createMembership(transaction, db, {membershipRef: {id: 'member'}, keyRef: {}, uid: 'customer',
    businessId: 'business', businessName: 'Shop', businessLogo: '', now: start, testMode: false,
    plan: publicPlan("standard", {...plan, basePricePaise: 0, tierVisits: {silver: 5, gold: 5, platinum: 10}}),
    payment: {id: "pay_example", amount: 100}});
  const member = writes[0].data;
  assert.equal(member.currentTier, 'bronze');
  assert.equal(member.currentDiscount, 5);
  assert.equal(member.loyaltyProgress, 0);
  assert.equal(member.completedVisits, 0);
  assert.equal(member.totalSavingsPaise, 0);
  assert.equal(member.totalSpendingPaise, 0);
  assert.equal(member.paidAmountPaise, 100);
  assert.equal(member.expiryDate.toDate().toISOString(), '2027-01-01T00:00:00.000Z');
});

test("reward membership activation preserves the published terms in its purchase snapshot", () => {
  const rewardTerms = {version: 1, totalValueWeight: 45, annualSpendingTargetPaise: 3150000};
  const published = newMembershipPlan({
    ...plan, planType: "purchaseMembership", basePricePaise: 0,
    startingDiscountPercent: 0, rewardTerms,
  });
  const purchases = new Map();
  const transaction = {create: (ref, data) => purchases.set(ref, data), set: () => {}};
  const db = {collection: () => ({doc: () => ({collection: () => ({doc: (id) => id})})})};
  const start = Timestamp.fromDate(new Date("2026-12-14T10:00:00Z"));
  const membershipRef = {id: "reward-membership"};
  createMembership(transaction, db, {
    membershipRef, keyRef: {}, uid: "customer", businessId: "business",
    businessName: "Shop", businessLogo: "", now: start, testMode: false,
    plan: publicPlan("membership", published),
  });
  const saved = purchases.get(membershipRef);
  assert.equal(saved.businessId, "business");
  assert.equal(saved.planId, "membership");
  assert.deepEqual(saved.plan.rewardTerms, rewardTerms);
  assert.equal(saved.plan.minimumBillPaise, published.minimumBillPaise);
  assert.equal(saved.plan.maximumDiscount, 20);
  assert.equal(saved.subscriptionDate.toMillis(), start.toMillis());
  assert.equal(saved.currentDiscount, 0);
  assert.equal(saved.totalSpendingPaise, 0);
  assert.equal(saved.loyaltyLevel, 0);
  assert.equal(saved.lastLoyaltyVisitMonth, -1);
});

test("expiry uses UTC calendar periods and clamps dates at the end of the month", () => {
  const start = new Date("2024-02-29T05:23:13Z");
  assert.equal(membershipExpiry(start, plan.validity).toISOString(), "2025-02-28T05:23:13.000Z");
  assert.equal(membershipExpiry(start, {unit: "days", value: 1}).toISOString(), "2024-03-01T05:23:13.000Z");
  assert.equal(membershipExpiry(new Date("2026-01-31T05:23:13Z"), {unit: "months", value: 1}).toISOString(), "2026-02-28T05:23:13.000Z");
});

test("bill estimates validate integer paise, enforce the minimum and cap, and round savings", () => {
  const snapshot = publicPlan("annual", plan);
  assert.throws(() => calculateBill(0, 5, snapshot), {code: "invalid-argument"});
  assert.throws(() => calculateBill(1000.5, 5, snapshot), {code: "invalid-argument"});
  assert.deepEqual(calculateBill(999, 5, snapshot), {amountPaise: 999, discountPaise: 0, payablePaise: 999, eligible: false});
  assert.deepEqual(calculateBill(1010, 5, snapshot), {amountPaise: 1010, discountPaise: 51, payablePaise: 959, eligible: true});
  assert.deepEqual(calculateBill(10000, 5, snapshot), {amountPaise: 10000, discountPaise: 400, payablePaise: 9600, eligible: true});
});
