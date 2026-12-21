const {createHash, createHmac, timingSafeEqual} = require("node:crypto");
const {FieldValue, Timestamp} = require("firebase-admin/firestore");
const {getFirestore} = require("./firestore_database");
const {isDeepStrictEqual} = require("node:util");

const {defineSecret} = require("firebase-functions/params");
const {HttpsError, onCall, onRequest} = require("firebase-functions/v2/https");
const {
  availablePlan, calculateBill, checkoutIsTest, createMembership, customerUid, enabledPlans, hasVerifiedBankAccount,
  identifier, isCustomerBusiness, membershipExpiry, membershipFeePaise, membershipKeyRef, paymentVerificationRef,
  publicBusiness,
} = require("./customer_memberships");
const {collections} = require("./firestore_paths");
const {checkoutReceiptRef, currentBillMembership, billDiscountAt, readBillSummary,
  transactionRecord} = require("./customer_billing");
const {rewardDiscountAt} = require("./membership_rewards");
const {traceWorkflow} = require("./workflow_diagnostics");

const apiSecret = defineSecret(checkoutIsTest() ? "RAZORPAY_KEY_SECRET" : "RAZORPAY_LIVE_KEY_SECRET");
const webhookSecret = defineSecret("RAZORPAY_WEBHOOK_SECRET");
const options = {region: "asia-south1", secrets: [apiSecret]};
const currency = "INR";
const liveCheckoutVersion = 2;
const upiExpiryMinutes = 5;

function directUpiEnabled() {
  return process.env.SUBBERRY_DIRECT_UPI_ENABLED === "true";
}

function requireLiveCheckoutClient(config, data) {
  if (!config.testMode && data?.checkoutVersion !== liveCheckoutVersion) {
    throw new HttpsError("failed-precondition", "Update Subberry to use live membership payments.");
  }
}

function credentials() {
  const keyId = process.env.RAZORPAY_KEY_ID?.trim();
  const secret = apiSecret.value();
  const testMode = checkoutIsTest();
  const keyPattern = testMode ? /^rzp_test_[a-zA-Z0-9]+$/ : /^rzp_live_[a-zA-Z0-9]+$/;
  if (!keyPattern.test(keyId ?? "") || !secret || (!testMode && process.env.FUNCTIONS_EMULATOR === "true")) {
    throw new HttpsError("unavailable", "Membership payments are currently unavailable.");
  }
  return {keyId, secret, testMode};
}

function signatureMatches(secret, value, signature) {
  if (typeof signature !== "string" || !/^[a-f0-9]{64}$/i.test(signature)) return false;
  const expected = createHmac("sha256", secret).update(value).digest();
  return timingSafeEqual(expected, Buffer.from(signature, "hex"));
}

async function razorpay({keyId, secret}, path, body) {
  try {
    const response = await fetch(`https://api.razorpay.com/v1/${path}`, {
      method: body ? "POST" : "GET",
      headers: {
        Authorization: `Basic ${Buffer.from(`${keyId}:${secret}`).toString("base64")}`,
        "Content-Type": "application/json",
      },
      body: body ? JSON.stringify(body) : undefined,
      signal: AbortSignal.timeout(10000),
    });
    if (!response.ok) throw new Error("Razorpay rejected the request");
    return await response.json();
  } catch {
    throw new HttpsError("unavailable", "Could not complete the payment request. Try again.");
  }
}

function viewCheckout(checkout, keyId) {
  return {
    checkoutId: checkout.id,
    orderId: checkout.orderId ?? null,
    membershipId: checkout.membershipId ?? null,
    status: checkout.status,
    amountPaise: checkout.amountPaise,
    refundedAmountPaise: checkout.refundedAmountPaise ?? 0,
    currency,
    keyId,
    businessName: checkout.businessName,
    plan: checkout.plan,
    testMode: checkout.testMode !== false,
    supportsDirectUpi: directUpiEnabled(),
    bill: checkout.bill ?? null,
    ...(checkout.rewardProgress ? {rewardProgress: checkout.rewardProgress} : {}),
  };
}

function paymentCollection(db) {
  return db.collection(collections.customerMembershipPayments);
}

