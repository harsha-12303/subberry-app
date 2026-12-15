const {FieldValue} = require("firebase-admin/firestore");
const {HttpsError, onCall} = require("firebase-functions/v2/https");
const {getFirestore} = require("./firestore_database");
const {collections} = require("./firestore_paths");

const region = "asia-south1";
const roles = ["owner", "admin", "manager", "staff"];

function signedIn(request) {
  if (!request.auth?.uid || request.auth.token.firebase?.sign_in_provider === "anonymous") {
    throw new HttpsError("unauthenticated", "Sign in to continue.");
  }
  return request.auth;
}

function field(value, max, label) {
  if (typeof value !== "string" || !value.trim() || value.trim().length > max) {
    throw new HttpsError("invalid-argument", `Enter a valid ${label}.`);
  }
  return value.trim();
}

function operationId(value) {
  if (typeof value !== "string" || !/^[A-Za-z0-9]{20}$/.test(value)) {
    throw new HttpsError("invalid-argument", "Invalid request ID.");
  }
  return value;
}

function published(business) {
  return business?.published === true && business.active !== false &&
    business.enabled !== false &&
    ["approved", "active"].includes(business.status ?? "approved") &&
    ["approved", "verified"].includes(business.approvalStatus ?? "approved") &&
    ["approved", "verified"].includes(business.verificationStatus ?? "verified");
}

async function participant(transaction, db, auth, ticket) {
  if (ticket.openerUid === auth.uid) return "opener";
  if (ticket.recipient === "support" && auth.token.isActive === true &&
      auth.token.role === "Super Admin") return "recipient";

  const businessId = ticket.recipientBusinessId;
  const role = auth.token.businessRole;
  if (businessId && auth.token.businessId === businessId && roles.includes(role)) {
    const [assignment, business] = await transaction.getAll(
      db.collection(collections.businessUsers).doc(auth.uid),
      db.collection(collections.businesses).doc(businessId),
    );
    const mapping = assignment.data();
    if (mapping?.businessId === businessId && mapping.businessRole === role &&
        ["approved", "verified"].includes(mapping.verificationStatus ?? "approved") &&
        published(business.data())) return "recipient";
  }
  throw new HttpsError("permission-denied", "You do not have access to this query.");
}

exports.openSupportTicket = onCall({region}, async (request) => {
  const auth = signedIn(request);
  const data = request.data ?? {};
  const ticketId = operationId(data.ticketId);
  const subject = field(data.subject, 120, "subject");
  const body = field(data.body, 2000, "message");
  const businessId = data.businessId ?? null;
  if (businessId !== null && (typeof businessId !== "string" ||
      !/^[^/]{1,500}$/.test(businessId) || [".", ".."].includes(businessId) ||
      /^__.*__$/.test(businessId))) {
    throw new HttpsError("invalid-argument", "Select a business.");
  }
  const db = getFirestore();
  const ref = db.collection(collections.supportTickets).doc(ticketId);
  await db.runTransaction(async (transaction) => {
    const existing = await transaction.get(ref);
    if (existing.exists) {
      if (existing.get("openerUid") !== auth.uid) {
        throw new HttpsError("already-exists", "This query already exists.");
      }
      return;
    }
    const profile = (await transaction.get(
      db.collection(collections.portalProfiles).doc(auth.uid),
    )).data();
    let recipientName = "Subberry Support";
    if (businessId !== null) {
      if (profile?.role !== "customer") {
        throw new HttpsError("permission-denied", "Sign in as a customer to contact a business.");
      }
      const business = (await transaction.get(
        db.collection(collections.businesses).doc(businessId),
      )).data();
      if (!published(business)) {
        throw new HttpsError("not-found", "This business is unavailable.");
      }
      recipientName = business.name || "Business";
    }
    const openerType = profile?.role === "customer" ? "Customer" : "Business";
    const openerName = profile?.name || auth.token.name || openerType;
    const now = FieldValue.serverTimestamp();
    transaction.create(ref, {
      openerUid: auth.uid, openerType, openerName, subject, recipientName,
      recipient: businessId === null ? "support" : "business",
      recipientBusinessId: businessId,
      status: "open", revision: 1, openerRead: 1, recipientRead: 0,
      createdAt: now, updatedAt: now,
    });
    transaction.create(ref.collection("messages").doc(ticketId), {
      body, side: "opener", revision: 1, createdAt: now,
    });
  });
  return {ticketId};
});

exports.updateSupportTicket = onCall({region}, async (request) => {
  const auth = signedIn(request);
  const data = request.data ?? {};
  const db = getFirestore();
  const ref = db.collection(collections.supportTickets).doc(operationId(data.ticketId));
  await db.runTransaction(async (transaction) => {
    const ticket = (await transaction.get(ref)).data();
    if (!ticket) throw new HttpsError("not-found", "This query is unavailable.");
    const side = await participant(transaction, db, auth, ticket);
    const readField = side === "opener" ? "openerRead" : "recipientRead";
    if (data.action === "read") {
      if (!Number.isSafeInteger(data.revision) || data.revision < 1 ||
          data.revision > ticket.revision) {
        throw new HttpsError("invalid-argument", "Invalid query revision.");
      }
      if (data.revision > ticket[readField]) {
        transaction.update(ref, {[readField]: data.revision});
      }
      return;
    }
    const revision = ticket.revision + 1;
    const now = FieldValue.serverTimestamp();
    if (data.action === "resolve") {
      if (ticket.status === "resolved") return;
      transaction.update(ref, {status: "resolved", revision, [readField]: revision, updatedAt: now});
      return;
    }
    if (data.action !== "reply") {
      throw new HttpsError("invalid-argument", "Invalid query action.");
    }
    const body = field(data.body, 2000, "reply");
    const messageRef = ref.collection("messages").doc(operationId(data.messageId));
    if ((await transaction.get(messageRef)).exists) return;
    if (ticket.status === "resolved") {
      throw new HttpsError("failed-precondition", "This query is resolved.");
    }
    transaction.create(messageRef, {body, side, revision, createdAt: now});
    transaction.update(ref, {revision, [readField]: revision, updatedAt: now});
    if (side === "recipient" && ticket.openerType === "Customer") {
      const notice = db.collection(collections.portalProfiles).doc(ticket.openerUid)
        .collection(collections.notifications).doc(`support_${ref.id}_${messageRef.id}`);
      transaction.create(notice, {
        type: "supportReply", title: "New reply to your query",
        body: ticket.subject, ticketId: ref.id, visibleAt: now, createdAt: now, read: false,
      });
    }
  });
  return {ok: true};
});
