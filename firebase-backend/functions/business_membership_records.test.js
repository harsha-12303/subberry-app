const assert = require("node:assert/strict");
const test = require("node:test");
const {Timestamp} = require("firebase-admin/firestore");
const {businessSubscription, syncBusinessMembershipRecord} = require("./business_membership_records");

const membership = {
  customerId: "customer-1", businessId: "business-1", planId: "plan-1",
  businessName: "Britannia", plan: {name: "Annual"}, status: "active",
  subscriptionDate: Timestamp.fromDate(new Date("2026-12-15")),
  expiryDate: Timestamp.fromDate(new Date("2027-12-15")),
  testMode: false, paidAmountPaise: 100, razorpayPaymentId: "pay_private",
};

test("projects paid memberships without exposing payment provider identifiers", () => {
  const record = businessSubscription(membership);
  assert.equal(record.status, "active");
  assert.equal(record.planName, "Annual");
  assert.equal(record.startedAt, membership.subscriptionDate);
  assert.equal(record.expiresAt, membership.expiryDate);
  assert.equal(record.paymentStatus, "paid");
  assert.equal(record.razorpayPaymentId, undefined);
  assert.equal(businessSubscription({...membership, testMode: true}), null);
  const legacy = businessSubscription({...membership, paidAmountPaise: undefined});
  assert.equal(legacy.status, "active");
  assert.equal(legacy.paymentStatus, undefined);
  assert.equal(legacy.amountPaise, undefined);
  const refunded = businessSubscription({...membership, refundedAmountPaise: 100});
  assert.equal(refunded.status, "cancelled");
  assert.equal(refunded.paymentStatus, "refunded");
});

test("sync creates one customer for multiple memberships and is safe to rerun", async () => {
  const records = new Map([
    ["customerMemberships/first", {...membership, totalSpendingPaise: 54003, loyaltyLevel: 4, isRenewal: true}],
    ["customerMemberships/second", {...membership, planId: "plan-2", status: "refunded"}],
    ["transactions/subberry_second", {source: "subberry_membership_checkout", status: "refunded",
      refunds: [{createdAt: membership.subscriptionDate}]}],
    ["portalProfiles/customer-1", {name: "Sample Customer", email: "private@example.com"}],
  ]);
  const reference = (path) => ({path, id: path.split("/").at(-1),
    collection: (name) => reference(`${path}/${name}`), doc: (id) => reference(`${path}/${id}`)});
  let writes = 0;
  const db = {
    collection: reference,
    runTransaction: (run) => run({
      getAll: async (...refs) => refs.map(({path}) => ({
        exists: records.has(path), data: () => records.get(path), get: (key) => records.get(path)?.[key],
      })),
      create: ({path}, data) => { assert.equal(records.has(path), false); records.set(path, data); writes++; },
      set: ({path}, data) => { records.set(path, data); writes++; },
      delete: ({path}) => { records.delete(path); writes++; },
    }),
  };

  await syncBusinessMembershipRecord(db, reference("customerMemberships/first"));
  await syncBusinessMembershipRecord(db, reference("customerMemberships/first"));
  await syncBusinessMembershipRecord(db, reference("customerMemberships/second"));
  assert.equal(writes, 3);
  assert.deepEqual(records.get("businesses/business-1/customers/customer-1"), {
    businessId: "business-1", customerId: "customer-1", displayName: "Sample Customer",
  });
  assert.equal(records.get("subscriptions/subberry_first").customerName, "Sample Customer");
  assert.equal(records.get("subscriptions/subberry_first").membershipId, "first");
  assert.equal(records.get("subscriptions/subberry_first").totalSpendingPaise, 54003);
  assert.equal(records.get("subscriptions/subberry_first").loyaltyLevel, 4);
  assert.equal(records.get("subscriptions/subberry_first").isRenewal, true);
  assert.equal(records.get("subscriptions/subberry_second").planId, "plan-2");
  assert.equal(records.get("subscriptions/subberry_second").cancelledAt, membership.subscriptionDate);
});
