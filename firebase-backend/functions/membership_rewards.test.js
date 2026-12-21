const test = require("node:test");
const assert = require("node:assert/strict");
const {Timestamp} = require("firebase-admin/firestore");
const {combinedDiscount, membershipMonth, rewardDiscountAt} = require("./membership_rewards");
const {summarizeBills} = require("./customer_billing");

const rewardTerms = {version: 1, totalValueWeight: 60, annualSpendingTargetPaise: 6000000};
const start = Date.parse("2025-01-31T10:00:00Z");
const member = {plan: {startingDiscount: 0, minimumBillPaise: 50000, rewardTerms},
  subscriptionDate: Timestamp.fromMillis(start), expiryDate: Timestamp.fromDate(new Date("2026-01-31T10:00:00Z"))};
const bill = (id, date, fields = {}) => ({
  id, paidAt: Timestamp.fromDate(new Date(date)), status: "succeeded", testMode: false,
  amountPaise: 500000, bill: {eligible: true, discountPaise: 0}, ...fields,
});

test("spending thresholds and maximum discount are bounded", () => {
  assert.equal(combinedDiscount(rewardTerms, 499999, 0), 0);
  assert.equal(combinedDiscount(rewardTerms, 500000, 0), 1);
  assert.equal(combinedDiscount(rewardTerms, 6000000, 12), 20);
  assert.equal(combinedDiscount(rewardTerms, 9000000, 15), 20);
  assert.equal(combinedDiscount({...rewardTerms, annualSpendingTargetPaise: 100000}, 8333, 0), 0);
  assert.equal(combinedDiscount({...rewardTerms, annualSpendingTargetPaise: 100000}, 8334, 0), 1);
});

test("calendar months start at midnight India time, including across years", () => {
  const month = (date) => membershipMonth(start, Date.parse(date));
  assert.equal(month("2025-01-31T09:59:59Z"), -1);
  assert.equal(month("2025-01-31T18:29:59Z"), 0);
  assert.equal(month("2025-01-31T18:30:00Z"), 1);
  assert.equal(month("2025-02-28T18:30:00Z"), 2);
  assert.equal(month("2026-01-31T10:00:00Z"), 12);
});

test("November 29 and December 2 earn separate loyalty levels even when enrollment was November 29", () => {
  const membership = {...member, subscriptionDate: Timestamp.fromDate(new Date("2025-11-29T03:00:00Z")),
    expiryDate: Timestamp.fromDate(new Date("2026-11-29T03:00:00Z"))};
  const november = bill("nov", "2025-11-29T10:00:00Z");
  const december = bill("dec", "2025-12-02T10:00:00Z");
  const totals = summarizeBills(membership, [november, december, bill("repeat", "2025-12-03T10:00:00Z")]);
  assert.equal(totals.loyaltyLevel, 2);
  assert.equal(totals.lastLoyaltyVisitMonth, 1);
  assert.equal(totals.completedVisits, 2);

  const finalMonth = summarizeBills(membership, [november, december,
    bill("final", "2026-11-28T10:00:00Z"), bill("expired", "2026-11-29T03:00:00Z")]);
  assert.equal(finalMonth.lastLoyaltyVisitMonth, 12);
  assert.equal(finalMonth.loyaltyLevel, 1);
  assert.equal(finalMonth.completedVisits, 3);
});

test("verified bills count spending, one visit per month, missed months and refunds", () => {
  const bills = [
    bill("expired", "2026-01-31T10:00:00Z"),
    bill("before", "2025-01-31T09:59:59Z"),
    bill("one", "2025-01-31T11:00:00Z"),
    bill("repeat", "2025-01-31T12:00:00Z"),
    bill("two", "2025-02-02T10:00:00Z"),
    bill("three", "2025-03-02T10:00:00Z"),
    bill("below", "2025-04-02T10:00:00Z", {amountPaise: 20000, bill: {eligible: false, discountPaise: 0}}),
    bill("five", "2025-05-02T10:00:00Z"),
    bill("unverified", "2025-05-03T10:00:00Z", {status: "pending"}),
  ];
  const totals = summarizeBills(member, bills);
  assert.equal(totals.completedVisits, 5);
  assert.equal(totals.totalSpendingPaise, 2520000);
  assert.equal(totals.loyaltyLevel, 5);
  assert.equal(totals.lastLoyaltyVisitMonth, 4);
  assert.equal(totals.currentDiscount, 25 / 3);
  const repeat = {};
  summarizeBills(member, bills, {id: "repeat", progress: repeat});
  assert.deepEqual(repeat, {spendPaise: 500000, visit: "alreadyCounted",
    discountBefore: 5 / 3, discountAfter: 8 / 3});
  const below = {};
  summarizeBills(member, bills, {id: "below", progress: below});
  assert.equal(below.visit, "counted");
  assert.equal(below.spendPaise, 20000);
  assert.equal(below.discountBefore, 6);
  assert.equal(below.discountAfter, 20 / 3);
  const nextAprilBill = {};
  summarizeBills(member, [...bills, bill("april-repeat", "2025-04-03T10:00:00Z")],
    {id: "april-repeat", progress: nextAprilBill});
  assert.equal(nextAprilBill.visit, "alreadyCounted");
  assert.equal(rewardDiscountAt({...member, ...totals}, Date.parse("2025-06-30T10:00:00Z")), 25 / 3);
  assert.equal(rewardDiscountAt({...member, ...totals}, Date.parse("2025-07-31T10:00:00Z")), 23 / 3);

  const refunded = summarizeBills(member, bills.map((entry) => entry.id === "two" ?
    {...entry, refundedAmountPaise: entry.amountPaise} : entry));
  assert.equal(refunded.completedVisits, 4);
  assert.equal(refunded.totalSpendingPaise, 2020000);
  assert.equal(refunded.loyaltyLevel, 3);
});