async function billContext(reader, db, uid, membershipId) {
  const membershipRef = db.collection(collections.customerMemberships).doc(membershipId);
  const [snapshot] = await reader.getAll(membershipRef);
  const membership = snapshot.data();
  if (!membership || membership.customerId !== uid) {
    throw new HttpsError("not-found", "Membership not found.");
  }
  if (membership.testMode !== false || membership.status !== "active" ||
      !(membership.expiryDate?.toMillis() > Date.now()) ||
      !Number.isFinite(membership.currentDiscount) ||
      membership.currentDiscount < 0 || membership.currentDiscount > 100 || !membership.plan) {
    throw new HttpsError("failed-precondition", "An active paid membership is required.");
  }
  const businessRef = db.collection(collections.businesses).doc(membership.businessId);
  const [business, bank] = await reader.getAll(businessRef, paymentVerificationRef(businessRef));
  if (!isCustomerBusiness(business.data()) || !hasVerifiedBankAccount(business.data(), bank.data())) {
    throw new HttpsError("failed-precondition", "This business cannot accept bill payments.");
  }
  return {membership, businessRef, business: business.data(), businessName: business.get("name") || membership.businessName};
}

async function quoteBill(request) {
  const db = getFirestore();
  const uid = await customerUid(db, request);
  const membershipId = identifier(request.data?.membershipId);
  const {membership: savedMembership} = await billContext(db, db, uid, membershipId);
  const membership = await currentBillMembership(db, db, membershipId, savedMembership);
  return quoteForMembership(request.data?.amountPaise, membership);
}

function quoteForMembership(amount, membership) {
  const now = Date.now();
  const discount = membership.plan.rewardTerms ? rewardDiscountAt(membership, now) :
    billDiscountAt(membership, now);
  return calculateBill(amount, discount, membership.plan);
}

async function prepareDirectBill(request) {
  await customerUid(getFirestore(), request);
  throw new HttpsError("failed-precondition", "Update Subberry to pay your bill.");
}

function billCheckoutId(uid, membershipId, attempt) {
  if (typeof attempt !== "string" || !/^[a-f0-9]{32}$/.test(attempt)) {
    throw new HttpsError("invalid-argument", "Invalid bill payment attempt.");
  }
  return createHash("sha256").update(JSON.stringify([uid, membershipId, attempt])).digest("hex").slice(0, 28);
}

async function prepareBill(request, measure) {
  const db = getFirestore();
  const uid = await measure("firestoreCustomer", () => customerUid(db, request));
  const membershipId = identifier(request.data?.membershipId);
  const id = billCheckoutId(uid, membershipId, request.data?.attemptId);
  const config = credentials();
  if (config.testMode) throw new HttpsError("failed-precondition", "Live bill payments are unavailable.");
  requireLiveCheckoutClient(config, request.data);
  const ref = paymentCollection(db).doc(id);
  const data = await measure("firestoreReserveBill", () => db.runTransaction(async (transaction) => {
    const existing = (await transaction.get(ref)).data();
    if (existing) {
      if (existing.abandonedAt) throw new HttpsError("failed-precondition", "This bill checkout was closed. Start a new bill.");
      if (existing.providerKeyId !== config.keyId || existing.bill.amountPaise !== request.data?.amountPaise) {
        throw new HttpsError("failed-precondition", "Reopen bill payment to start a new checkout.");
      }
      return existing;
    }
    const {membership: savedMembership, businessName} = await billContext(transaction, db, uid, membershipId);
    const membership = await currentBillMembership(transaction, db, membershipId, savedMembership);
    const bill = quoteForMembership(request.data?.amountPaise, membership);
    if (bill.payablePaise < 100) {
      throw new HttpsError("failed-precondition", "The amount payable must be at least ₹1.");
    }
    const checkout = {
      id, membershipId, customerId: uid, businessId: membership.businessId,
      businessName, planId: membership.plan.id, plan: membership.plan, bill,
      amountPaise: bill.payablePaise, currency, provider: "razorpay",
      providerKeyId: config.keyId, testMode: false, status: "creating",
    };
    transaction.create(ref, {...checkout, createdAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp()});
    return checkout;
  }));
  return viewCheckout(await prepareOrder(db, config, ref, data, measure), config.keyId);
}

function requireAvailableMembership(business, bank, plan, planId) {
  if (!isCustomerBusiness(business) || !hasVerifiedBankAccount(business, bank) || plan?.id !== planId) {
    throw new HttpsError("failed-precondition", "This membership is no longer available.");
  }
}

