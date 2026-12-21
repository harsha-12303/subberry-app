const {collections} = require("./firestore_paths");
const {randomUUID} = require("node:crypto");
const {FieldValue} = require("firebase-admin/firestore");
const {getFirestore} = require("./firestore_database");

const {getStorage} = require("firebase-admin/storage");
const {HttpsError, onCall} = require("firebase-functions/v2/https");
const {traceRegistration} = require("./workflow_diagnostics");
const {parseBusinessCategory} = require("./business_categories");
const {businessReviewStatus, parseBusinessLogo, savedOwnerKycDetails} = require("./business_onboarding");
const {
  isKycUploadKind,
  isAcceptedDocumentName,
  isPdfName,
  validateKycDocument,
} = require("./business_kyc");

const registrationLimits = {
  businessName: 120, category: 80, businessRegistrationId: 120, pan: 10,
  businessEmail: 254, businessPhone: 24, ownerName: 120, registeredAddress: 500,
  operatingAddress: 500, gstin: 15, ownerEmail: 254, ownerMobile: 24,
  designation: 120, country: 120, state: 120, city: 120, postalCode: 120,
  businessRegistrationNumber: 120,
};
const kycFields = ["username", "email", "mobile", "line1", "line2", "city", "state",
  "pincode", "bankName", "accountNumber", "ifsc", "merchantId", "upiId"];
const kycLimits = Object.fromEntries(kycFields.map((field) => [field, 254]));

function ownerId(request) {
  if (!request.auth?.uid || request.auth.token?.firebase?.sign_in_provider === "anonymous") {
    throw new HttpsError("unauthenticated", "Sign in as a business owner.");
  }
  return request.auth.uid;
}

function parseSection(data, limits) {
  if (!data || typeof data !== "object" || Array.isArray(data)) {
    throw new HttpsError("invalid-argument", "Enter valid draft details.");
  }
  return Object.fromEntries(Object.entries(data).map(([field, value]) => {
    if (!Object.hasOwn(limits, field) || typeof value !== "string" || value.length > limits[field]) {
      throw new HttpsError("invalid-argument", `Check ${field} and try again.`);
    }
    return [field, limits === registrationLimits && field === "category" ?
      parseBusinessCategory(value) : value];
  }));
}

async function saveDraft(request) {
  const uid = ownerId(request);
  const data = request.data ?? {};
  const clear = data.clearDraft === true;
  const patch = {updatedAt: FieldValue.serverTimestamp()};
  for (const [section, limits] of [["registration", registrationLimits], ["kycDetails", kycLimits]]) {
    if (data[section] != null) patch[section] = parseSection(data[section], limits);
  }

  const item = data.attachment;
  const remove = data.removeAttachment;
  if (clear && (item != null || remove != null || data.registration != null || data.kycDetails != null)) {
    throw new HttpsError("invalid-argument", "Clear the draft separately from other edits.");
  }
  if (remove != null) {
    if (typeof remove !== "string" || !isKycUploadKind(remove) || item != null) {
      throw new HttpsError("invalid-argument", "Choose an optional document to remove.");
    }
    patch.attachments = {[remove]: null};
  }
  let file;
  let oldPath;
  if (item != null) {
    if (!item || typeof item.kind !== "string" || typeof item.name !== "string" ||
        !item.name || item.name.length > 120) {
      throw new HttpsError("invalid-argument", "Choose a valid file.");
    }
    if (item.kind !== "logo" && !isAcceptedDocumentName(item.name)) {
      throw new HttpsError("invalid-argument", "Choose a PDF, JPG, JPEG, or PNG file.");
    }
    const document = item.kind === "logo" ? parseBusinessLogo(item) :
      validateKycDocument(item.kind, item.bytes);
    const path = `business-drafts/${encodeURIComponent(uid)}/${randomUUID()}`;
    file = getStorage().bucket().file(path);
    await file.save(document.bytes, {resumable: false, metadata: {
      contentType: document.contentType, cacheControl: "private, no-store",
    }});
    patch.attachments = {[item.kind]: {name: item.name, path}};
  }
  if (!clear && Object.keys(patch).length == 1) {
    throw new HttpsError("invalid-argument", "No draft details were provided.");
  }

  const db = getFirestore();
  const reference = db.collection(collections.businessApplicationDrafts).doc(uid);
  let clearedPaths = [];
  try {
    await db.runTransaction(async (transaction) => {
      const mapping = await transaction.get(db.collection(collections.businessUsers).doc(uid));
      if (mapping.exists) {
        const assignedId = mapping.get("businessId");
        if (mapping.get("businessRole") !== "owner" || typeof assignedId !== "string") {
          throw new HttpsError("permission-denied", "Only the owner can save a draft.");
        }
        const business = await transaction.get(db.collection(collections.businesses).doc(assignedId));
        if (!business.exists || business.get("ownerUid") !== uid ||
            !["approved", "rejected", "corrections_requested", "withdrawn"].includes(businessReviewStatus(business.data()))) {
          throw new HttpsError("failed-precondition", "This registration cannot be edited.");
        }
      }
      if (clear) {
        const attachments = (await transaction.get(reference)).get("attachments") ?? {};
        const prefix = `business-drafts/${encodeURIComponent(uid)}/`;
        clearedPaths = Object.values(attachments).map((record) => record?.path)
          .filter((path) => typeof path === "string" && path.startsWith(prefix));
        transaction.set(reference, {cleared: true, updatedAt: FieldValue.serverTimestamp()});
        return;
      }
      if (file || remove) {
        oldPath = (await transaction.get(reference)).get(`attachments.${item?.kind ?? remove}.path`);
      }
      transaction.set(reference, patch, {merge: true});
    });
  } catch (error) {
    if (error instanceof HttpsError) await file?.delete({ignoreNotFound: true}).catch(() => {});
    throw error;
  }
  if (oldPath) await getStorage().bucket().file(oldPath).delete({ignoreNotFound: true}).catch(() => {});
  if (clear) {
    await Promise.all(clearedPaths.map((path) =>
      getStorage().bucket().file(path).delete({ignoreNotFound: true}).catch(() => {})));
    return {cleared: true};
  }
  return {saved: true};
}

