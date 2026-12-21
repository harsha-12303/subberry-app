const {collections, documents: documentPaths} = require("./firestore_paths");
const {randomUUID} = require("node:crypto");
const {getApps, initializeApp} = require("firebase-admin/app");
const {getAuth} = require("firebase-admin/auth");
const {FieldValue} = require("firebase-admin/firestore");
const {getFirestore} = require("./firestore_database");

const {getStorage} = require("firebase-admin/storage");
const {HttpsError, onCall} = require("firebase-functions/v2/https");
const {traceRegistration} = require("./workflow_diagnostics");
const {recordVerificationNotice} = require("./verification_notices");
const {normalizeBusinessCategory, parseBusinessCategory} = require("./business_categories");
const {
  isAcceptedDocumentName, isKycUploadKind, validateKycDocument, validateKycDocuments,
  saveKycDocuments,
} = require("./business_kyc");

if (getApps().length === 0) initializeApp();

const db = getFirestore();
const auth = getAuth();
const BUSINESS_ROLES = new Set(["owner", "admin", "manager", "staff"]);
const APPROVED_STATUSES = new Set(["approved", "verified"]);
const PAN_PATTERN = /^[A-Z]{5}[0-9]{4}[A-Z]$/;
const ADMIN_REVIEW_ROLES = new Set([
  "Super Admin",
  "Business Verification Admin",
]);
const maxLogoBytes = 2 * 1024 * 1024;
const logoFormats = [
  {contentType: "image/jpeg", extension: "jpg", signature: Buffer.from([0xff, 0xd8, 0xff])},
  {contentType: "image/png", extension: "png", signature: Buffer.from("89504e470d0a1a0a", "hex")},
];

function requireUid(request) {
  const uid = request.auth?.uid;
  if (!uid || request.auth.token?.firebase?.sign_in_provider === "anonymous") {
    throw new HttpsError("unauthenticated", "Sign in to continue.");
  }
  return uid;
}

function hasBusinessReviewAdminClaims(claims) {
  return claims?.isActive === true && ADMIN_REVIEW_ROLES.has(claims.role);
}

function canReviewerViewBusinessKyc(claims, businessId, business, mapping) {
  const ownerUid = business?.ownerUid;
  if (!hasBusinessReviewAdminClaims(claims) ||
      typeof ownerUid !== "string" || !ownerUid ||
      mapping?.businessId !== businessId || mapping?.businessRole !== "owner" ||
      (mapping.userId != null && mapping.userId !== ownerUid)) {
    return false;
  }

  const status = businessReviewStatus(business);
  if (claims.role === "Super Admin") {
    return business.isBusinessApplication === true || status === "approved";
  }
  return status === "pending" && business.isBusinessApplication === true ||
    status === "approved" && business.profileEditStatus === "pending";
}

function requireBusinessReviewAdmin(request) {
  const uid = requireUid(request);
  if (!hasBusinessReviewAdminClaims(request.auth.token)) {
    throw new HttpsError(
      "permission-denied",
      "Business verification administrator access is required.",
    );
  }
  return uid;
}

function registrationField(data, field, maxLength, required = true) {
  const value = data[field];
  if (typeof value !== "string") {
    if (!required && value == null) return "";
    throw new HttpsError("invalid-argument", `Enter ${field}.`);
  }
  const normalized = value.trim();
  if (required && !normalized) {
    throw new HttpsError("invalid-argument", `Enter ${field}.`);
  }
  if (normalized.length > maxLength) {
    throw new HttpsError(
      "invalid-argument",
      `${field} must be ${maxLength} characters or fewer.`,
    );
  }
  return normalized;
}

function parseBusinessLogo(input) {
  if (input == null) return null;
  if (!input || typeof input !== "object" || Array.isArray(input)) {
    throw new HttpsError("invalid-argument", "Choose a valid business logo image.");
  }
  const name = registrationField(input, "name", 120);
  const encoded = input.bytes;
  if (typeof encoded !== "string" || !encoded ||
      encoded.length > Math.ceil(maxLogoBytes / 3) * 4) {
    throw new HttpsError("invalid-argument", "Upload a JPG or PNG logo up to 2 MB.");
  }
  const bytes = Buffer.from(encoded, "base64");
  const format = logoFormats.find(({signature}) =>
    bytes.length > signature.length && bytes.subarray(0, signature.length).equals(signature),
  );
  if (!format || bytes.length > maxLogoBytes || bytes.toString("base64") !== encoded) {
    throw new HttpsError("invalid-argument", "Upload a valid JPG or PNG logo up to 2 MB.");
  }
  return {name, bytes, ...format};
}

async function saveBusinessLogo(uid, logo) {
  if (!logo) return null;
  const bucket = getStorage().bucket();
  const token = randomUUID();
  const path = `business-logos/${encodeURIComponent(uid)}/${randomUUID()}.${logo.extension}`;
  const file = bucket.file(path);
  try {
    await file.save(logo.bytes, {
      resumable: false,
      preconditionOpts: {ifGenerationMatch: 0},
      metadata: {
        contentType: logo.contentType,
        cacheControl: "public, max-age=31536000, immutable",
        metadata: {firebaseStorageDownloadTokens: token},
      },
    });
  } catch {
    throw new HttpsError("unavailable", "Could not store your business logo. Please try again.");
  }
  const url = `https://firebasestorage.googleapis.com/v0/b/${bucket.name}/o/${encodeURIComponent(path)}?alt=media&token=${token}`;
  return {
    path,
    url,
    remove: () => file.delete({ignoreNotFound: true}),
  };
}

function parseBusinessRegistration(data) {
  if (!data || typeof data !== "object" || Array.isArray(data)) {
    throw new HttpsError("invalid-argument", "Business details are required.");
  }
  const businessName = registrationField(data, "businessName", 120);
  const category = parseBusinessCategory(registrationField(data, "category", 80, false));
  const description = registrationField(data, "description", 1200, false);
  const businessRegistrationId = registrationField(
    data, "businessRegistrationId", 120, Object.hasOwn(data, "businessRegistrationId"),
  );
  const pan = registrationField(data, "pan", 10, false).toUpperCase();
  const businessEmail = registrationField(data, "businessEmail", 254, false);
  const businessPhone = registrationField(data, "businessPhone", 24, false);
  const ownerName = registrationField(data, "ownerName", 120, false);
  const ownerEmail = registrationField(data, "ownerEmail", 254, false);
  const ownerMobile = registrationField(data, "ownerMobile", 24, false);
  const designation = registrationField(data, "designation", 120, false);
  const country = Object.hasOwn(data, "country") ?
    registrationField(data, "country", 120, false) : undefined;
  const state = registrationField(data, "state", 120, false);
  const city = registrationField(data, "city", 120, false);
  const postalCode = registrationField(data, "postalCode", 120, false);
  const businessRegistrationNumber = registrationField(
    data, "businessRegistrationNumber", 120, false
  );
  const registeredAddress = registrationField(data, "registeredAddress", 500, false);
  const operatingAddress = registrationField(data, "operatingAddress", 500, false);
  const gstin = registrationField(data, "gstin", 15, false).toUpperCase();

  if (businessEmail && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(businessEmail)) {
    throw new HttpsError("invalid-argument", "Enter a valid business email.");
  }
  if (businessPhone && !/^[+0-9() -]{7,24}$/.test(businessPhone)) {
    throw new HttpsError("invalid-argument", "Enter a valid business phone number.");
  }
  if (ownerEmail && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(ownerEmail)) {
    throw new HttpsError("invalid-argument", "Enter a valid owner email.");
  }
  if (ownerMobile && !/^[+0-9() -]{7,24}$/.test(ownerMobile)) {
    throw new HttpsError("invalid-argument", "Enter a valid owner mobile number.");
  }
  if (pan && !PAN_PATTERN.test(pan)) {
    throw new HttpsError("invalid-argument", "Enter a valid PAN.");
  }
  if (
    gstin &&
    !/^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$/.test(gstin)
  ) {
    throw new HttpsError("invalid-argument", "Enter a valid GSTIN or leave it blank.");
  }
  return {
    name: businessName,
    category,
    about: description,
    contactEmail: businessEmail,
    phone: businessPhone,
    ownerName,
    ownerEmail,
    ownerMobile,
    designation,
    ...(country !== undefined ? {country} : {}),
    state,
    city,
    postalCode,
    businessRegistrationNumber,
    registeredAddress,
    address: operatingAddress,
    gstin,
    ...(businessRegistrationId ? {businessRegistrationId} : {}),
    pan,
  };
}