async function reserveCheckout(db, {uid, businessId, planId, keyId, testMode, replace}) {
  const businessRef = db.collection(collections.businesses).doc(businessId);
  const keyRef = membershipKeyRef(db, uid, businessId, planId, testMode);
  const newCheckout = paymentCollection(db).doc();
  return db.runTransaction(async (transaction) => {
    const [key, business, bank] = await transaction.getAll(
      keyRef, businessRef, paymentVerificationRef(businessRef),
    );
    const now = Timestamp.now();
    if (key.get("membershipId") && key.get("expiryDate")?.toMillis() > now.toMillis()) {
      const member = await transaction.get(
        db.collection(collections.customerMemberships).doc(key.get("membershipId")),
      );
      if (member.get("status") === "active" && (member.get("testMode") === true) === testMode) {
        return {
          data: {
            id: key.get("checkoutId") ?? null,
            status: "succeeded", membershipId: member.id,
            businessName: member.get("businessName"), plan: member.get("plan"),
            amountPaise: member.get("plan").pricePaise, testMode,
          },
        };
      }
    }

    const businessData = business.data();
    const previousId = key.get("checkoutId");
    const [plans, previous] = await Promise.all([
      transaction.get(enabledPlans(businessRef)),
      previousId ? transaction.get(paymentCollection(db).doc(previousId)) : null,
    ]);
    const plan = availablePlan(plans);
    requireAvailableMembership(businessData, bank.data(), plan, planId);
    if (previous) {
      const data = previous.data();
      if (data && data.status !== "succeeded" && !data.abandonedAt) {
        if (data.providerKeyId !== keyId) {
          throw new HttpsError("failed-precondition", "This checkout is no longer available. Contact Subberry support if you were charged.");
        }
        const safeToReplace = !data.orderId || unopenedOrder(data) ||
          (replace?.id === data.id && previous.updateTime.isEqual(replace.updateTime));
        if (data.amountPaise === membershipFeePaise || !safeToReplace) {
          return {ref: previous.ref, data};
        }
        transaction.update(previous.ref, {status: "cancelled", abandonedAt: now, updatedAt: now});
      }
    }

    const expiry = membershipExpiry(now.toDate(), plan.validity);
    if (!Number.isFinite(expiry.getTime()) || expiry.getUTCFullYear() > 9999) {
      throw new HttpsError("failed-precondition", "This membership does not have a valid duration.");
    }
    const profile = publicBusiness(businessId, businessData);
    const data = {
      id: newCheckout.id, customerId: uid, businessId, planId, plan,
      businessName: profile.name, businessLogo: profile.logo,
      amountPaise: membershipFeePaise, currency, provider: "razorpay",
      providerKeyId: keyId, testMode, status: "creating",
    };
    transaction.create(newCheckout, {...data, createdAt: now, updatedAt: now});
    transaction.set(keyRef, {checkoutId: newCheckout.id}, {merge: true});
    return {ref: newCheckout, data};
  });
}

async function ensureOrder(db, config, ref, data, measure) {
  if (data.orderId) return data;
  if (data.abandonedAt) throw new HttpsError("failed-precondition", "This checkout was closed.");
  const receipt = `subberry_${data.id}`;
  let order;
  try {
    order = await measure("razorpayCreateOrder", () => razorpay(config, "orders", {
      amount: data.amountPaise, currency, receipt, partial_payment: false,
    }));
  } catch (error) {
    // Recover the same order if Razorpay accepted a previous request before its response was lost.
    const orders = await measure("razorpayFindOrder", () =>
      razorpay(config, `orders?receipt=${encodeURIComponent(receipt)}&count=10`));
    order = orders.items?.find((item) => item.receipt === receipt);
    if (!order) throw error;
  }
  if (order.receipt !== receipt || order.amount !== data.amountPaise || order.currency !== currency ||
      !/^order_[a-zA-Z0-9]+$/.test(order.id)) {
    throw new HttpsError("unavailable", "Could not start checkout. Try again.");
  }
  return measure("firestoreSaveOrder", () => db.runTransaction(async (transaction) => {
    const current = (await transaction.get(ref)).data();
    if (current.orderId) return current;
    const now = Timestamp.now();
    const update = {orderId: order.id, status: current.abandonedAt ? "cancelled" : "ready", orderReadyAt: now, updatedAt: now};
    transaction.update(ref, update);
    return {...current, ...update};
  }));
}

function unopenedOrder(checkout) {
  return checkout.status === "ready" && checkout.orderReadyAt && !checkout.openedAt && !checkout.paymentId;
}

async function prepareOrder(db, config, ref, data, measure = (_, action) => action()) {
  if (data.status === "succeeded") return data;
  const checkout = await ensureOrder(db, config, ref, data, measure);
  if (checkout.abandonedAt) throw new HttpsError("failed-precondition", "This checkout was closed.");
  return unopenedOrder(checkout) ? checkout : reconcile(db, config, ref, checkout);
}

function matchingPayment(checkout, payment) {
  return payment?.order_id === checkout.orderId && payment.amount === checkout.amountPaise &&
    payment.currency === currency && /^pay_[a-zA-Z0-9]+$/.test(payment.id);
}

function isCaptured(payment) {
  return ["captured", "refunded"].includes(payment.status) && payment.captured === true;
}

