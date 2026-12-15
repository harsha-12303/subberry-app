const test = require("node:test");
const assert = require("node:assert/strict");
const {tierDiscounts, tierAt, decayProgress, discountForProgress} = require("./loyalty_tiers");

const plan = {startingDiscount: 3, maximumDiscount: 17, inactivityDays: 30,
  tierVisits: {silver: 5, gold: 5, platinum: 10}};
const day = 86400000;

test("tier discounts round each equal interval and use cumulative visit thresholds", () => {
  assert.deepEqual(tierDiscounts(3, 17), [3, 8, 12, 17]);
  assert.deepEqual([0, 4, 5, 10, 20].map((n) => tierAt(n, plan.tierVisits)), [0, 0, 1, 2, 3]);
  assert.equal(discountForProgress(10, plan), 12);
});

test("each inactivity period drops one level and resets partial progress", () => {
  assert.equal(decayProgress(23, plan, 0, 29 * day), 23);
  assert.equal(decayProgress(23, plan, 0, 30 * day), 10);
  assert.equal(decayProgress(23, plan, 0, 60 * day), 5);
  assert.equal(decayProgress(23, plan, 0, 120 * day), 0);
  assert.equal(decayProgress(4, plan, 0, 30 * day), 0);
});
