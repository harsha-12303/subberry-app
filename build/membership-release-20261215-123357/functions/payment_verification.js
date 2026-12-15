const {randomUUID} = require("node:crypto");
const {getAuth} = require("firebase-admin/auth");
const {FieldValue} = require("firebase-admin/firestore");
const {getFirestore} = require("./firestore_database");

const {HttpsError, onCall} = require("firebase-functions/v2/https");
const {collections, documents} = require("./firestore_paths");
const {businessReviewStatus, hasPreviousBankApproval} = require("./business_onboarding");
const {hasVerifiedBankAccount, identifier, paymentVerificationRef} = require("./customer_memberships");
const {recordVerificationNotice} = require("./verification_notices");

const options = {region: "asia-south1"};
const provider = "manual";
const text = (value) => typeof value === "string" ? value.trim() : "";

function parseBankAccount(data) {
  const optionalFields = ["accountHolderName", "bankName", "accountNumber", "confirmAccountNumber", "ifsc"];
  if (optionalFields.some((field) => data?.[field] != null && typeof data[field] !== "string")) {
    throw new HttpsError("invalid-argument", "Enter bank details as text.");
  }
  const accountNumber = text(data?.accountNumber);
  const confirmation = text(data?.confirmAccountNumber);
  const ifsc = text(data?.ifsc).toUpperCase();
  const upiId = text(data?.upiId);
  const accountHolderName = text(data?.accountHolderName).replace(/\s+/g, " ");
  const bankName = text(data?.bankName).replace(/\s+/g, " ");
  if (accountNumber && !/^\d{5,35}$/.test(accountNumber)) {
    throw new HttpsError("invalid-argument", "Enter a valid bank account number.");
  }
  if (confirmation && accountNumber !== confirmation) {
    throw new HttpsError("invalid-argument", "The account numbers do not match.");
  }
  if (ifsc && !/^[A-Z]{4}0[A-Z0-9]{6}$/.test(ifsc)) {
    throw new HttpsError("invalid-argument", "Enter a valid 11-character IFSC code.");
  }
  if (!/^[a-z0-9._-]+@[a-z0-9.-]+$/i.test(upiId)) {
    throw new HttpsError("invalid-argument", "Enter a valid UPI ID.");
  }
  for (const [value, label] of [[accountHolderName, "account holder name"], [bankName, "bank name"]]) {
    if (value && (value.length > 100 || !/\p{L}/u.test(value) ||
        !/^[\p{L}\p{M}\p{N} .,'\u2019&()/-]+$/u.test(value))) {
      throw new HttpsError("invalid-argument", "Enter a valid " + label + ".");
    }
  }
  return {accountNumber, ifsc, accountHolderName, bankName, upiId};
}

function maskedBankAccount(account) {
  return {
    bankName: account.bankName,
    accountHolderName: account.accountHolderName,
    accountNumberLast4: account.accountNumber.slice(-4),
    ifsc: account.ifsc,
    ...(account.upiId ? {upiId: account.upiId} : {}),
  };
}

function approvedAccountSummary(business, saved, revision = business.get("registrationRevision") ?? null) {
  const summary = saved.data();
  if (!summary || summary.ownerUid !== business.get("ownerUid") ||
      summary.registrationRevision !== revision) return null;
  return {
    bankName: summary.bankName,
    accountHolderName: summary.accountHolderName,
    accountNumberLast4: summary.accountNumberLast4,
    ifsc: summary.ifsc,
    ...(summary.upiId ? {upiId: summary.upiId} : {}),
  };
}

function requireOwnerApproval(business, assignment, uid, id, {allowPreviousApproval = false} = {}) {
  if (business?.ownerUid !== uid || assignment?.businessId !== id ||
      assignment.businessRole !== "owner" || (assignment.userId != null && assignment.userId !== uid)) {
    throw new HttpsError("permission-denied", "Only the business owner can submit its bank account.");
  }
  if (!allowPreviousApproval && businessReviewStatus(business) !== "approved") {
    throw new HttpsError("failed-precondition", "Your business application must be approved before you can submit bank details.");
  }
  return business.registrationRevision ?? null;
}

async function requireSuperAdmin(request) {
  const uid = request.auth?.uid;
  const token = request.auth?.token;
  if (!uid || token?.firebase?.sign_in_provider === "anonymous" ||
      token?.role !== "Super Admin" || token.isActive !== true) {
    throw new HttpsError("permission-denied", "Only active Super Admins can review bank accounts.");
  }
  const admin = await getAuth().getUser(uid);
  if (admin.disabled || admin.customClaims?.role !== "Super Admin" ||
      admin.customClaims.isActive !== true) {
    throw new HttpsError("permission-denied", "Only active Super Admins can review bank accounts.");
  }
  return uid;
}

function references(db, id) {
  const businessRef = db.collection(collections.businesses).doc(id);
  return {
    businessRef,
    statusRef: paymentVerificationRef(businessRef),
    summaryRef: businessRef.collection(collections.businessVerification).doc(documents.bankAccountSummary),
    requestRef: db.collection(collections.bankVerificationRequests).doc(id),
  };
}

function requestIsCurrent(bankRequest, business) {
  return business != null && business.ownerUid === bankRequest.ownerUid &&
    businessReviewStatus(business) === "approved" &&
    (business.registrationRevision ?? null) === bankRequest.registrationRevision;
}

function saveStatus(transaction, refs, registrationRevision, status, message = "") {
  transaction.set(refs.statusRef, {
    provider, status, message, registrationRevision, updatedAt: FieldValue.serverTimestamp(),
    ...(status === "verified" ? {accountSummaryAvailable: true} : {}),
  });
  recordVerificationNotice(transaction, refs.businessRef, "payment", status, message);
}

function requireOwnerSignIn(request) {
  const uid = request.auth?.uid;
  if (!uid || request.auth.token?.firebase?.sign_in_provider === "anonymous") {
    throw new HttpsError("unauthenticated", "Sign in as the business owner.");
  }
  return uid;
}

async function loadOwnBankAccount(request) {
  const uid = requireOwnerSignIn(request);
  const id = identifier(request.data?.businessId);
  const db = getFirestore();
  const refs = references(db, id);
  const assignmentRef = db.collection(collections.businessUsers).doc(uid);
  const [business, assignment, state, saved] = await db.getAll(
    refs.businessRef, assignmentRef, refs.statusRef, refs.summaryRef,
  );
  const legacyEdit = hasPreviousBankApproval(business.data(), state.data(), saved.data());
  requireOwnerApproval(business.data(), assignment.data(), uid, id, {allowPreviousApproval: legacyEdit});
  return {
    accountSummary: legacyEdit
      ? approvedAccountSummary(business, saved, state.get("registrationRevision") ?? null)
      : hasVerifiedBankAccount(business.data(), state.data()) ? approvedAccountSummary(business, saved) : null,
  };
}

async function submitBankAccount(request) {
  const uid = requireOwnerSignIn(request);
  const id = identifier(request.data?.businessId);
  const account = parseBankAccount(request.data);
  const db = getFirestore();
  const refs = references(db, id);
  const assignmentRef = db.collection(collections.businessUsers).doc(uid);
  const reference = randomUUID();
  return db.runTransaction(async (transaction) => {
    const [business, assignment, state, existing, saved] = await transaction.getAll(
      refs.businessRef, assignmentRef, refs.statusRef, refs.requestRef, refs.summaryRef,
    );
    const registrationRevision = requireOwnerApproval(business.data(), assignment.data(), uid, id);
    const keepVerified = hasVerifiedBankAccount(business.data(), state.data());
    const pendingStatus = keepVerified ? state.get("summaryReviewStatus") : state.get("status");
    const pending = existing.data();
    if (pendingStatus === "pending" && pending && requestIsCurrent(pending, business.data())) {
      if (Object.keys(account).every((field) => account[field] === (pending.account[field] ?? ""))) {
        return {status: "pending"};
      }
      throw new HttpsError("failed-precondition", "Bank details are already under review.");
    }
    const previousAccountLast4 = keepVerified && !account.accountNumber ?
      text(approvedAccountSummary(business, saved)?.accountNumberLast4) : "";
    transaction.set(refs.requestRef, {
      account, ownerUid: uid, businessName: text(business.get("name")), reference,
      registrationRevision, keepVerified, submittedAt: FieldValue.serverTimestamp(),
      ...(previousAccountLast4 ? {previousAccountLast4} : {}),
    });
    if (keepVerified) {
      transaction.update(refs.statusRef, {summaryReviewStatus: "pending", summaryReviewMessage: ""});
      recordVerificationNotice(transaction, refs.businessRef, "payment", "summary_pending");
    } else {
      saveStatus(transaction, refs, registrationRevision, "pending");
    }
    return {status: "pending"};
  });
}

async function listBankReviews(request) {
  await requireSuperAdmin(request);
  const db = getFirestore();
  const queue = await db.collection(collections.bankVerificationRequests)
    .orderBy("submittedAt").select("businessName", "reference").limit(50).get();
  return {requests: queue.docs.map((doc) => ({
    businessId: doc.id, businessName: doc.get("businessName"), reference: doc.get("reference"),
  }))};
}

function reviewReference(request) {
  const id = identifier(request.data?.businessId);
  const reference = text(request.data?.reference);
  if (!/^[a-f0-9-]{36}$/.test(reference)) {
    throw new HttpsError("invalid-argument", "Choose a valid bank verification request.");
  }
  return {id, reference};
}

function currentBankRequest(record, business, reference) {
  const bankRequest = record.data();
  if (!bankRequest || bankRequest.reference !== reference || !requestIsCurrent(bankRequest, business.data())) {
    throw new HttpsError("failed-precondition", "This request changed. Refresh the bank review queue.");
  }
  return bankRequest;
}

async function loadBankReview(request) {
  await requireSuperAdmin(request);
  const id = identifier(request.data?.businessId);
  const reference = request.data?.reference == null ? null : reviewReference(request).reference;
  const db = getFirestore();
  const refs = references(db, id);
  const [record, business, state, saved] = await db.getAll(
    refs.requestRef, refs.businessRef, refs.statusRef, refs.summaryRef,
  );
  if (reference && record.get("reference") === reference) {
    const {account, previousAccountLast4} = currentBankRequest(record, business, reference);
    return {
      account: previousAccountLast4 ? {...account, accountNumber: "•••• " + previousAccountLast4} : account,
    };
  }
  if (!hasVerifiedBankAccount(business.data(), state.data()) || (reference && saved.get("reference") !== reference)) {
    throw new HttpsError("failed-precondition", "This request changed. Refresh the bank review queue.");
  }
  return {
    status: "verified",
    summaryReviewStatus: state.get("summaryReviewStatus") ?? null,
    accountSummary: approvedAccountSummary(business, saved),
  };
}

async function reviewBankAccount(request) {
  const uid = await requireSuperAdmin(request);
  const {id, reference} = reviewReference(request);
  const decision = request.data?.decision;
  const remarks = text(request.data?.remarks);
  if (!["approved", "rejected"].includes(decision) || remarks.length > 1000 ||
      (decision === "rejected" && !remarks)) {
    throw new HttpsError("invalid-argument", "Choose a decision and give a reason if rejecting the request.");
  }
  const db = getFirestore();
  const refs = references(db, id);
  return db.runTransaction(async (transaction) => {
    const [record, business, state] = await transaction.getAll(refs.requestRef, refs.businessRef, refs.statusRef);
    const bankRequest = currentBankRequest(record, business, reference);
    const keepVerified = bankRequest.keepVerified === true;
    const reviewPending = keepVerified ?
      state.get("status") === "verified" && state.get("summaryReviewStatus") === "pending" : state.get("status") === "pending";
    if (state.get("provider") !== provider || !reviewPending ||
        (state.get("registrationRevision") ?? null) !== bankRequest.registrationRevision) {
      throw new HttpsError("failed-precondition", "This request changed. Refresh the bank review queue.");
    }
    const status = decision === "approved" ? "verified" : "rejected";
    if (status === "verified") {
      transaction.set(refs.summaryRef, {
        ...maskedBankAccount(bankRequest.account), ownerUid: bankRequest.ownerUid,
        ...(bankRequest.previousAccountLast4 ? {accountNumberLast4: bankRequest.previousAccountLast4} : {}),
        registrationRevision: bankRequest.registrationRevision, reference,
        reviewedAt: FieldValue.serverTimestamp(),
      });
    }
    if (keepVerified && status === "rejected") {
      transaction.update(refs.statusRef, {summaryReviewStatus: "rejected", summaryReviewMessage: remarks});
      recordVerificationNotice(transaction, refs.businessRef, "payment", "summary_rejected", remarks);
    } else {
      saveStatus(transaction, refs, bankRequest.registrationRevision, status, remarks);
    }
    transaction.create(db.collection(collections.adminAuditLogs).doc(), {
      action: "bank_verification_" + decision, businessId: id, ownerUid: bankRequest.ownerUid,
      actorUid: uid, reference, registrationRevision: bankRequest.registrationRevision,
      createdAt: FieldValue.serverTimestamp(),
    });
    transaction.delete(refs.requestRef);
    return {status};
  });
}

module.exports = {
  loadOwnBusinessBankAccount: onCall(options, loadOwnBankAccount),
  verifyBusinessBankAccount: onCall(options, submitBankAccount),
  listBusinessBankReviews: onCall(options, listBankReviews),
  loadBusinessBankReview: onCall(options, loadBankReview),
  reviewBusinessBankAccount: onCall(options, reviewBankAccount),
  parseBankAccount,
  maskedBankAccount,
  requireOwnerApproval,
};