function preserveSavedRegistrationFields(input, registration, savedDetails = {}, savedApplication = {}) {
  const values = {...registration};
  for (const field of ["country", "pan", "gstin", "businessRegistrationNumber"]) {
    if (Object.hasOwn(input, field)) continue;
    const saved = savedApplication[field] ?? savedDetails[field];
    if (typeof saved === "string") values[field] = saved;
  }
  return values;
}

function businessDetailsData(businessId, registration) {
  return {
    businessId,
    businessName: registration.name,
    category: registration.category,
    pan: registration.pan ?? "",
    businessEmail: registration.contactEmail,
    businessPhone: registration.phone,
    ownerName: registration.ownerName,
    ownerEmail: registration.ownerEmail,
    ownerMobile: registration.ownerMobile,
    designation: registration.designation,
    ...(typeof registration.country === "string" ? {country: registration.country} : {}),
    state: registration.state,
    city: registration.city,
    postalCode: registration.postalCode,
    businessRegistrationNumber: registration.businessRegistrationNumber,
    registeredAddress: registration.registeredAddress,
    operatingAddress: registration.address,
    gstin: registration.gstin,
  };
}

function publicRegistrationFields(registration, savedLogo) {
  return {
    name: registration.name,
    category: registration.category,
    ...(registration.about ? {about: registration.about} : {}),
    contactEmail: registration.contactEmail,
    phone: registration.phone,
    address: registration.address,
    ...(savedLogo ? {imageUrl: savedLogo.url, logoPath: savedLogo.path} : {}),
  };
}

async function saveBusinessDetailsDraft(request) {
  const uid = requireUid(request);
  const registration = parseBusinessRegistration(request.data);
  const businessId = registration.businessRegistrationId;
  if (!businessId || businessId.includes("/")) {
    throw new HttpsError("invalid-argument", "A valid Business ID is required.");
  }

  const businessRef = db.collection(collections.businesses).doc(businessId);
  await db.runTransaction(async (transaction) => {
    const [reservation, mapping, business] = await Promise.all([
      transaction.get(db.collection(collections.businessRegistrationIds).doc(uid)),
      transaction.get(db.collection(collections.businessUsers).doc(uid)),
      transaction.get(businessRef),
    ]);
    const ownsDraft = mapping.exists
      ? mapping.get("businessId") === businessId && mapping.get("businessRole") === "owner"
      : reservation.get("businessId") === businessId;
    if (!ownsDraft || (business.exists && business.get("ownerUid") !== uid)) {
      throw new HttpsError("permission-denied", "This Business ID is not assigned to your account.");
    }
    if (business.exists && !["rejected", "withdrawn"].includes(businessReviewStatus(business.data()))) {
      throw new HttpsError("failed-precondition", "This business application is already submitted.");
    }
    const detailsRef = db.collection(collections.businessDetails).doc(businessId);
    const savedDetails = await transaction.get(detailsRef);
    const details = preserveSavedRegistrationFields(request.data, registration, savedDetails.data());
    transaction.set(detailsRef, {
      ...businessDetailsData(businessId, details),
      submissionStatus: "draft",
    });
  });
  return {businessId};
}

function parseKycDetails(data) {
  // Older app builds do not include the structured KYC form.
  if (data === undefined) return null;
  if (!data || typeof data !== "object" || Array.isArray(data)) {
    throw new HttpsError("invalid-argument", "Enter the KYC details.");
  }
  const field = (key) => registrationField(data, key, 254, false);
  const validate = (value, pattern, label) => {
    if (value && !pattern.test(value)) {
      throw new HttpsError("invalid-argument", `Enter a valid ${label}.`);
    }
    return value;
  };
  const mobile = field("mobile");
  const normalizedMobile = mobile.replace(/[\s()-]/g, "");
  return {
    username: field("username"),
    email: validate(field("email"), /^[^@\s]+@[^@\s]+\.[^@\s]+$/, "email address"),
    mobile: validate(normalizedMobile || mobile, /^(?:\+?91)?[6-9][0-9]{9}$/, "mobile number"),
    address: {
      line1: field("line1"),
      line2: field("line2"),
      city: field("city"),
      state: field("state"),
      pincode: validate(field("pincode"), /^[1-9][0-9]{5}$/, "PIN code"),
    },
    bankDetails: {
      bankName: field("bankName"),
      accountNumber: validate(field("accountNumber"), /^[0-9]{1,34}$/, "bank account number"),
      ifsc: validate(field("ifsc").toUpperCase(), /^[A-Z]{4}0[A-Z0-9]{6}$/, "IFSC"),
      merchantId: field("merchantId"),
      upiId: validate(field("upiId"), /^[a-z0-9._-]+@[a-z0-9.-]+$/i, "UPI ID"),
    },
  };
}

function businessReviewStatus(data) {
  const status = String(data.status ?? "").toLowerCase();
  const verificationStatus = String(data.verificationStatus ?? "").toLowerCase();
  const approvalStatus = String(data.approvalStatus ?? "").toLowerCase();
  if (
    status === "suspended" ||
    status === "inactive" ||
    verificationStatus === "suspended" ||
    approvalStatus === "suspended"
  ) {
    return "suspended";
  }
  if (status === "withdrawn" || verificationStatus === "withdrawn" || approvalStatus === "withdrawn") {
    return "withdrawn";
  }
  if (status === "rejected" || verificationStatus === "rejected" || approvalStatus === "rejected") {
    return "rejected";
  }
  if ([status, verificationStatus, approvalStatus].includes("corrections_requested")) {
    return "corrections_requested";
  }
  if (
    status === "pending" ||
    verificationStatus === "pending" ||
    approvalStatus === "pending"
  ) {
    return "pending";
  }
  const hasReviewState = Boolean(verificationStatus || approvalStatus);
  const approvedReview =
    (!verificationStatus || APPROVED_STATUSES.has(verificationStatus)) &&
    (!approvalStatus || APPROVED_STATUSES.has(approvalStatus));
  if (
    data.published === true &&
    (!status || status === "active" || status === "approved") &&
    (!hasReviewState || approvedReview)
  ) {
    return "approved";
  }
  return "pending";
}

function hasPreviousBankApproval(business, payment, summary) {
  return business?.isBusinessApplication === true && businessReviewStatus(business) === "pending" &&
    business.reviewedAt != null &&
    (summary?.reviewedAt?.toMillis?.() ?? 0) >= (business.reviewedAt?.toMillis?.() ?? Infinity) &&
    typeof business.registrationRevision === "string" &&
    payment?.provider === "manual" && payment.status === "verified" &&
    (payment.registrationRevision ?? null) !== business.registrationRevision &&
    summary?.reviewedAt != null && summary.ownerUid === business.ownerUid &&
    summary.registrationRevision === (payment.registrationRevision ?? null);
}

async function previousBankApproval(businessRef, business, reader) {
  const verification = businessRef.collection(collections.businessVerification);
  const [payment, summary] = await reader.getAll(
    verification.doc(documentPaths.paymentVerification),
    verification.doc(documentPaths.bankAccountSummary),
  );
  return hasPreviousBankApproval(business, payment.data(), summary.data()) ?
    {payment, summary} : null;
}

