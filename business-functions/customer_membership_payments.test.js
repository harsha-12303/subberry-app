const assert = require("node:assert/strict");
const {createHmac} = require("node:crypto");
const test = require("node:test");
const {applyRefund, billContext, directBillPaymentLink, reconcile, requireLiveCheckoutClient, signatureMatches, upiPaymentLink, canAbandonBill} = require("./customer_membership_payments");
const {discountAt, summarizeBills} = require("./customer_billing");
const {Timestamp} = require("firebase-admin/firestore");

const config = {keyId: "rzp_test_example", secret: "test-only-secret"};
const checkout = {
  id: "checkout1", customerId: "customer1", businessId: "business1", planId: "annual",
  businessName: "Example Shop", businessLogo: "", amountPaise: 29900, status: "ready",
  orderId: "order_example",
  plan: {id: "annual", name: "Annual membership", startingDiscount: 5, validity: {value: 1, unit: "years"}},
};
const payment = {
  id: "pay_example", order_id: checkout.orderId, amount: checkout.amountPaise, currency: "INR",
  status: "captured", captured: true, amount_refunded: 0, method: "netbanking",
};
const signature = (message) => createHmac("sha256", config.secret).update(message).digest("hex");

function checkoutTransaction(initial = checkout) {
  const records = new Map([["customerMembershipPayments/checkout1", initial]]);
  function collection(path) {
    const query = (filters) => ({path, filters,
      where: (field, operator, value) => query([...filters, [field, value]]),
    });
    return {...query([]), doc: (id) => ({id, path: `${path}/${id}`, parent: collection(path),
      collection: (name) => collection(`${path}/${id}/${name}`),
    })};
  }
  const db = {
    collection,
    runTransaction: (action) => action({
      get: async (ref) => ref.filters ? {docs: [...records].filter(([path, data]) =>
        path.startsWith(`${ref.path}/`) && ref.filters.every(([field, value]) => data[field] === value))
        .map(([path, data]) => ({id: path.split("/").at(-1), data: () => data}))} : ({
        id: ref.id, data: () => records.get(ref.path), get: (field) => records.get(ref.path)?.[field],
      }),
      create: (ref, data) => {
        assert.ok(!records.has(ref.path));
        records.set(ref.path, data);
      },
      set: (ref, data, {merge} = {}) => {
        records.set(ref.path, {...(merge ? records.get(ref.path) : {}), ...data});
      },
      update: (ref, data) => records.set(ref.path, {...records.get(ref.path), ...data}),
    }),
  };
  return {db, records, ref: db.collection("customerMembershipPayments").doc(checkout.id)};
}

test("webhook signatures authenticate the raw body", () => {
  const body = Buffer.from('{"event":"payment.captured"}');
  const digest = signature(body);
  assert.equal(signatureMatches(config.secret, body, digest), true);
  assert.equal(signatureMatches(config.secret, Buffer.concat([body, Buffer.from(" ")]), digest), false);
  assert.equal(signatureMatches(config.secret, body, "malformed"), false);
});

test("UPI checkout accepts the original payment app link and rejects hosted redirects", () => {
  const url = "upi://pay?pa=subberry%40bank&tr=abc123&am=299.00&cu=INR";
  const result = (url) => ({razorpay_payment_id: "pay_example", next: [{action: "intent", url}]});
  assert.equal(upiPaymentLink(result(url)), url);
  for (const unsupported of ["https://example.test/checkout", "upi://pay@evil?pa=x&tr=y", "upi://pay?pa=x"]) {
    assert.throws(() => upiPaymentLink(result(unsupported)), {code: "unavailable"});
  }
});