async function captureAuthorizedPayment(config, checkout, payment) {
  const path = `payments/${payment.id}`;
  let result;
  try {
    result = await razorpay(config, `${path}/capture`, {amount: checkout.amountPaise, currency});
  } catch {
    // Auto-capture or another verification request may have completed first.
    result = await razorpay(config, path);
  }
  if (result.id !== payment.id || !matchingPayment(checkout, result)) {
    throw new HttpsError("unavailable", "Could not verify the payment. Check its status again.");
  }
  return result;
}

async function reconcile(db, config, ref, checkout, callback = {}) {
  if (checkout.status === "succeeded") return checkout;

  if (callback.paymentId || callback.signature) {
    if (callback.orderId !== checkout.orderId || !/^pay_[a-zA-Z0-9]+$/.test(callback.paymentId ?? "") ||
        !signatureMatches(config.secret, `${checkout.orderId}|${callback.paymentId}`, callback.signature)) {
      throw new HttpsError("permission-denied", "The payment response could not be verified.");
    }
  }

  const payments = await orderPayments(config, checkout);
  return reconcileOrderPayments(db, config, ref, checkout, payments, callback);
}

async function reconcileOrderPayments(db, config, ref, checkout, payments, callback = {}) {
  const authorizedIndex = payments.findIndex((payment) => payment.status === "authorized");
  if (checkout.testMode === false && !checkout.abandonedAt && authorizedIndex >= 0 && !payments.some(isCaptured)) {
    payments[authorizedIndex] = await captureAuthorizedPayment(config, checkout, payments[authorizedIndex]);
  }
  const captured = payments.find(isCaptured);
  const refunds = captured?.amount_refunded > 0 ? await processedRefunds(config, captured.id) : [];
  const pending = payments.find((payment) => ["created", "authorized"].includes(payment.status));
  const failed = payments.find((payment) => ["failed", "refunded"].includes(payment.status));
  const payment = captured ?? pending ?? failed;
  const testMode = checkout.testMode !== false;
  const keyRef = membershipKeyRef(db, checkout.customerId, checkout.businessId, checkout.planId, testMode);
  const membershipRef = db.collection(collections.customerMemberships).doc(ref.id);
  return db.runTransaction(async (transaction) => {
    const current = (await transaction.get(ref)).data();
    if (current.status === "succeeded") return current;
    const now = Timestamp.now();
    const upiAttempt = current.upiAttempt;
    const upiInProgress = upiAttemptInProgress(upiAttempt, payments, now.toMillis());
    const explicitlyCancelled = payments.some((item) => item.error_reason === "payment_cancelled") &&
      payments.every(stoppedBeforeAuthorization);
    const status = captured ? "succeeded" :
      pending || upiInProgress ? "pending" :
      explicitlyCancelled ? "cancelled" :
      failed ? "failed" :
      callback.outcome === "cancelled" ? "cancelled" :
      callback.outcome === "failed" ? "failed" :
      callback.paymentId ? "pending" :
      ["cancelled", "failed"].includes(current.status) ? current.status : "ready";
    const refundedAmountPaise = Math.min(current.amountPaise, refunds.reduce((total, refund) => total + refund.amountPaise, 0));
    let membershipId = current.bill ? current.membershipId : null;
    if (captured && !current.bill && refundedAmountPaise < current.amountPaise) {
      const key = await transaction.get(keyRef);
      const existingId = key.get("membershipId");
      const previous = existingId ? (await transaction.get(membershipRef.parent.doc(existingId))).data() : null;
      const previousEnd = (previous?.expiryDate ?? key.get("expiryDate"))?.toMillis();
      if (previous && (previous.testMode === true) === testMode && previousEnd > now.toMillis()) {
        if (previous.status === "active") {
          membershipId = existingId;
        }
      }
      if (!membershipId) {
        membershipId = membershipRef.id;
        createMembership(transaction, db, {
          membershipRef, keyRef, uid: checkout.customerId, businessId: checkout.businessId,
          businessName: checkout.businessName, businessLogo: checkout.businessLogo, plan: checkout.plan,
          payment: {...captured, amount_refunded: refundedAmountPaise}, now, testMode,
          isRenewal: previous?.testMode === testMode && ["active", "expired"].includes(previous.status) &&
            previousEnd <= now.toMillis(),
        });
      }
    }
    const update = {
      status: current.abandonedAt && !captured ? "cancelled" : status,
      membershipId, updatedAt: now,
      ...(payment ? {paymentId: payment.id, paymentMethod: payment.method ?? null} : {}),
      ...(captured ? {verifiedAt: now, paidAt: providerTime(captured, now), refundedAmountPaise} : {}),
      ...(refundedAmountPaise ? {refunds, refundedAt: refunds.at(-1).createdAt} : {}),
      ...(["cancelled", "failed"].includes(callback.outcome) ||
        (explicitlyCancelled && status === "cancelled") ||
        (upiAttempt && ["ready", "failed", "cancelled"].includes(status)) ? {closedAt: now} : {}),
    };
    const confirmed = {...current, ...update};
    if (captured && confirmed.bill) {
      const progress = await recordBill(transaction, db, confirmed);
      if (progress) confirmed.rewardProgress = update.rewardProgress = progress;
    } else if (captured && !testMode) {
      transaction.set(checkoutReceiptRef(db, ref.id), transactionRecord(confirmed));
    }
    transaction.update(ref, update);
    return confirmed;
  });
}