async function loadDraft(request) {
  const uid = ownerId(request);
  const db = getFirestore();
  const draftRef = db.collection(collections.businessApplicationDrafts).doc(uid);
  const includeFiles = request.data?.files === true;
  const [snapshot, submitted] = await Promise.all([
    draftRef.get(),
    includeFiles ? loadSubmittedRegistration(db, uid) : null,
  ]);
  const data = snapshot.data() ?? {};
  if (!includeFiles) return {exists: snapshot.exists};
  const previous = data.cleared ? {} : submitted;
  const files = {...previous.attachments, ...data.attachments};
  const uploads = Object.entries(files).filter(([kind, record]) =>
    record && (kind === "logo" || isKycUploadKind(kind)),
  );
  const pdfReplacements = uploads.filter(([kind, record]) => kind !== "logo" && !isAcceptedDocumentName(record.name))
    .map(([kind]) => kind);
  const metadataOnly = request.data.documentMetadataOnly === true;
  const attachments = await Promise.all(uploads.filter(([kind, record]) =>
    kind === "logo" || (!metadataOnly && isAcceptedDocumentName(record.name)),
  ).map(async ([kind, record]) => {
    const [bytes] = await getStorage().bucket().file(record.path).download();
    return [kind, {name: record.name, bytes: bytes.toString("base64")}];
  }));
  return {
    exists: snapshot.exists || Boolean(previous.registration),
    cleared: data.cleared === true,
    registration: {...previous.registration, ...data.registration},
    kycDetails: {...previous.kycDetails, ...data.kycDetails},
    attachments: Object.fromEntries(attachments),
    ...(metadataOnly ? {
      draftDocumentNames: Object.fromEntries(Object.entries(data.attachments ?? {})
        .filter(([kind, record]) => isKycUploadKind(kind) && isAcceptedDocumentName(record?.name))
        .map(([kind, record]) => [kind, record.name])),
      submittedDocuments: previous.documents ?? [],
    } : {}),
    pdfReplacements,
  };
}

async function loadSubmittedRegistration(db, uid) {
  const mapping = await db.collection(collections.businessUsers).doc(uid).get();
  const id = mapping.get("businessId");
  if (mapping.get("businessRole") !== "owner" || typeof id !== "string") return {};
  const business = await db.collection(collections.businesses).doc(id).get();
  if (!business.exists || business.get("ownerUid") !== uid ||
      !["rejected", "corrections_requested", "withdrawn"].includes(businessReviewStatus(business.data()))) return {};

  const [details, kyc, bank] = await db.getAll(
    db.collection(collections.businessDetails).doc(id),
    db.collection(collections.businessKyc).doc(id),
    db.collection(collections.bankDetails).doc(id),
  );
  const registration = {businessRegistrationId: id};
  for (const field of Object.keys(registrationLimits)) {
    const value = details.get(field);
    if (typeof value === "string") registration[field] = value;
  }
  const records = kyc.get("kycDocuments") ?? [];
  const extensions = {"application/pdf": "pdf", "image/jpeg": "jpg", "image/png": "png"};
  const ownedRecords = records.filter((record) =>
    isKycUploadKind(record.kind) && extensions[record.contentType] && typeof record.path === "string" &&
    record.path.startsWith(`business-kyc/${encodeURIComponent(uid)}/`),
  );
  return {
    registration,
    kycDetails: savedOwnerKycDetails(kyc.data(), kyc.get("pendingBankDetails") ?? bank.data()),
    attachments: Object.fromEntries(ownedRecords.map((record) => [
      record.kind, {name: record.kind + "." + extensions[record.contentType], path: record.path},
    ])),
    documents: ownedRecords.map(({kind, contentType, size}) => ({kind, contentType, size})),
  };
}

exports.loadBusinessRegistrationDraft = onCall(
  {region: "asia-south1", memory: "512MiB"},
  traceRegistration("loadBusinessRegistrationDraft", loadDraft),
);
exports.saveBusinessRegistrationDraft = onCall(
  {region: "asia-south1"},
  traceRegistration("saveBusinessRegistrationDraft", saveDraft),
);