test("closing a bill requires every attempt to have stopped before authorisation", () => {
  const closed = {...checkout, status: "failed", openedAt: {}, closedAt: {}};
  const rejectedAtInitiation = {...payment, status: "failed", captured: false, error_step: "payment_initiation"};
  assert.equal(canAbandonBill(checkout, []), true);
  assert.equal(canAbandonBill(closed, [rejectedAtInitiation]), true);
  assert.equal(canAbandonBill({...closed, closedAt: null}, [rejectedAtInitiation]), false);
  assert.equal(canAbandonBill({...closed, status: "pending"}, [rejectedAtInitiation]), false);
  assert.equal(canAbandonBill(closed, [{...rejectedAtInitiation, error_step: "payment_authorization"}]), false);
  const cancelled = {...rejectedAtInitiation, error_step: "payment_authentication", error_reason: "payment_cancelled"};
  assert.equal(canAbandonBill(closed, [cancelled]), true);
  assert.equal(canAbandonBill(closed, [cancelled, {...cancelled, error_reason: "payment_timed_out"}]), false);
  assert.equal(canAbandonBill(closed, [rejectedAtInitiation, payment]), false);
});

test("reconciliation closes a legacy bill when the provider confirms cancellation", async (t) => {
  const legacy = {...checkout, status: "failed", openedAt: Timestamp.now()};
  const {db, ref} = checkoutTransaction(legacy);
  t.mock.method(globalThis, "fetch", async () => Response.json({items: [{
    ...payment, status: "failed", captured: false,
    error_step: "payment_authentication", error_reason: "payment_cancelled",
  }]}));
  const reconciled = await reconcile(db, config, ref, legacy);
  assert.equal(reconciled.status, "cancelled");
  assert.ok(reconciled.closedAt);
});

test("a closed bill can be abandoned after a customer UPI authentication timeout with no bank reference", () => {
  const closed = {...checkout, status: "failed", openedAt: {}, closedAt: {}};
  const expired = {
    ...payment, method: "upi", status: "failed", captured: false,
    error_source: "customer", error_step: "payment_authentication",
    error_reason: "payment_timed_out", acquirer_data: {rrn: null},
  };
  assert.equal(canAbandonBill(closed, [expired]), true);
  for (const change of [
    {status: "created"}, {captured: true}, {error_source: "bank"},
    {error_step: "payment_authorization"}, {acquirer_data: {rrn: "bank-reference"}},
  ]) {
    assert.equal(canAbandonBill(closed, [{...expired, ...change}]), false);
  }
  assert.equal(canAbandonBill({...closed, closedAt: null}, [expired]), false);
  assert.equal(canAbandonBill(closed, [expired, payment]), false);
});

test("an unconfirmed UPI start keeps retries pending while the order is settling", async (t) => {
  const latest = {...checkout, upiAttempt: {expiresAt: Timestamp.fromMillis(Date.now() + 60000)}};
  const {db, ref, records} = checkoutTransaction(latest);
  const failed = {...payment, status: "failed", captured: false};
  t.mock.method(globalThis, "fetch", async () => Response.json({items: [failed]}));
  assert.equal((await reconcile(db, config, ref, latest)).status, "pending");
  const terminalAttempt = {...latest, upiAttempt: {...latest.upiAttempt, paymentId: failed.id}};
  records.set(ref.path, terminalAttempt);
  assert.equal((await reconcile(db, config, ref, terminalAttempt)).status, "failed");
});

test("a forged checkout signature is rejected before Razorpay is queried", async (t) => {
  const provider = t.mock.method(globalThis, "fetch", async () => assert.fail("Razorpay was queried"));
  const {db, records, ref} = checkoutTransaction();
  await assert.rejects(reconcile(db, config, ref, checkout, {
    orderId: checkout.orderId, paymentId: payment.id, signature: "a".repeat(64),
  }), {code: "permission-denied"});
  assert.equal(provider.mock.callCount(), 0);
  assert.equal(records.size, 1);
});

test("authorized and mismatched Razorpay payments do not activate a membership", async (t) => {
  let result = {...payment, status: "authorized", captured: false};
  t.mock.method(globalThis, "fetch", async () => Response.json({items: [result]}));
  const {db, records, ref} = checkoutTransaction();
  assert.equal((await reconcile(db, config, ref, checkout)).status, "pending");
  assert.equal(records.size, 1);
  result = {...payment, amount: 1};
  await assert.rejects(reconcile(db, config, ref, checkout), {code: "unavailable"});
  assert.equal(records.size, 1);
});