async function orderPayments(config, checkout) {
  const response = await razorpay(config, `orders/${checkout.orderId}/payments`);
  if (!Array.isArray(response.items) || response.items.some((payment) => !matchingPayment(checkout, payment))) {
    throw new HttpsError("unavailable", "Could not verify the payment. Check its status again.");
  }
  return response.items;
}

function providerTime(payment, fallback) {
  return Number.isSafeInteger(payment.created_at) && payment.created_at > 0 &&
    payment.created_at * 1000 <= fallback.toMillis() ? Timestamp.fromMillis(payment.created_at * 1000) : fallback;
}

async function recordBill(transaction, db, checkout) {
  const summary = await readBillSummary(transaction, db, checkout);
  if (summary) transaction.update(summary.member, summary.totals);
  const progress = summary?.progress ?? null;
  transaction.set(checkoutReceiptRef(db, checkout.id), transactionRecord({...checkout, rewardProgress: progress}));
  return progress;
}

async function prepare(request, measure) {
  const db = getFirestore();
  const uid = await measure("firestoreCustomer", () => customerUid(db, request));
  const businessId = identifier(request.data?.businessId);
  const planId = identifier(request.data?.planId);
  const config = credentials();
  requireLiveCheckoutClient(config, request.data);
  const reservation = {
    uid, businessId, planId, keyId: config.keyId, testMode: config.testMode,
  };
  let {ref, data} = await measure("firestoreReserveMembership", () => reserveCheckout(db, reservation));
  if (ref && data.amountPaise !== membershipFeePaise) {
    // A payment already in flight at the old price must settle before a new order can be opened.
    const previous = await reconcile(db, config, ref, data);
    if (previous.status === "succeeded") return viewCheckout(previous, config.keyId);
    const snapshot = await ref.get();
    const current = snapshot.data();
    if (current.status === "succeeded") return viewCheckout(current, config.keyId);
    if (!current.abandonedAt && (!canAbandonBill(current, []) ||
        !canAbandonBill(current, await orderPayments(config, current)))) {
      return viewCheckout({...current, status: "pending"}, config.keyId);
    }
    ({ref, data} = await reserveCheckout(db, {...reservation, replace: snapshot}));
    if (ref && data.amountPaise !== membershipFeePaise) {
      return viewCheckout({...data, status: "pending"}, config.keyId);
    }
  }
  if (!ref) return viewCheckout(data, config.keyId);
  return viewCheckout(await prepareOrder(db, config, ref, data, measure), config.keyId);
}

async function verify(request) {
  const db = getFirestore();
  const uid = await customerUid(db, request);
  const id = identifier(request.data?.checkoutId);
  const ref = paymentCollection(db).doc(id);
  const checkout = (await ref.get()).data();
  if (!checkout?.orderId || checkout.customerId !== uid) {
    throw new HttpsError("not-found", "Checkout not found.");
  }
  const config = credentials();
  if (checkout.providerKeyId !== config.keyId) {
    throw new HttpsError("failed-precondition", "This checkout is no longer available. Contact Subberry support if you were charged.");
  }
  const {orderId, paymentId, signature, outcome, starting, upi} = request.data;
  const upiContact = upi == null ? null : validateUpiContact(upi, starting);
  if (upiContact && !directUpiEnabled()) {
    throw new HttpsError("failed-precondition", "Reopen checkout to continue with UPI.");
  }
  if (upiContact && (orderId || paymentId || signature || outcome)) {
    throw new HttpsError("invalid-argument", "Start UPI without a payment response.");
  }
  if (starting === true) requireLiveCheckoutClient(config, request.data);
  const firstOpen = starting === true && !orderId && !paymentId && !signature && !outcome && unopenedOrder(checkout);
  const confirmed = firstOpen ? checkout : await reconcile(db, config, ref, checkout, {
    orderId, paymentId, signature, outcome,
  });
  if (starting === true && ["ready", "failed", "cancelled"].includes(confirmed.status)) {
    if (confirmed.abandonedAt) throw new HttpsError("failed-precondition", "This checkout was closed.");
    if (confirmed.bill) {
      await billContext(db, db, uid, confirmed.membershipId);
    } else {
      if (confirmed.amountPaise !== membershipFeePaise) {
        throw new HttpsError("failed-precondition", "Reopen membership checkout to get the current price.");
      }
      const businessRef = db.collection(collections.businesses).doc(confirmed.businessId);
      const [business, bank, plans] = await Promise.all([
        businessRef.get(), paymentVerificationRef(businessRef).get(), enabledPlans(businessRef).get(),
      ]);
      requireAvailableMembership(business.data(), bank.data(), availablePlan(plans), confirmed.planId);
    }
    const {checkout: opened, started} = await markOpened(db, ref, confirmed, upiContact != null);
    if (upiContact && started) {
      return initiateUpi(db, config, ref, opened, upiContact, request.rawRequest);
    }
    return viewCheckout(opened, config.keyId);
  }
  return viewCheckout(confirmed, config.keyId);
}