function publicBusinessData(data, application = {}) {
  return {
    name: data.name ?? "",
    category: data.category ?? "",
    about: data.about ?? "",
    contactEmail: data.contactEmail ?? "",
    phone: data.phone ?? "",
    address: data.address ?? "",
    imageUrl: data.imageUrl ?? "",
    ownerName: application.ownerName ?? "",
    registeredAddress: application.registeredAddress ?? "",
    gstin: application.gstin ?? "",
    verificationStatus: data.verificationStatus ?? data.approvalStatus ?? "pending",


    rejectionReason: data.rejectionReason ?? "",
  };
}

function savedOwnerKycDetails(kyc = {}, bankDetails = {}) {
  const details = kyc?.kycDetails;
  const address = details?.address;
  const values = {
    username: details?.username,
    email: details?.email,
    mobile: details?.mobile,
    line1: address?.line1,
    line2: address?.line2,
    city: address?.city,
    state: address?.state,
    pincode: address?.pincode,
    bankName: bankDetails?.bankName,
    accountNumber: bankDetails?.accountNumber,
    ifsc: bankDetails?.ifsc,
    merchantId: bankDetails?.merchantId,
    upiId: bankDetails?.upiId,
  };
  return Object.fromEntries(
    Object.entries(values).filter(([, value]) => typeof value === "string"),
  );
}

function savedOwnerKycDocuments(kyc = {}) {
  if (!Array.isArray(kyc?.kycDocuments)) return [];
  return kyc.kycDocuments.flatMap((document) => {
    if (!document || typeof document !== "object" ||
        typeof document.kind !== "string" || !isKycUploadKind(document.kind) ||
        typeof document.contentType !== "string" ||
        !Number.isSafeInteger(document.size) || document.size < 0) {
      return [];
    }
    return [{
      kind: document.kind,
      contentType: document.contentType,
      size: document.size,
    }];
  });
}

function registrationDetailsWithFallback(application = {}, savedDetails = {}) {
  const values = {...application};
  for (const field of ["ownerName", "registeredAddress", "gstin", "pan"]) {
    // A deliberately blank value is still a saved value. Only use the legacy
    // record when the newer private application never stored this field.
    if (!Object.hasOwn(values, field) && typeof savedDetails?.[field] === "string") {
      values[field] = savedDetails[field];
    }
  }
  return values;
}

function workspaceResponse(
  status,
  businessId,
  business,
  message,
  application,
  owner,
  kycDetails,
  kycDocuments,
) {
  const canReadPan = status === "approved" && owner?.role === "owner" &&
    owner.uid && business?.ownerUid === owner.uid &&
    (application?.ownerUid == null || application.ownerUid === owner.uid) &&
    (application?.businessId == null || application.businessId === businessId);
  const savedPan = canReadPan ? application.pan : null;
  const registrationPan = typeof savedPan === "string" ? savedPan.trim().toUpperCase() : "";
  return {
    status,
    ...(businessId ? {businessId} : {}),
    ...(business
      ? {business: publicBusinessData(business, application)}
      : {}),
    ...(message ? {message} : {}),
    ...(status === "approved" && business?.profileEditStatus
      ? {profileEditStatus: business.profileEditStatus} : {}),
    ...(["approved", "pending", "rejected", "corrections_requested"].includes(status) && business?.registrationRevision
      ? {registrationRevision: business.registrationRevision} : {}),
    ...(PAN_PATTERN.test(registrationPan) ? {registrationPan} : {}),
    ...(canReadPan && Object.keys(kycDetails ?? {}).length > 0
      ? {kycDetails}
      : {}),
    ...(canReadPan && kycDocuments?.length > 0 ? {kycDocuments} : {}),
  };
}

function withdrawnWorkspace(businessId, business) {
  return {
    ...workspaceResponse(
      "registration_required", businessId, business,
      "Your application was withdrawn. You can edit it and submit it again.",
    ),
    hasDraft: true,
    withdrawn: true,
    ...(business.registrationRevision ? {registrationRevision: business.registrationRevision} : {}),
  };
}

function businessApplicationData(
  businessId,
  business,
  application = {},
  kyc = {},
  businessDetails = {},
  bankDetails = {},
) {
  const createdAt = business.createdAt?.toDate?.();
  const registration = registrationDetailsWithFallback(
    application,
    businessDetails,
  );
  const kycBankDetails = {
    ...bankDetails,
    ...kyc.kycDetails?.bankDetails,
    ...kyc.pendingBankDetails,
  };
  const reviewKycDetails = savedOwnerKycDetails(kyc, kycBankDetails);
  return {
    businessId,
    ...(business.registrationRevision ? {registrationRevision: business.registrationRevision} : {}),
    name: business.name ?? registration.businessName ?? "",
    category: business.category ?? registration.category ?? "",
    about: business.about ?? "",
    contactEmail: business.contactEmail ?? registration.businessEmail ??
      application.ownerEmail ?? "",
    ownerEmail: application.ownerEmail ?? "",
    phone: business.phone ?? registration.businessPhone ?? "",
    address: business.address ?? registration.operatingAddress ?? "",
    imageUrl: business.imageUrl ?? "",
    ownerName: registration.ownerName ?? "",
    registeredAddress: registration.registeredAddress ?? "",
    gstin: registration.gstin ?? business.gstin ?? "",
    pan: typeof registration.pan === "string" ? registration.pan : "",
    kycDetails: reviewKycDetails,
    createdAt: createdAt instanceof Date ? createdAt.toISOString() : null,
    kycDocuments: savedOwnerKycDocuments(kyc).map(({kind}) => kind),
  };
}