test("captured payments atomically create one linked membership across retries", async (t) => {
  t.mock.method(globalThis, "fetch", async (url) => {
    assert.match(url, /\/orders\/order_example\/payments$/);
    return Response.json({items: [payment]});
  });
  const {db, records, ref} = checkoutTransaction();
  const first = await reconcile(db, config, ref, checkout, {
    orderId: checkout.orderId, paymentId: payment.id,
    signature: signature(`${checkout.orderId}|${payment.id}`),
  });
  const repeated = await reconcile(db, config, ref, checkout);
  assert.equal(first.status, "succeeded");
  assert.equal(repeated.membershipId, first.membershipId);
  const memberships = [...records.keys()].filter((path) => path.startsWith("customerMemberships/"));
  assert.equal(memberships.length, 1);
  const membership = records.get(memberships[0]);
  assert.equal(membership.customerId, checkout.customerId);
  assert.equal(membership.businessId, checkout.businessId);
  assert.equal(membership.planId, checkout.planId);
  assert.equal(membership.paidAmountPaise, checkout.amountPaise);
  assert.equal(membership.testMode, true);
  assert.equal(records.get(ref.path).paymentId, payment.id);
  assert.equal(records.has("transactions/subberry_checkout1"), false);
});

test("live checkout requires a compatible app build", () => {
  assert.throws(() => requireLiveCheckoutClient({testMode: false}, {}), {code: "failed-precondition"});
  assert.doesNotThrow(() => requireLiveCheckoutClient({testMode: false}, {checkoutVersion: 2}));
  assert.doesNotThrow(() => requireLiveCheckoutClient({testMode: true}, {}));
});

test("bill quotes and direct UPI links use the current membership and approved payee", async () => {
  const {calculateBill} = require("./customer_memberships");
  const {Timestamp} = require("firebase-admin/firestore");
  const {db, records} = checkoutTransaction();
  const reader = {
    getAll: async (...refs) => refs.map(({path}) => ({
      data: () => records.get(path),
      get: (field) => records.get(path)?.[field],
    })),
  };
  records.set("customerMemberships/live-member", {
    customerId: "member-owner", businessId: "star", status: "active", testMode: false,
    expiryDate: Timestamp.fromMillis(Date.now() + 86400000),
    currentDiscount: 5,
    plan: {minimumBillPaise: 29900},
  });
  records.set("businesses/star", {
    name: "Star & Co", ownerUid: "business-owner", status: "active", approvalStatus: "approved", published: true,
  });
  records.set("businesses/star/verification/payment", {status: "verified", provider: "manual"});
  await assert.rejects(billContext(reader, db, "another-customer", "live-member"), {code: "not-found"});
  const {membership, businessName} = await billContext(reader, db, "member-owner", "live-member");
  assert.equal(businessName, "Star & Co");
  assert.deepEqual(calculateBill(50000, membership.currentDiscount, membership.plan), {
    amountPaise: 50000, discountPaise: 2500, payablePaise: 47500, eligible: true,
  });
  const link = (owner = "member-owner", payable = 47500) =>
    directBillPaymentLink(reader, db, owner, "live-member", 50000, payable);
  await assert.rejects(link(), {code: "failed-precondition", message: /approved UPI ID/});
  const summaryPath = "businesses/star/verification/bankAccountSummary";
  const summary = {upiId: "star@bank", ownerUid: "business-owner", registrationRevision: null};
  records.set(summaryPath, {...summary, ownerUid: "old-owner"});
  await assert.rejects(link(), {code: "failed-precondition", message: /approved UPI ID/});
  records.set(summaryPath, {...summary, registrationRevision: "old-revision"});
  await assert.rejects(link(), {code: "failed-precondition", message: /approved UPI ID/});
  records.set(summaryPath, summary);
  await assert.rejects(link("another-customer"), {code: "not-found"});
  await assert.rejects(link("member-owner", 47000), {code: "failed-precondition", message: /bill total changed/});
  const url = new URL(await link());
  const reference = url.searchParams.get("tr");
  assert.equal(url.protocol, "upi:");
  assert.equal(url.host, "pay");
  assert.equal(url.searchParams.get("pa"), "star@bank");
  assert.equal(url.searchParams.get("pn"), "Star & Co");
  assert.equal(url.searchParams.get("am"), "475.00");
  assert.equal(url.searchParams.get("cu"), "INR");
  assert.match(reference, /^[a-f0-9]{32}$/);
  assert.notEqual(new URL(await link()).searchParams.get("tr"), reference);
});