function validateUpiContact(upi, starting) {
  const {email, contact} = upi;
  if (starting !== true || typeof email !== "string" || email.length > 254 ||
      !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ||
      typeof contact !== "string" || !/^(?:\+91)?[6-9]\d{9}$/.test(contact)) {
    throw new HttpsError("invalid-argument", "Enter a valid email address and mobile number to pay by UPI.");
  }
  return {email, contact};
}

function upiPaymentLink(result) {
  const link = Array.isArray(result?.next) && result.next.find((step) => step?.action === "intent")?.url;
  const parsed = typeof link === "string" && link.length <= 4096 ? URL.parse(link) : null;
  if (!/^pay_[a-zA-Z0-9]+$/.test(result?.razorpay_payment_id ?? "") ||
      parsed?.protocol !== "upi:" || parsed.hostname !== "pay" || parsed.port ||
      parsed.username || parsed.password || parsed.hash || parsed.pathname ||
      !parsed.searchParams.get("pa") || !parsed.searchParams.get("tr")) {
    throw new HttpsError("unavailable", "Could not open UPI. Check payment status before trying again.");
  }
  return link;
}

async function initiateUpi(db, config, ref, checkout, contact, request) {
  const result = await razorpay(config, "payments/create/upi", {
    ...contact, order_id: checkout.orderId, amount: checkout.amountPaise, currency,
    method: "upi", upi: {flow: "intent", expiry_time: upiExpiryMinutes},
    description: checkout.bill ? "Subberry bill payment" : "Subberry membership",
    ip: request?.ip, referer: request?.get("referer"), user_agent: request?.get("user-agent"),
  });
  const intentUrl = upiPaymentLink(result);
  const {current, handoff} = await db.runTransaction(async (transaction) => {
    const current = (await transaction.get(ref)).data();
    const handoff = current.status === "pending" &&
      current.upiAttempt?.expiresAt.isEqual(checkout.upiAttempt.expiresAt) &&
      current.upiAttempt.expiresAt.toMillis() > Date.now();
    if (handoff) {
      transaction.update(ref, {"upiAttempt.paymentId": result.razorpay_payment_id});
    }
    return {current, handoff};
  });
  return {
    ...viewCheckout(current, config.keyId),
    ...(!config.testMode && handoff ? {upiIntentUrl: intentUrl} : {}),
  };
}

async function markOpened(db, ref, confirmed, directUpi) {
  return db.runTransaction(async (transaction) => {
    const current = (await transaction.get(ref)).data();
    if (current.abandonedAt) throw new HttpsError("failed-precondition", "This checkout was closed.");
    if (current.status === "succeeded" || current.status === "pending") return {checkout: current, started: false};
    if (!current.updatedAt?.isEqual(confirmed.updatedAt)) {
      throw new HttpsError("aborted", "The checkout changed. Check payment status before trying again.");
    }
    const now = Timestamp.now();
    const upiAttempt = directUpi ? {
      expiresAt: Timestamp.fromMillis(now.toMillis() + upiExpiryMinutes * 60000 + 15000),
    } : null;
    const update = {
      openedAt: now, closedAt: null, updatedAt: now, upiAttempt,
      ...(directUpi ? {status: "pending"} : {}),
    };
    transaction.update(ref, update);
    return {checkout: {...current, ...update}, started: true};
  });
}

function canAbandonBill(checkout, payments) {
  if (checkout.status === "succeeded" || checkout.status === "pending" ||
      (checkout.openedAt && !checkout.closedAt)) return false;

  return payments.every(paymentStopped);
}

function upiAttemptInProgress(attempt, payments, now) {
  return attempt?.expiresAt.toMillis() > now &&
    !payments.some((payment) => payment.id === attempt.paymentId && payment.status === "failed");
}

function paymentStopped(payment) {
  return stoppedBeforeAuthorization(payment) || expiredUpiAuthentication(payment);
}

