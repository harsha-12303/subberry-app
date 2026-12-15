const assert = require("node:assert/strict");
const {test} = require("node:test");
const {membershipForPurchases, verifiedPurchase} = require("./business_membership_levels");

test("each verified purchase boundary resolves to the configured membership and discount", () => {
  const levels = [
    ["Basic", 1, 4, 5], ["Silver", 5, 9, 10], ["Gold", 10, 19, 15],
    ["Platinum", 20, 29, 20], ["Diamond", 30, null, 25],
  ].map(([name, minimumPurchases, maximumPurchases, discountPercent]) =>
    ({name, minimumPurchases, maximumPurchases, discountPercent}));
  assert.equal(membershipForPurchases(0, levels), null);
  for (const tier of levels) {
    assert.equal(membershipForPurchases(tier.minimumPurchases, levels), tier);
    assert.equal(membershipForPurchases(tier.maximumPurchases ?? 100, levels), tier);
  }
});

test("only verified, positive business purchases without refunds count", () => {
  const purchase = {
    businessId: "business-a", customerId: "customer-a",
    amountPaise: 29900, status: "captured", paymentVerificationStatus: "verified",
  };
  assert.equal(verifiedPurchase(purchase), true);
  for (const override of [
    {businessId: null}, {customerId: "invalid/path"}, {amountPaise: 0},
    {status: "failed"}, {paymentVerificationStatus: "pending"},
    {source: "subberry_membership_checkout"},
    {amountRefundedPaise: 100}, {refunds: [{status: "completed"}]},
  ]) {
    assert.equal(verifiedPurchase({...purchase, ...override}), false);
  }
});