test("a captured bill records the payment and savings without activating another membership", async (t) => {
  const billCheckout = {
    ...checkout,
    testMode: false,
    membershipId: "active-membership",
    bill: {amountPaise: 30900, discountPaise: 1000, payablePaise: 29900, eligible: true},
  };
  const {db, records, ref} = checkoutTransaction(billCheckout);
  records.set("customerMemberships/active-membership", {status: "active", paidAmountPaise: 100,
    customerId: checkout.customerId, businessId: checkout.businessId, plan: checkout.plan});
  t.mock.method(globalThis, "fetch", async () => Response.json({items: [payment]}));
  const result = await reconcile(db, config, ref, billCheckout);
  assert.equal(result.status, "succeeded");
  assert.equal(result.membershipId, "active-membership");
  assert.equal(records.get(ref.path).bill.discountPaise, 1000);
  assert.equal(records.get("customerMemberships/active-membership").paidAmountPaise, 100);
  assert.equal(records.get("customerMemberships/active-membership").totalSavingsPaise, 1000);
  assert.equal(records.get("transactions/subberry_checkout1").finalAmountPaise, 29900);
  assert.equal(records.has("customerMemberships/checkout1"), false);
  assert.equal((await reconcile(db, config, ref, billCheckout)).status, "succeeded");
  assert.equal([...records.keys()].filter((path) => path.startsWith("transactions/")).length, 1);
});

test("bill discounts increase, decay after inactivity and account for previous refunds", () => {
  const day = 86400000;
  const at = (days) => Timestamp.fromMillis(days * day);
  const plan = {startingDiscount: 5, maximumDiscount: 10, minimumBillPaise: 20000,
    qualifyingPurchases: 2, discountIncrease: 3, inactivityDays: 30, discountDecrease: 2};
  const membership = {plan, currentDiscount: 5, subscriptionDate: at(0)};
  const bill = {amountPaise: 30000, discountPaise: 1000, payablePaise: 29000, eligible: true};
  const paid = (days, refundedAmountPaise = 0) => ({id: String(days), testMode: false, status: "succeeded",
    bill, paidAt: at(days), amountPaise: 29000, refundedAmountPaise});
  const progress = summarizeBills(membership, [paid(1), paid(2)]);
  assert.equal(progress.currentDiscount, 8);
  assert.equal(discountAt(progress.currentDiscount, plan, at(2).toMillis(), at(32).toMillis()), 6);
  assert.equal(summarizeBills(membership, [paid(2), paid(1), paid(33), paid(34)]).currentDiscount, 9);
  assert.equal(summarizeBills(membership, [paid(2), paid(1, 29000)]).completedVisits, 1);
  assert.equal(summarizeBills(membership, [paid(1, 14500)]).totalSavingsPaise, 500);
});