function stoppedBeforeAuthorization(payment) {
  // A timeout or generic bank failure can still be authorised later.
  return payment.status === "failed" && payment.captured === false &&
    (payment.error_step === "payment_initiation" ||
      payment.error_reason === "payment_cancelled");
}

function expiredUpiAuthentication(payment) {
  // Razorpay uses payment_timed_out for both customer and bank timeouts.
  // Only close a finished SDK session that timed out at customer authentication
  // with no evidence of a bank transaction.
  return payment.method === "upi" && payment.status === "failed" &&
    payment.captured === false && payment.error_reason === "payment_timed_out" &&
    payment.error_source === "customer" && payment.error_step === "payment_authentication" &&
    Object.values(payment.acquirer_data ?? {}).every((reference) => reference == null || reference === "");
}

async function abandonBill(request) {
  const db = getFirestore();
  const uid = await customerUid(db, request);
  const membershipId = identifier(request.data?.membershipId);
  const id = billCheckoutId(uid, membershipId, request.data?.attemptId);
  const ref = paymentCollection(db).doc(id);
  return abandonBillCheckout(db, credentials(), ref, uid, membershipId);
}

async function abandonBillCheckout(db, config, ref, uid, membershipId) {
  const snapshot = await ref.get();
  const checkout = snapshot.data();
  if (checkout?.abandonedAt) return {abandoned: true};
  let recoveredClosedAt;
  if (checkout) {
    if (!checkout.bill || checkout.customerId !== uid || checkout.membershipId !== membershipId ||
        checkout.providerKeyId !== config.keyId) {
      throw new HttpsError("failed-precondition", "This checkout could not be closed. Check payment status first.");
    }
    const paidMessage = "This bill already has a verified payment. Reopen it at the original amount to see the receipt.";
    if (checkout.status === "succeeded") throw new HttpsError("failed-precondition", paidMessage);
    const payments = checkout.orderId && !unopenedOrder(checkout) ? await orderPayments(config, checkout) : [];
    if (payments.some(isCaptured)) {
      await reconcileOrderPayments(db, config, ref, checkout, payments);
      throw new HttpsError("failed-precondition", paidMessage);
    }
    // A failed attempt from an earlier opening cannot settle the current SDK session.
    if (checkout.openedAt && !checkout.closedAt &&
      payments.some((payment) => Number.isSafeInteger(payment.created_at) &&
        payment.created_at * 1000 > checkout.openedAt.toMillis()) &&
      !upiAttemptInProgress(checkout.upiAttempt, payments, Date.now())) {
      recoveredClosedAt = Timestamp.now();
    }
    const checked = recoveredClosedAt ? {...checkout, closedAt: recoveredClosedAt} : checkout;
    if (!canAbandonBill(checked, payments)) {
      throw new HttpsError("failed-precondition", "This checkout may have a payment. Check its status before starting a new bill.");
    }
  }
  return db.runTransaction(async (transaction) => {
    const current = await transaction.get(ref);
    if (current.get("abandonedAt")) return {abandoned: true};
    if (current.exists !== snapshot.exists || (current.exists && !current.updateTime.isEqual(snapshot.updateTime))) {
      throw new HttpsError("aborted", "The checkout changed. Check payment status and try again.");
    }
    const now = Timestamp.now();
    transaction.set(ref, {
      id: ref.id, customerId: uid, membershipId, status: "cancelled", abandonedAt: now, updatedAt: now,
      ...(recoveredClosedAt ? {closedAt: recoveredClosedAt} : {}),
    }, {merge: true});
    return {abandoned: true};
  });
}

async function applyRefund(db, config, ref, checkout, paymentId) {
  const payment = await razorpay(config, `payments/${paymentId}`);
  if (payment.id !== paymentId || !matchingPayment(checkout, payment)) {
    throw new HttpsError("unavailable", "Could not verify the refund. Check its status again.");
  }
  if (!isCaptured(payment) || !Number.isSafeInteger(payment.amount_refunded) || payment.amount_refunded <= 0) return;
  const refunds = await processedRefunds(config, paymentId);
  const refundedAmountPaise = Math.min(checkout.amountPaise,
    refunds.reduce((total, refund) => total + refund.amountPaise, 0));
  if (!refundedAmountPaise) return;
  if (checkout.status !== "succeeded") await reconcile(db, config, ref, checkout);
  await db.runTransaction(async (transaction) => {
    const current = (await transaction.get(ref)).data();
    if (current.paymentId !== paymentId || current.status !== "succeeded") return;
    const knownRefunded = current.refundedAmountPaise ?? 0;
    if (refundedAmountPaise < knownRefunded ||
        (refundedAmountPaise === knownRefunded && isDeepStrictEqual(refunds, current.refunds))) return;
    const now = Timestamp.now();
    const update = {refundedAmountPaise, refunds, refundedAt: refunds.at(-1).createdAt, updatedAt: now};
    if (current.bill) {
      update.rewardProgress = await recordBill(transaction, db, {...current, ...update});
    } else {
      if (current.membershipId) {
        const member = db.collection(collections.customerMemberships).doc(current.membershipId);
        const existing = await transaction.get(member);
        if (existing.get("razorpayPaymentId") === paymentId) {
          transaction.update(member, {
            refundedAmountPaise,
            ...(refundedAmountPaise === current.amountPaise ? {status: "refunded", cancelledAt: update.refundedAt} : {}),
          });
        }
      }
      if (current.testMode === false) {
        transaction.set(checkoutReceiptRef(db, ref.id), transactionRecord({...current, ...update}));
      }
    }
    transaction.update(ref, update);
  });
}