async function findOwnerBusiness(uid, userRecord) {
  const mappingRef = db.collection(collections.businessUsers).doc(uid);
  const mappingSnapshot = await mappingRef.get();
  if (mappingSnapshot.exists) {
    const mapping = mappingSnapshot.data();
    const businessId = mapping.businessId;
    if (
      typeof businessId !== "string" ||
      !businessId.trim() ||
      (mapping.userId != null && mapping.userId !== uid) ||
      !BUSINESS_ROLES.has(mapping.businessRole)
    ) {
      return {status: "authorization_repair_required"};
    }
    return {
      status: "mapped",
      businessId,
      role: mapping.businessRole,
      mappingRef,
    };
  }

  userRecord = await userRecord;
  const ownership = await db
    .collection(collections.businesses)
    .where("ownerUid", "==", uid)
    .limit(2)
    .get();
  if (ownership.size > 1) {
    return {
      status: "authorization_repair_required",
      message: "More than one business is linked to this owner account. Contact support.",
    };
  }
  if (ownership.size === 1) {
    const business = ownership.docs[0];
    await db.runTransaction(async (transaction) => {
      const currentMapping = await transaction.get(mappingRef);
      const currentBusiness = await transaction.get(business.ref);
      if (!currentBusiness.exists || currentBusiness.data().ownerUid !== uid) {
        throw new HttpsError(
          "failed-precondition",
          "The business owner record changed. Retry business access verification.",
        );
      }
      if (currentMapping.exists) {
        const mapping = currentMapping.data();
        if (
          mapping.businessId !== business.id ||
          mapping.businessRole !== "owner" ||
          (mapping.userId != null && mapping.userId !== uid)
        ) {
          throw new HttpsError(
            "failed-precondition",
            "The owner account is linked to a different business. Contact support.",
          );
        }
        return;
      }
      transaction.create(mappingRef, {
        userId: uid,
        businessId: business.id,
        businessRole: "owner",
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
    });
    return {
      status: "mapped",
      businessId: business.id,
      role: "owner",
      mappingRef,
    };
  }

  const claimedBusinessId = userRecord.customClaims?.businessId;
  if (typeof claimedBusinessId === "string" && claimedBusinessId.trim()) {
    const claimedBusiness = await db
      .collection(collections.businesses)
      .doc(claimedBusinessId)
      .get();
    if (claimedBusiness.exists && claimedBusiness.data().ownerUid === uid) {
      return {
        status: "mapped",
        businessId: claimedBusiness.id,
        role: "owner",
        mappingRef,
      };
    }
    if (!claimedBusiness.exists && userRecord.customClaims.businessRole == null) {
      const reservation = await db.collection(collections.businessRegistrationIds).doc(uid).get();
      if (reservation.get("businessId") === claimedBusinessId) {
        return {status: "registration_required"};
      }
    }
    return {
      status: "authorization_repair_required",
      businessId: claimedBusinessId,
      message:
        "The existing workspace claim has no matching trusted owner record. An administrator must link the account to its business.",
    };
  }
  return {status: "registration_required"};
}

async function reserveBusinessId(uid) {
  const reservationRef = db.collection(collections.businessRegistrationIds).doc(uid);
  const mappingRef = db.collection(collections.businessUsers).doc(uid);
  const proposedId = db.collection(collections.businesses).doc().id;
  return db.runTransaction(async (transaction) => {
    const [reservation, mapping] = await Promise.all([
      transaction.get(reservationRef), transaction.get(mappingRef),
    ]);
    if (mapping.exists) {
      throw new HttpsError("aborted", "Business access changed. Please sign in again.");
    }
    if (reservation.exists) return reservation.get("businessId");
    transaction.create(reservationRef, {businessId: proposedId});
    return proposedId;
  });
}

async function setRegistrationBusinessClaim(uid, businessId) {
  const {customClaims: claims = {}} = await auth.getUser(uid);
  if (claims.businessId === businessId) return;
  if (claims.businessId != null || claims.businessRole != null) {
    throw new HttpsError("failed-precondition", "This account has conflicting business access. Contact support.");
  }
  await auth.setCustomUserClaims(uid, {...claims, businessId});
}

async function resolveBusinessWorkspace(request) {
  const uid = requireUid(request);
  const summaryOnly = request.data?.summaryOnly === true;
  const userLookup = auth.getUser(uid);
  const [userRecord, {owner, businessSnapshot}] = await Promise.all([
    userLookup,
    (async () => {
      const owner = await findOwnerBusiness(uid, userLookup);
      const businessSnapshot = owner.status === "mapped" ?
        await db.collection(collections.businesses).doc(owner.businessId).get() : null;
      return {owner, businessSnapshot};
    })(),
  ]);
  if (owner.status === "registration_required") {
    const [businessId, draft] = await Promise.all([
      reserveBusinessId(uid),
      summaryOnly ? db.collection(collections.businessApplicationDrafts).doc(uid).get() : null,
    ]);
    if (userRecord.customClaims?.businessId !== businessId) {
      await setRegistrationBusinessClaim(uid, businessId);
    }
    return {
      ...workspaceResponse("registration_required", businessId),
      ...(draft ? {hasDraft: draft.exists} : {}),
    };
  }
  if (owner.status === "authorization_repair_required") {
    return workspaceResponse(
      "authorization_repair_required",
      owner.businessId,
      null,
      owner.message ??
        "A trusted business ownership mapping is missing. Contact an authorized administrator.",
    );
  }

  if (!businessSnapshot.exists) {
    return workspaceResponse(
      "authorization_repair_required",
      owner.businessId,
      null,
      "The linked business record no longer exists. Contact an authorized administrator.",
    );
  }
  const business = businessSnapshot.data();
  if (
    owner.role === "owner" &&
    business.ownerUid != null &&
    business.ownerUid !== uid
  ) {
    return workspaceResponse(
      "authorization_repair_required",
      owner.businessId,
      business,
      "The stored business owner does not match this account. Contact an authorized administrator.",
    );
  }
  const reviewStatus = businessReviewStatus(business);
  if (reviewStatus === "withdrawn") {
    return withdrawnWorkspace(owner.businessId, business);
  }
  const applicationRef = !summaryOnly && owner.role === "owner" ?
    businessSnapshot.ref.collection(collections.privateBusinessRecords).doc(documentPaths.businessApplication) :
    null;

  if (reviewStatus !== "approved") {
    const application = (await applicationRef?.get())?.data() ?? {};
    const legacyEdit = reviewStatus === "pending" && business.reviewedAt != null &&
      owner.role === "owner" && business.ownerUid === uid &&
      await previousBankApproval(businessSnapshot.ref, business, db);
    if (owner.role === "owner" && userRecord.customClaims?.businessId == null &&
        userRecord.customClaims?.businessRole == null) {
      await setRegistrationBusinessClaim(uid, owner.businessId);
    }
    return {
      ...workspaceResponse(
        reviewStatus,
        owner.businessId,
        business,
        ["rejected", "corrections_requested"].includes(reviewStatus) && owner.role === "owner" ?
          business.rejectionReason :
          undefined,
        application,
      ),
      ...(legacyEdit ? {
        profileEditStatus: "legacy_pending",
        previousBankRevision: legacyEdit.payment.get("registrationRevision") ?? null,
      } : {}),
    };
  }

  const currentClaims = userRecord.customClaims ?? {};
  if (
    currentClaims.businessId != null &&
    currentClaims.businessId !== owner.businessId
  ) {
    return workspaceResponse(
      "authorization_repair_required",
      owner.businessId,
      business,
      "This account has a conflicting business workspace claim. An administrator must review it.",
    );
  }
  if (
    currentClaims.businessId !== owner.businessId ||
    currentClaims.businessRole !== owner.role
  ) {
    await auth.setCustomUserClaims(uid, {
      ...currentClaims,
      businessId: owner.businessId,
      businessRole: owner.role,
    });
  }
  let kycDetails;
  let kycDocuments;
  let ownerRegistration = {};
  if (applicationRef && business.ownerUid === uid) {
    const [applicationSnapshot, kycSnapshot, bankSnapshot, detailsSnapshot] = await db.getAll(
      applicationRef,
      db.collection(collections.businessKyc).doc(owner.businessId),
      db.collection(collections.bankDetails).doc(owner.businessId),
      db.collection(collections.businessDetails).doc(owner.businessId),
    );
    ownerRegistration = registrationDetailsWithFallback(
      applicationSnapshot.data() ?? {},
      detailsSnapshot.exists ? detailsSnapshot.data() : {},
    );
    kycDetails = savedOwnerKycDetails(
      kycSnapshot.exists ? kycSnapshot.data() : {},
      bankSnapshot.exists ? bankSnapshot.data() : {},
    );
    kycDocuments = savedOwnerKycDocuments(
      kycSnapshot.exists ? kycSnapshot.data() : {},
    );
  } else if (applicationRef) {
    ownerRegistration = (await applicationRef.get()).data() ?? {};
  }
  return {
    ...workspaceResponse(
      "approved",
      owner.businessId,
      business,
      undefined,
      ownerRegistration,
      {uid, role: owner.role},
      kycDetails,
      kycDocuments,
    ),
    businessRole: owner.role,
  };
}

async function viewBusinessKycDocument(request) {
  const uid = requireUid(request);
  const businessId = request.data?.businessId;
  const kind = request.data?.kind;
  if (typeof businessId !== "string" || !businessId.trim() ||
      typeof kind !== "string" || !isKycUploadKind(kind)) {
    throw new HttpsError("invalid-argument", "Choose a valid business document.");
  }

  const businessSnapshot = await db.collection(collections.businesses).doc(businessId).get();
  if (!businessSnapshot.exists) {
    throw new HttpsError("permission-denied", "This business document is unavailable.");
  }
  const business = businessSnapshot.data();
  let documentOwnerUid;
  if (hasBusinessReviewAdminClaims(request.auth.token)) {
    const ownerUid = business.ownerUid;
    const mapping = typeof ownerUid === "string" && ownerUid
      ? (await db.collection(collections.businessUsers).doc(ownerUid).get()).data()
      : null;
    if (!canReviewerViewBusinessKyc(request.auth.token, businessId, business, mapping)) {
      throw new HttpsError("permission-denied", "This business document is unavailable.");
    }
    documentOwnerUid = ownerUid;
  } else {
    const userRecord = await auth.getUser(uid);
    const owner = await findOwnerBusiness(uid, userRecord);
    if (owner.status !== "mapped" || owner.role !== "owner" ||
        owner.businessId !== businessId || business.ownerUid !== uid) {
      throw new HttpsError("permission-denied", "Only the verified business owner can view this document.");
    }
    documentOwnerUid = uid;
  }
  const requestedEdit = request.data?.profileEditRevision;
  let proposedDocuments = [];
  if (requestedEdit != null) {
    if (!hasBusinessReviewAdminClaims(request.auth.token) ||
        businessReviewStatus(business) !== "approved" || business.profileEditStatus !== "pending") {
      throw new HttpsError("permission-denied", "This business document is unavailable.");
    }
    const edit = await db.collection(collections.businessProfileEditRequests).doc(businessId).get();
    if (edit.get("revision") !== requestedEdit || edit.get("ownerUid") !== documentOwnerUid) {
      throw new HttpsError("failed-precondition", "Reload the latest business edit request.");
    }
    proposedDocuments = edit.get("documents") ?? [];
  }
  const kycSnapshot = await db.collection(collections.businessKyc).doc(businessId).get();
  const record = [...proposedDocuments, ...(kycSnapshot.get("kycDocuments") ?? [])].find((document) =>
    document?.kind === kind && typeof document.path === "string",
  );
  if (!record) {
    throw new HttpsError("not-found", "The submitted document was not found.");
  }
  const expectedPrefix = `business-kyc/${encodeURIComponent(documentOwnerUid)}/`;
  if (!record.path.startsWith(expectedPrefix)) {
    throw new HttpsError("permission-denied", "This document cannot be opened.");
  }
  const extension = {
    "application/pdf": "pdf",
    "image/jpeg": "jpg",
    "image/png": "png",
  }[record.contentType] ?? "file";
  const [url] = await getStorage().bucket().file(record.path).getSignedUrl({
    version: "v4",
    action: "read",
    expires: Date.now() + 5 * 60 * 1000,
    responseType: record.contentType,
    responseDisposition: `inline; filename="${kind}.${extension}"`,
  });
  return {url};
}

async function registerBusinessApplication(request) {
  const uid = requireUid(request);
  const registration = parseBusinessRegistration(request.data);
  const logo = parseBusinessLogo(request.data.logo);
  const {bankDetails, ...kycDetails} = parseKycDetails(request.data.kycDetails) ?? {};
  const profileUpdate = request.data.profileUpdate === true;
  const resumeWithdrawn = request.data.resumeWithdrawn === true;
  const revision = randomUUID();
  if (!registration.businessRegistrationId) {
    throw new HttpsError("invalid-argument", "A valid Business ID is required.");
  }
  const documents = validateKycDocuments(request.data.kycDocuments);
  const draftKinds = request.data.draftKycDocumentKinds ?? [];
  if (!Array.isArray(draftKinds) || new Set(draftKinds).size !== draftKinds.length ||
      draftKinds.some((kind) => typeof kind !== "string" || !isKycUploadKind(kind))) {
    throw new HttpsError("invalid-argument", "Choose valid saved KYC documents.");
  }
  const userRecord = await auth.getUser(uid);
  const deviceAccount = userRecord.email?.endsWith("@device.subberry.example");
  const ownerEmail = deviceAccount ? registration.contactEmail : userRecord.email;
  const mappingRef = db.collection(collections.businessUsers).doc(uid);
  const draftRef = db.collection(collections.businessApplicationDrafts).doc(uid);
  if (profileUpdate) {
    const mapping = (await mappingRef.get()).data();
    if (mapping?.businessRole !== "owner" ||
        mapping.businessId !== registration.businessRegistrationId) {
      throw new HttpsError("permission-denied", "Only the registered business owner can edit these details.");
    }
  }
  const legacyOwnership = await db
    .collection(collections.businesses)
    .where("ownerUid", "==", uid)
    .limit(2)
    .get();
  if (legacyOwnership.size > 1) {
    throw new HttpsError(
      "failed-precondition",
      "More than one business is linked to this owner account. Contact support.",
    );
  }
  const proposedBusinessRef =
    legacyOwnership.size === 1
      ? legacyOwnership.docs[0].ref
      : db.collection(collections.businesses).doc();

  const draftPaths = new Map();
  if (draftKinds.length > 0) {
    const attachments = (await draftRef.get()).get("attachments") ?? {};
    const bucket = getStorage().bucket();
    const prefix = `business-drafts/${encodeURIComponent(uid)}/`;
    for (const kind of draftKinds) {
      const record = attachments[kind];
      if (!isAcceptedDocumentName(record?.name) ||
          typeof record.path !== "string" || !record.path.startsWith(prefix)) continue;
      try {
        const [bytes] = await bucket.file(record.path).download();
        documents.push(validateKycDocument(kind, bytes.toString("base64")));
        draftPaths.set(kind, record.path);
      } catch (error) {
        if (error instanceof HttpsError) throw error;
        if (Number(error.code) !== 404) {
          throw new HttpsError("unavailable", "Could not load a saved document. Try again.");
        }
      }
    }
  }
  const documentsByUpload = new Map(documents.map((document) => [document.kind, document]));
  const kyc = await saveKycDocuments(uid, [...documentsByUpload.values()]);
  let savedLogo;
  try {
    savedLogo = await saveBusinessLogo(uid, logo);
  } catch (error) {
    await kyc.remove();
    throw error;
  }
  const result = await db.runTransaction(async (transaction) => {
    const [mappingSnapshot, reservation, draft] = await Promise.all([
      transaction.get(mappingRef),
      transaction.get(db.collection(collections.businessRegistrationIds).doc(uid)),
      transaction.get(draftRef),
    ]);
    let businessRef = proposedBusinessRef;
    if (legacyOwnership.empty && reservation.exists) {
      businessRef = db.collection(collections.businesses).doc(reservation.get("businessId"));
    }
    let existingMapping = mappingSnapshot.exists
      ? mappingSnapshot.data()
      : null;
    if (existingMapping) {
      if (
        (existingMapping.userId != null && existingMapping.userId !== uid) ||
        existingMapping.businessRole !== "owner" ||
        typeof existingMapping.businessId !== "string"
      ) {
        throw new HttpsError(
          "permission-denied",
          "This account is already linked to a business workspace.",
        );
      }
      businessRef = db.collection(collections.businesses).doc(existingMapping.businessId);
    }
    if (businessRef.id !== registration.businessRegistrationId &&
        (existingMapping || legacyOwnership.empty)) {
      throw new HttpsError("permission-denied", "This Business ID is not assigned to your account.");
    }
    const applicationRef = businessRef.collection(collections.privateBusinessRecords).doc(documentPaths.businessApplication);
    const kycRef = db.collection(collections.businessKyc).doc(businessRef.id);
    const registrations = db.collection(collections.businessRegistrations);
    const registrationRef = registrations.doc(businessRef.id);
    const [businessSnapshot, applicationSnapshot, registrationSnapshot, legacyRegistration, kycSnapshot] = await Promise.all([
      transaction.get(businessRef),
      transaction.get(applicationRef),
      transaction.get(registrationRef),
      transaction.get(registrations.doc(uid)),
      transaction.get(kycRef),
    ]);
    if (
      businessSnapshot.exists &&
      businessSnapshot.data().ownerUid != null &&
      businessSnapshot.data().ownerUid !== uid
    ) {
      throw new HttpsError(
        "permission-denied",
        "The existing business record is not owned by this account.",
      );
    }
    if (profileUpdate && (
      !existingMapping ||
      businessRef.id !== registration.businessRegistrationId ||
      businessSnapshot.get("ownerUid") !== uid ||
      businessReviewStatus(businessSnapshot.data() ?? {}) !== "approved"
    )) {
      throw new HttpsError("failed-precondition", "This approved business is no longer available for editing.");
    }
    if (businessSnapshot.exists) {
      const existingBusiness = businessSnapshot.data();
      const reviewStatus = businessReviewStatus(existingBusiness);
      if (reviewStatus === "pending" && !profileUpdate) {
        return {businessId: businessRef.id, existing: existingBusiness};
      }
      if (reviewStatus === "approved" && !profileUpdate) {
        throw new HttpsError(
          "already-exists",
          "This account already owns an approved business. Refresh business access instead.",
        );
      }
      if (reviewStatus === "suspended") {
        throw new HttpsError(
          "failed-precondition",
          "This business workspace is suspended. Contact Subberry support.",
        );
      }
      if ((reviewStatus === "corrections_requested" ||
          (reviewStatus === "rejected" && request.data.registrationRevision != null)) &&
          (request.data.registrationRevision ?? null) !== (existingBusiness.registrationRevision ?? null)) {
        throw new HttpsError("failed-precondition", "Open the latest application before resubmitting.");
      }
      if ((reviewStatus === "withdrawn" || resumeWithdrawn) &&
          (reviewStatus !== "withdrawn" || !resumeWithdrawn ||
            (request.data.registrationRevision ?? null) !== (existingBusiness.registrationRevision ?? null))) {
        throw new HttpsError("failed-precondition", "Open the withdrawn application again before resubmitting.");
      }
    }
    for (const kind of draftKinds) {
      if (!draftPaths.has(kind) || draft.get(`attachments.${kind}.path`) !== draftPaths.get(kind)) {
        throw new HttpsError("failed-precondition", "A saved KYC document changed. Reopen registration and try again.");
      }
    }

    const detailsRef = db.collection(collections.businessDetails).doc(businessRef.id);
    const savedDetails = await transaction.get(detailsRef);
    const previousApplication = applicationSnapshot.data();
    const details = preserveSavedRegistrationFields(
      request.data, registration, savedDetails.data(),
      previousApplication?.ownerUid === uid ? previousApplication : undefined,
    );
    const publicFields = publicRegistrationFields(registration, savedLogo);
    if (profileUpdate) {
      if (businessSnapshot.get("profileEditStatus") === "pending" ||
          (businessSnapshot.get("registrationRevision") ?? null) !== (request.data.registrationRevision ?? null)) {
        throw new HttpsError("failed-precondition", "Reload the business before submitting an edit request.");
      }
      const editRef = db.collection(collections.businessProfileEditRequests).doc(businessRef.id);
      transaction.create(editRef, {
        ownerUid: uid,
        revision,
        registrationRevision: businessSnapshot.get("registrationRevision") ?? null,
        createdAt: FieldValue.serverTimestamp(),
        draftUpdatedAt: draft.updateTime ?? null,
        publicFields,
        details,
        ownerEmail: ownerEmail ?? registration.contactEmail,
        documents: kyc.records,
        kycDetails,
      });
      transaction.update(businessRef, {profileEditStatus: "pending"});
      recordVerificationNotice(transaction, businessRef, "business_edit", "pending");
      return {
        businessId: businessRef.id,
        profileEdit: {...businessSnapshot.data(), profileEditStatus: "pending"},
      };
    }
    transaction.set(
      businessRef,
      {
        ...publicFields,
        ownerName: FieldValue.delete(),
        ownerEmail: FieldValue.delete(),
        registeredAddress: FieldValue.delete(),
        gstin: FieldValue.delete(),
        ownerUid: uid,
        published: false,
        status: "pending",
        approvalStatus: "pending",
        verificationStatus: "pending",


        isBusinessApplication: true,
        registrationRevision: revision,
        rejectionReason: FieldValue.delete(),
        // The review queue orders by createdAt and excludes records without it.
        ...(businessSnapshot.get("createdAt") == null ? {
          createdAt: FieldValue.serverTimestamp(),
        } : {}),
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    transaction.set(
      applicationRef,
      {
        businessId: businessRef.id,
        ownerUid: uid,
        ownerEmail: ownerEmail ?? registration.contactEmail,
        ownerName: registration.ownerName,
        registeredAddress: registration.registeredAddress,
        gstin: details.gstin,
        ...(registration.businessRegistrationId ? {
          businessRegistrationId: reservation.exists ? businessRef.id : registration.businessRegistrationId,
          pan: details.pan,
        } : {}),
        kycDocuments: FieldValue.delete(),
        kycDetails: FieldValue.delete(),
        createdAt:
          applicationSnapshot.get("createdAt") ?? FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    const previousKycDetails = applicationSnapshot.get("kycDetails");
    const {bankDetails: previousBankDetails, ...previousKycProfile} =
      previousKycDetails ?? {};
    const submittedBankDetails = bankDetails ?? previousBankDetails;
    const hasBankDetails = Object.values(submittedBankDetails ?? {}).some(Boolean);
    const documentsByKind = new Map([
      ...(kycSnapshot.get("kycDocuments") ?? []),
      ...kyc.records,
    ].map((record) => [record.kind, record]));
    const kycRecord = {
      businessId: businessRef.id,
      kycDocuments: [...documentsByKind.values()],
      pendingBankDetails: hasBankDetails ? submittedBankDetails : FieldValue.delete(),
      ...(bankDetails || previousKycDetails ? {
        kycDetails: {
          ...(bankDetails ? kycDetails : previousKycProfile),
          businessId: businessRef.id,
        },
      } : {}),
    };
    transaction.set(kycRef, kycRecord, {mergeFields: Object.keys(kycRecord)});
    transaction.set(
      detailsRef,
      businessDetailsData(businessRef.id, details),
    );
    transaction.set(
      mappingRef,
      {
        userId: uid,
        businessId: businessRef.id,
        businessRole: "owner",
        verificationStatus: "pending",
        createdAt: existingMapping?.createdAt ?? FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
    transaction.set(registrationRef, {
      ...(!registrationSnapshot.exists ? {
        mobile: legacyRegistration.get("mobile") ?? registration.phone,
        username: userRecord.displayName?.trim() || legacyRegistration.get("username") || "",
      } : {}),
      ...(!registrationSnapshot.exists || deviceAccount ? {
        email: ownerEmail ?? legacyRegistration.get("email") ?? registration.contactEmail,
      } : {}),
      businessName: registration.name,
      category: registration.category,
      businessId: businessRef.id,
      userId: FieldValue.delete(),
      ...(details.pan ? {pan: details.pan} : {}),
    }, {merge: true});
    transaction.delete(draftRef);
    transaction.delete(db.collection(collections.bankVerificationRequests).doc(businessRef.id));
    recordVerificationNotice(transaction, businessRef, "business", "pending");
    return {
      businessId: businessRef.id,
      registration: details,
      draftFiles: Object.values(draft.get("attachments") ?? {}).filter(Boolean),
    };
  }).catch(async (error) => {
    // A domain rejection aborts the transaction. Keep files on ambiguous
    // infrastructure errors in case Firestore already committed the links.
    if (error instanceof HttpsError) {
      await kyc.remove();
      await savedLogo?.remove();
    }
    throw error;
  });
  if (result.existing) {
    await Promise.allSettled([kyc.remove(), savedLogo?.remove()]);
    return workspaceResponse("pending", result.businessId, result.existing);
  }
  if (result.profileEdit) {
    return workspaceResponse("approved", result.businessId, result.profileEdit);
  }
  await Promise.allSettled(result.draftFiles.map(({path}) =>
    getStorage().bucket().file(path).delete({ignoreNotFound: true}),
  ));
  return workspaceResponse(
    "pending",
    result.businessId,
    {
      ...result.registration,
      verificationStatus: "pending",
      approvalStatus: "pending",
      registrationRevision: revision,
    },
    undefined,
    result.registration,
  );
}

async function withdrawBusinessApplication(request) {
  const uid = requireUid(request);
  const businessId = request.data?.businessId;
  const registrationRevision = request.data?.registrationRevision ?? null;
  if (typeof businessId !== "string" || !businessId.trim() || businessId.includes("/") ||
      (registrationRevision !== null && typeof registrationRevision !== "string")) {
    throw new HttpsError("invalid-argument", "Choose the pending business application.");
  }
  const businessRef = db.collection(collections.businesses).doc(businessId);
  const mappingRef = db.collection(collections.businessUsers).doc(uid);
  return db.runTransaction(async (transaction) => {
    const [businessSnapshot, ownerMapping] = await Promise.all([
      transaction.get(businessRef), transaction.get(mappingRef),
    ]);
    const business = businessSnapshot.data();
    const mapping = ownerMapping.data();
    if (business?.ownerUid !== uid || mapping?.businessId !== businessId ||
        mapping.businessRole !== "owner" || (mapping.userId != null && mapping.userId !== uid)) {
      throw new HttpsError("permission-denied", "Only the owner can withdraw this application.");
    }
    const status = businessReviewStatus(business);
    if (business.isBusinessApplication !== true ||
        (business.registrationRevision ?? null) !== registrationRevision ||
        !["pending", "withdrawn"].includes(status)) {
      throw new HttpsError("failed-precondition", "Only the current pending application can be withdrawn.");
    }
    if (status === "withdrawn") return withdrawnWorkspace(businessId, business);
    const withdrawn = {
      status: "withdrawn",
      approvalStatus: "withdrawn",
      verificationStatus: "withdrawn",
      published: false,
    };
    transaction.update(businessRef, {
      ...withdrawn,
      withdrawnAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    transaction.update(mappingRef, {
      verificationStatus: "withdrawn",
      updatedAt: FieldValue.serverTimestamp(),
    });
    recordVerificationNotice(transaction, businessRef, "business", "withdrawn");
    return withdrawnWorkspace(businessId, {...business, ...withdrawn});
  });
}

async function reviewBusinessApplication(request) {
  const uid = requireBusinessReviewAdmin(request);
  const reviewer = await auth.getUser(uid);
  if (reviewer.disabled || !hasBusinessReviewAdminClaims(reviewer.customClaims)) {
    throw new HttpsError("permission-denied", "Business verification administrator access is required.");
  }
  const businessId = request.data?.businessId;
  const decision = request.data?.decision;
  const reason =
    typeof request.data?.reason === "string"
      ? request.data.reason.trim().slice(0, 1000)
      : "";
  const registrationRevision = request.data?.registrationRevision;
  const profileEditRevision = request.data?.profileEditRevision;
  if (
    typeof businessId !== "string" ||
    !businessId.trim() ||
    businessId.includes("/") ||
    !["approved", "rejected", "corrections_requested", "suspended"].includes(decision)
  ) {
    throw new HttpsError("invalid-argument", "Choose a valid business review decision.");
  }
  const requiresRemarks = ["rejected", "corrections_requested"].includes(decision);
  if (requiresRemarks && !reason) {
    throw new HttpsError(
      "invalid-argument",
      "Provide remarks for the business owner.",
    );
  }

  const businessRef = db.collection(collections.businesses).doc(businessId);
  const businessSnapshot = await businessRef.get();
  if (!businessSnapshot.exists) {
    throw new HttpsError("not-found", "The business registration was not found.");
  }
  const business = businessSnapshot.data();
  const ownerUid = business.ownerUid;
  if (typeof ownerUid !== "string" || !ownerUid) {
    throw new HttpsError(
      "failed-precondition",
      "The business registration has no verified owner UID.",
    );
  }
  const ownerMappingRef = db.collection(collections.businessUsers).doc(ownerUid);
  const bankRequestRef = db.collection(collections.bankVerificationRequests).doc(businessId);
  const editRef = db.collection(collections.businessProfileEditRequests).doc(businessId);
  const approved = decision === "approved";
  const filesToRemove = await db.runTransaction(async (transaction) => {
    const suspendedEditPaths = [];
    const [currentBusiness, ownerMapping, suspendedBankRequest] = await Promise.all([
      transaction.get(businessRef),
      transaction.get(ownerMappingRef),
      decision === "suspended" ? transaction.get(bankRequestRef) : null,
    ]);
    if (
      !currentBusiness.exists ||
      currentBusiness.data().ownerUid !== ownerUid ||
      !ownerMapping.exists ||
      ownerMapping.data().businessId !== businessId ||
      ownerMapping.data().businessRole !== "owner" ||
      (ownerMapping.data().userId != null &&
        ownerMapping.data().userId !== ownerUid)
    ) {
      throw new HttpsError(
        "failed-precondition",
        "The business owner mapping could not be verified.",
      );
    }
    const currentRevision = currentBusiness.get("registrationRevision");
    const status = businessReviewStatus(currentBusiness.data());
    if (profileEditRevision != null) {
      const edit = (await transaction.get(editRef)).data();
      if (typeof profileEditRevision !== "string" || !edit ||
          edit.revision !== profileEditRevision || edit.ownerUid !== ownerUid ||
          edit.registrationRevision !== (currentRevision ?? null) ||
          currentBusiness.get("profileEditStatus") !== "pending" ||
          status !== "approved" || decision === "suspended") {
        throw new HttpsError("failed-precondition", "Reload the latest business edit request.");
      }
      const paths = [];
      const category = normalizeBusinessCategory(edit.publicFields.category) ?? "More";
      if (approved) {
        const kycRef = db.collection(collections.businessKyc).doc(businessId);
        const draftRef = db.collection(collections.businessApplicationDrafts).doc(ownerUid);
        const [kycSnapshot, draft] = await transaction.getAll(kycRef, draftRef);
        const documents = new Map([
          ...(kycSnapshot.get("kycDocuments") ?? []),
          ...edit.documents,
        ].map((record) => [record.kind, record]));
        const kycFields = {
          businessId,
          kycDocuments: [...documents.values()],
          kycDetails: {...kycSnapshot.get("kycDetails"), ...edit.kycDetails, businessId},
        };
        transaction.set(kycRef, kycFields, {mergeFields: Object.keys(kycFields)});
        transaction.set(db.collection(collections.businessDetails).doc(businessId),
          businessDetailsData(businessId, {...edit.details, category}));
        transaction.set(businessRef.collection(collections.privateBusinessRecords).doc(documentPaths.businessApplication), {
          businessId,
          ownerUid,
          ownerEmail: edit.ownerEmail,
          ownerName: edit.details.ownerName,
          registeredAddress: edit.details.registeredAddress,
          gstin: edit.details.gstin,
          pan: edit.details.pan,
          updatedAt: FieldValue.serverTimestamp(),
        }, {merge: true});
        transaction.set(db.collection(collections.businessRegistrations).doc(businessId), {
          businessName: edit.details.name,
          category,
          ...(edit.details.pan ? {pan: edit.details.pan} : {}),
        }, {merge: true});
        if (draft.exists && edit.draftUpdatedAt && draft.updateTime?.isEqual(edit.draftUpdatedAt)) {
          transaction.delete(draftRef);
          const prefix = `business-drafts/${encodeURIComponent(ownerUid)}/`;
          paths.push(...Object.values(draft.get("attachments") ?? {})
            .map((attachment) => attachment?.path)
            .filter((path) => typeof path === "string" && path.startsWith(prefix)));
        }
      } else {
        paths.push(...edit.documents.map(({path}) => path), edit.publicFields.logoPath);
      }
      transaction.update(businessRef, {
        ...(approved ? {...edit.publicFields, category} : {}),
        profileEditStatus: approved ? FieldValue.delete() : decision,
        updatedAt: FieldValue.serverTimestamp(),
      });
      transaction.delete(editRef);
      transaction.create(db.collection(collections.adminAuditLogs).doc(), {
        action: `business_profile_edit_${decision}`,
        businessId, ownerUid, actorUid: uid, actorRole: reviewer.customClaims.role,
        reason, profileEditRevision, createdAt: FieldValue.serverTimestamp(),
      });
      recordVerificationNotice(transaction, businessRef, "business_edit", decision, reason);
      return paths;
    }
    if (decision === "suspended" && currentBusiness.get("profileEditStatus") === "pending") {
      const edit = (await transaction.get(editRef)).data();
      transaction.delete(editRef);
      transaction.update(businessRef, {profileEditStatus: FieldValue.delete()});
      if (edit) {
        suspendedEditPaths.push(...edit.documents.map(({path}) => path), edit.publicFields.logoPath);
      }
    }
    if (decision !== "suspended" && (
      (currentRevision && currentRevision !== registrationRevision) ||
      ((currentRevision || currentBusiness.get("isBusinessApplication") === true) && status !== "pending")
    )) {
      throw new HttpsError("failed-precondition", "Reload the latest application before reviewing it.");
    }
    let restoredBankApproval = false;
    if (approved && currentRevision) {
      const kycRef = db.collection(collections.businessKyc).doc(businessId);
      const [kycSnapshot, previousBank] = await Promise.all([
        transaction.get(kycRef),
        currentBusiness.get("reviewedAt") != null
          ? previousBankApproval(businessRef, currentBusiness.data(), transaction)
          : null,
      ]);
      const pendingBankDetails = kycSnapshot.get("pendingBankDetails");
      if (previousBank) {
        restoredBankApproval = true;
        transaction.update(previousBank.payment.ref, {
          registrationRevision: currentRevision,
          ...(previousBank.payment.get("summaryReviewStatus") === "pending" ? {
            summaryReviewStatus: FieldValue.delete(),
            summaryReviewMessage: FieldValue.delete(),
          } : {}),
        });
        transaction.update(previousBank.summary.ref, {registrationRevision: currentRevision});
      }
      if (pendingBankDetails) {
        transaction.set(db.collection(collections.bankDetails).doc(businessId), pendingBankDetails);
        transaction.update(kycRef, {pendingBankDetails: FieldValue.delete()});
      }
    }
    transaction.update(businessRef, {
      status: approved ? "active" : decision,
      approvalStatus: decision,
      verificationStatus: decision,


      published: approved,
      rejectionReason: requiresRemarks ? reason : FieldValue.delete(),
      reviewedByUid: uid,
      reviewedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    transaction.update(ownerMappingRef, {
      verificationStatus: decision,
      updatedAt: FieldValue.serverTimestamp(),
    });
    if (suspendedBankRequest?.exists) {
      transaction.delete(bankRequestRef);
      transaction.delete(businessRef.collection(collections.businessVerification).doc(documentPaths.paymentVerification));
    }
    const auditRef = db.collection(collections.adminAuditLogs).doc();
    transaction.create(auditRef, {
      action: `business_registration_${decision}`,
      businessId,
      ownerUid,
      actorUid: uid,
      actorRole: reviewer.customClaims.role,
      reason,
      createdAt: FieldValue.serverTimestamp(),
    });
    if (status !== decision) {
      recordVerificationNotice(transaction, businessRef,
        restoredBankApproval ? "business_edit" : "business", decision, reason);
    }
    return suspendedEditPaths;
  });
  if (filesToRemove) {
    await Promise.allSettled(filesToRemove.filter(Boolean).map((path) =>
      getStorage().bucket().file(path).delete({ignoreNotFound: true}),
    ));
  }
  return {status: decision, businessId};
}

async function listBusinessApplications(request) {
  requireBusinessReviewAdmin(request);
  const [pending, edits] = await Promise.all([
    db.collection(collections.businesses)
      .where("isBusinessApplication", "==", true).where("status", "==", "pending")
      .orderBy("createdAt", "desc").limit(50).get(),
    db.collection(collections.businessProfileEditRequests)
      .orderBy("createdAt", "desc").limit(50).get(),
  ]);
  const applications = await Promise.all([
    ...pending.docs.map(async (businessSnapshot) => {
      const [
        applicationSnapshot,
        kycSnapshot,
        detailsSnapshot,
        bankSnapshot,
      ] = await Promise.all([
        businessSnapshot.ref.collection(collections.privateBusinessRecords).doc(documentPaths.businessApplication).get(),
        db.collection(collections.businessKyc).doc(businessSnapshot.id).get(),
        db.collection(collections.businessDetails).doc(businessSnapshot.id).get(),
        db.collection(collections.bankDetails).doc(businessSnapshot.id).get(),
      ]);
      const application = businessApplicationData(
        businessSnapshot.id,
        businessSnapshot.data(),
        applicationSnapshot.exists ? applicationSnapshot.data() : {},
        kycSnapshot.exists ? kycSnapshot.data() : {},
        detailsSnapshot.exists ? detailsSnapshot.data() : {},
        bankSnapshot.exists ? bankSnapshot.data() : {},
      );
      const legacyEdit = businessSnapshot.get("reviewedAt") != null &&
        await previousBankApproval(businessSnapshot.ref, businessSnapshot.data(), db);
      return {...application, ...(legacyEdit ? {isProfileEdit: true} : {})};
    }),
    ...edits.docs.map(async (snapshot) => {
      const edit = snapshot.data();
      const [business, kyc] = await db.getAll(
        db.collection(collections.businesses).doc(snapshot.id),
        db.collection(collections.businessKyc).doc(snapshot.id),
      );
      if (businessReviewStatus(business.data() ?? {}) !== "approved" ||
          business.get("profileEditStatus") !== "pending" || business.get("ownerUid") !== edit.ownerUid) return null;
      return {
        ...businessApplicationData(
          snapshot.id,
          {...business.data(), ...edit.publicFields, createdAt: edit.createdAt},
          {...edit.details, ownerEmail: edit.ownerEmail},
          {
            kycDetails: {...kyc.get("kycDetails"), ...edit.kycDetails},
            kycDocuments: [...new Map([
              ...(kyc.get("kycDocuments") ?? []), ...edit.documents,
            ].map((document) => [document.kind, document])).values()],
          },
        ),
        isProfileEdit: true,
        profileEditRevision: edit.revision,
      };
    }),
  ]);
  return {applications: applications.filter(Boolean)
    .sort((a, b) => (b.createdAt ?? "").localeCompare(a.createdAt ?? ""))};
}

module.exports = {
  businessDetails: onCall({region: "asia-south1"}, saveBusinessDetailsDraft),
  saveBusinessDetailsDraft: onCall({region: "asia-south1"}, saveBusinessDetailsDraft),
  resolveBusinessWorkspace: onCall(
    {region: "asia-south1"},
    traceRegistration("resolveBusinessWorkspace", resolveBusinessWorkspace),
  ),
  viewBusinessKycDocument: onCall(
    {region: "asia-south1"},
    traceRegistration("viewBusinessKycDocument", viewBusinessKycDocument),
  ),
  registerBusinessApplication: onCall(
    {region: "asia-south1", memory: "512MiB", concurrency: 2},
    traceRegistration("registerBusinessApplication", registerBusinessApplication),
  ),
  withdrawBusinessApplication: onCall(
    {region: "asia-south1"},
    traceRegistration("withdrawBusinessApplication", withdrawBusinessApplication),
  ),
  reviewBusinessApplication: onCall(
    {region: "asia-south1"},
    traceRegistration("reviewBusinessApplication", reviewBusinessApplication),
  ),
  listBusinessApplications: onCall(
    {region: "asia-south1"},
    traceRegistration("listBusinessApplications", listBusinessApplications),
  ),
  hasBusinessReviewAdminClaims,
  canReviewerViewBusinessKyc,
  businessApplicationData,
  businessReviewStatus,
  hasPreviousBankApproval,
  parseBusinessRegistration,
  parseBusinessLogo,
  parseKycDetails,
  savedOwnerKycDetails,
  savedOwnerKycDocuments,
  registrationDetailsWithFallback,
  publicBusinessData,
  workspaceResponse,
};
