const test = require("node:test");
const assert = require("node:assert/strict");
const {newMembershipPlan} = require("./business_plans");
const {publicPlan} = require("./customer_memberships");

const plan = {name: "Membership", enabled: true, planType: "purchaseMembership",
  basePricePaise: 0, validity: {value: 1, unit: "years"}, minimumBillPaise: 50000,
  startingDiscountPercent: 0, maximumDiscountPercent: 20,
  rewardTerms: {version: 1, totalValueWeight: 60, annualSpendingTargetPaise: 6000000}};

test("new reward terms are saved and published without legacy discounts", () => {
  const result = newMembershipPlan({...plan, maximumDiscountPaise: 30,
    tierVisits: {silver: 5, gold: 5, platinum: 10}, inactivityPeriodDays: 30});
  assert.deepEqual(result, {...plan, description: "", branches: []});
  const published = publicPlan("membership", {...result, maximumDiscountPaise: 30,
    inactivityPeriodDays: 30, tierVisits: {silver: 5, gold: 5, platinum: 10}});
  assert.deepEqual(published.rewardTerms, plan.rewardTerms);
  assert.equal(published.maximumDiscountPaise, undefined);
  assert.equal(published.inactivityDays, undefined);
  assert.equal(published.tierVisits, undefined);
});

test("reward plans reject invalid terms and accept each endpoint", () => {
  for (const terms of [
    {totalValueWeight: -1}, {totalValueWeight: 101}, {totalValueWeight: 60.5},
    {loyaltyWeight: 60}, {version: 2},
    {annualSpendingTargetPaise: 99999}, {annualSpendingTargetPaise: 12000001},
  ]) {
    const invalid = {...plan, rewardTerms: {...plan.rewardTerms, ...terms}};
    assert.throws(() => newMembershipPlan(invalid), {code: "invalid-argument"});
    assert.equal(publicPlan("membership", invalid), null);
  }
  for (const change of [{basePricePaise: 100}, {startingDiscountPercent: 1},
    {maximumDiscountPercent: 19}, {minimumBillPaise: -1}, {minimumBillPaise: 500001},
    {validity: {value: 12, unit: "months"}}, {rewardTerms: null}]) {
    assert.throws(() => newMembershipPlan({...plan, ...change}), {code: "invalid-argument"});
  }
  for (const [weight, target] of [[0, 100000], [100, 12000000]]) {
    const rewardTerms = {version: 1, totalValueWeight: weight, annualSpendingTargetPaise: target};
    assert.deepEqual(newMembershipPlan({...plan, rewardTerms}).rewardTerms, rewardTerms);
  }
  for (const minimumBillPaise of [0, 500000]) {
    const saved = newMembershipPlan({...plan, minimumBillPaise});
    assert.equal(saved.minimumBillPaise, minimumBillPaise);
    assert.equal(publicPlan("membership", saved).minimumBillPaise, minimumBillPaise);
  }
});