test("processed bill refunds update the ledger and membership once across retries", async (t) => {
  const billCheckout = {...checkout, testMode: false, status: "succeeded", paymentId: payment.id,
    verifiedAt: Timestamp.now(), membershipId: "active-membership",
    bill: {amountPaise: 30900, discountPaise: 1000, payablePaise: 29900, eligible: true}};
  const {db, records, ref} = checkoutTransaction(billCheckout);
  records.set("customerMemberships/active-membership", {status: "active", customerId: checkout.customerId,
    businessId: checkout.businessId, plan: checkout.plan});
  t.mock.method(globalThis, "fetch", async (url) => Response.json(url.includes("/refunds?") ? {items: [{
    id: "rfnd_example", currency: "INR", payment_id: payment.id, amount: payment.amount,
    status: "processed", created_at: 1000,
  }]} : {...payment, status: "refunded", amount_refunded: payment.amount}));
  await applyRefund(db, config, ref, billCheckout, payment.id);
  await applyRefund(db, config, ref, billCheckout, payment.id);
  const bill = records.get("transactions/subberry_checkout1");
  assert.equal(bill.status, "refunded");
  assert.equal(bill.refunds.length, 1);
  assert.equal(bill.amountRefundedPaise, payment.amount);
  assert.equal(records.get("customerMemberships/active-membership").totalSavingsPaise, 0);
  assert.equal(records.get("customerMemberships/active-membership").completedVisits, 0);
});

test("a live authorized payment is captured for the order amount and kept separate from test memberships", async (t) => {
  const liveCheckout = {...checkout, testMode: false};
  const {db, records, ref} = checkoutTransaction(liveCheckout);
  const {membershipKeyRef} = require("./customer_memberships");
  const keys = [true, false].map((mode) => membershipKeyRef(
    db, liveCheckout.customerId, liveCheckout.businessId, liveCheckout.planId, mode,
  ));
  assert.notEqual(keys[0].id, keys[1].id);
  const {Timestamp} = require("firebase-admin/firestore");
  records.set(keys[0].path, {membershipId: "test-membership", expiryDate: Timestamp.fromMillis(Date.now() + 86400000)});
  records.set("customerMemberships/test-membership", {status: "active", testMode: true});
  const fetch = t.mock.method(globalThis, "fetch", async (url, request) => {
    if (url.endsWith("/capture")) {
      assert.equal(request.method, "POST");
      assert.deepEqual(JSON.parse(request.body), {amount: checkout.amountPaise, currency: "INR"});
      return Response.json(payment);
    }
    return Response.json({items: [{...payment, status: "authorized", captured: false}]});
  });
  assert.equal((await reconcile(db, config, ref, liveCheckout)).status, "succeeded");
  assert.equal(fetch.mock.callCount(), 2);
  const created = records.get("customerMemberships/checkout1");
  assert.equal(created.testMode, false);
  assert.equal(created.paidAmountPaise, liveCheckout.amountPaise);
  assert.equal(records.get(keys[0].path).membershipId, "test-membership");
  assert.equal(records.get(keys[1].path).membershipId, "checkout1");
  const receipt = records.get("transactions/subberry_checkout1");
  assert.equal(receipt.source, "subberry_membership_checkout");
  assert.equal(receipt.businessId, liveCheckout.businessId);
  assert.equal(receipt.planId, liveCheckout.planId);
  assert.equal(receipt.paymentVerificationStatus, "verified");
  assert.equal(receipt.status, "successful");
  await reconcile(db, config, ref, liveCheckout);
  assert.equal([...records.keys()].filter((key) => key.startsWith("transactions/")).length, 1);
});

test("refunding a live membership updates the same plan receipt", async (t) => {
  const liveCheckout = {...checkout, testMode: false, status: "succeeded", paymentId: payment.id,
    membershipId: "live-membership", paidAt: Timestamp.now()};
  const {db, records, ref} = checkoutTransaction(liveCheckout);
  records.set("customerMemberships/live-membership", {status: "active", razorpayPaymentId: payment.id});
  t.mock.method(globalThis, "fetch", async (url) => Response.json(url.includes("/refunds?") ? {items: [{
    id: "rfnd_example", currency: "INR", payment_id: payment.id, amount: payment.amount,
    status: "processed", created_at: 1000,
  }]} : {...payment, status: "refunded", amount_refunded: payment.amount}));
  await applyRefund(db, config, ref, liveCheckout, payment.id);
  const receipt = records.get("transactions/subberry_checkout1");
  assert.equal(receipt.status, "refunded");
  assert.equal(receipt.planId, liveCheckout.planId);
  assert.equal(receipt.amountRefundedPaise, payment.amount);
  assert.equal(records.get("customerMemberships/live-membership").status, "refunded");
});