async function processedRefunds(config, paymentId) {
  const refunds = new Map();
  const now = Timestamp.now();
  const pageSize = 100;
  for (let offset = 0; ; offset += pageSize) {
    const page = await razorpay(config, `payments/${paymentId}/refunds?count=${pageSize}&skip=${offset}`);
    if (!Array.isArray(page.items)) throw new HttpsError("unavailable", "Could not verify the refund history.");
    for (const refund of page.items) {
      if (refund.status !== "processed") continue;
      if (!/^rfnd_[a-zA-Z0-9]+$/.test(refund.id) || refund.payment_id !== paymentId ||
          refund.currency !== currency || !Number.isSafeInteger(refund.amount) || refund.amount <= 0) {
        throw new HttpsError("unavailable", "Could not verify the refund. Check its status again.");
      }
      refunds.set(refund.id, {id: refund.id, amountPaise: refund.amount, status: "processed", createdAt: providerTime(refund, now)});
    }
    if (page.items.length < pageSize) break;
  }
  return [...refunds.values()].sort((a, b) => a.createdAt.toMillis() - b.createdAt.toMillis() || a.id.localeCompare(b.id));
}

async function webhook(request, response) {
  if (request.method !== "POST") return response.sendStatus(405);
  const secret = webhookSecret.value();
  if (!secret) return response.sendStatus(503);
  if (!Buffer.isBuffer(request.rawBody) ||
      !signatureMatches(secret, request.rawBody, request.get("x-razorpay-signature"))) {
    return response.sendStatus(401);
  }

  const {event, payload} = request.body ?? {};
  if (!["payment.captured", "payment.failed", "payment.authorized", "refund.processed"].includes(event)) {
    return response.sendStatus(204);
  }
  const orderId = payload?.payment?.entity?.order_id;
  const refundPaymentId = event === "refund.processed" ? payload?.refund?.entity?.payment_id : null;
  const hasOrder = /^order_[a-zA-Z0-9]+$/.test(orderId ?? "");
  const hasRefund = /^pay_[a-zA-Z0-9]+$/.test(refundPaymentId ?? "");
  if (!hasOrder && !hasRefund) return response.sendStatus(204);
  try {
    const db = getFirestore();
    const config = credentials();
    const matches = await paymentCollection(db)
      .where(hasOrder ? "orderId" : "paymentId", "==", hasOrder ? orderId : refundPaymentId).limit(1).get();
    const record = matches.docs[0];
    if (record?.get("providerKeyId") === config.keyId) {
      if (hasRefund) await applyRefund(db, config, record.ref, record.data(), refundPaymentId);
      else await reconcile(db, config, record.ref, record.data());
    }
    return response.sendStatus(204);
  } catch {
    return response.sendStatus(503);
  }
}

const callable = (name, handler, functionOptions = options) =>
  onCall(functionOptions, traceWorkflow("customer_checkout", name, handler));

module.exports = {
  prepareCustomerMembershipCheckout: callable("prepareMembership", prepare),
  quoteCustomerBill: callable("quoteBill", quoteBill, {region: options.region, minInstances: 1}),
  prepareDirectCustomerBillPayment: callable("prepareDirectBill", prepareDirectBill, {region: options.region}),
  prepareCustomerBillCheckout: callable("prepareBill", prepareBill, {...options, minInstances: 1}),
  abandonCustomerBillCheckout: callable("abandonBill", abandonBill),
  verifyCustomerMembershipCheckout: callable("verifyCheckout", verify),
  razorpayMembershipWebhook: onRequest({...options, secrets: [apiSecret, webhookSecret]}, webhook),
  signatureMatches, reconcile, requireLiveCheckoutClient, billContext, applyRefund, upiPaymentLink, canAbandonBill,
  reserveCheckout, abandonBillCheckout,
};
