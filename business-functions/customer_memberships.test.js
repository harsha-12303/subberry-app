const assert = require("node:assert/strict");
const {test} = require("node:test");
const {isCustomerBusiness, publicPlan, membershipExpiry, calculateBill} = require("./customer_memberships");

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
  assert.deepEqual(publicPlan("legacy", {...plan, validity: null, validityYears: 2}).validity, {value: 2, unit: "years"});
  assert.equal(publicPlan("annual", {...plan, published: false}), null);
  assert.equal(publicPlan("annual", {...plan, startingDiscountPercent: 25}), null);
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
