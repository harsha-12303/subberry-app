const assert = require("node:assert/strict");
const {randomUUID} = require("node:crypto");

const project = "demo-account-portal";
const auth = "http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1";
const functions = "http://127.0.0.1:5001/" + project + "/asia-south1";
const firestore = "http://127.0.0.1:8080/v1/projects/" + project + "/databases/(default)/documents";
const documentRoot = "projects/" + project + "/databases/(default)/documents";
const storage = "http://127.0.0.1:9199/v0/b/" + project + ".appspot.com/o/";
const runId = randomUUID();
const password = "emulator-only-password";

async function request(url, token, body, expected = 200) {
  const method = body === undefined ? "GET" : "POST";
  let response;
  try {
    response = await fetch(url, {
      method,
      headers: {
        "Content-Type": "application/json",
        Connection: "close",
        ...(token && {Authorization: "Bearer " + token}),
      },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
  } catch (cause) {
    const endpoint = new URL(url);
    throw new Error(`Emulator request failed: ${method} ${endpoint.origin}${endpoint.pathname}`, {cause});
  }
  const result = await response.json();
  const message = url + " " + JSON.stringify(result.error ?? {});
  if (Array.isArray(expected)) assert.ok(expected.includes(response.status), message);
  else assert.equal(response.status, expected, message);
  return result;
}

async function callable(name, account, data = {}, expected = 200) {
  const result = await request(functions + "/" + name, account.idToken, {data}, expected);
  return result.result;
}

async function waitForNotice(url, account, type) {
  for (let attempt = 0; attempt < 30; attempt++) {
    const notices = await request(url, account.idToken);
    const notice = notices.documents?.find((doc) => doc.fields.type.stringValue === type);
    if (notice) return notice;
    await new Promise((resolve) => setTimeout(resolve, 500));
  }
  throw new Error("Timed out waiting for customer notice " + type);
}

const credentials = (role) => ({
  email: role === "owner" ? "owner-" + runId + "@device.subberry.example" : role + "." + runId + "@example.com",
  password, returnSecureToken: true,
});
const signUp = (role) => request(auth + "/accounts:signUp?key=demo-key", null, credentials(role));
const signIn = (role) => request(auth + "/accounts:signInWithPassword?key=demo-key", null, credentials(role));

async function setClaims(account, claims) {
  await request(auth + "/projects/" + project + "/accounts:update", "owner", {
    localId: account.localId, customAttributes: JSON.stringify(claims),
  });
}

function commit(account, path, fields, expected) {
  return request(firestore + ":commit", account.idToken, {
    writes: [{
      update: {name: documentRoot + "/" + path, fields},
      updateTransforms: [{fieldPath: "updatedAt", setToServerValue: "REQUEST_TIME"}],
    }],
  }, expected);
}

const string = (stringValue) => ({stringValue});
const integer = (value) => ({integerValue: String(value)});
const bankAccount = {
  accountHolderName: "Sample Owner", bankName: "Sample Bank",
  accountNumber: "001234567890", confirmAccountNumber: "001234567890", ifsc: "HDFC0000053",
  upiId: "sample.owner@bank",
};
const pdf = Buffer.from("%PDF-1.7 test").toString("base64");
const logo = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jM1gAAAAASUVORK5CYII=";

async function checkProfileEdits() {
  let owner = await signUp("edit-owner");
  const reviewerAccount = await signUp("edit-reviewer");
  await setClaims(reviewerAccount, {role: "Business Verification Admin", isActive: true});
  const reviewer = await signIn("edit-reviewer");
  const adminAccount = await signUp("edit-bank-admin");
  await setClaims(adminAccount, {role: "Super Admin", isActive: true});
  const admin = await signIn("edit-bank-admin");
  const {businessId} = await callable("resolveBusinessWorkspace", owner);
  const original = {businessRegistrationId: businessId, businessName: "Approved business"};
  const {registrationRevision} = await callable("registerBusinessApplication", owner, original);
  await callable("reviewBusinessApplication", reviewer, {businessId, registrationRevision, decision: "approved"});
  await callable("resolveBusinessWorkspace", owner);
  owner = await signIn("edit-owner");
  await callable("verifyBusinessBankAccount", owner, {businessId, ...bankAccount});
  const bankReview = (await callable("listBusinessBankReviews", admin)).requests.find((item) => item.businessId === businessId);
  await callable("reviewBusinessBankAccount", admin, {...bankReview, decision: "approved"});
  const loadBank = async () => (await callable("loadOwnBusinessBankAccount", owner, {businessId})).accountSummary;
  const approvedBank = await loadBank();
  assert.equal(approvedBank.accountNumberLast4, "7890");

  const input = {...original, businessName: "Proposed name", registrationRevision, profileUpdate: true};
  await callable("saveBusinessRegistrationDraft", owner, {
    registration: {...original, businessName: input.businessName},
  });
  const edit = await callable("registerBusinessApplication", owner, input);
  assert.equal(edit.status, "approved");
  assert.equal(edit.profileEditStatus, "pending");
  assert.equal(edit.business.name, original.businessName);
  await callable("registerBusinessApplication", owner, input, 400);
  assert.deepEqual(await loadBank(), approvedBank);
  assert.equal((await request(firestore + "/businesses/" + businessId, null)).fields.published.booleanValue, true);
  await request(firestore + "/businessProfileEditRequests/" + businessId, owner.idToken, undefined, 403);
  await request(firestore + "/businessProfileEditRequests/" + businessId, reviewer.idToken, undefined, 403);
  const inQueue = async () => (await callable("listBusinessApplications", reviewer))
    .applications.find((item) => item.businessId === businessId);
  const editQueue = await request(firestore + ":runQuery", reviewer.idToken, {
    structuredQuery: {
      from: [{collectionId: "businesses"}],
      where: {fieldFilter: {field: {fieldPath: "profileEditStatus"}, op: "EQUAL", value: string("pending")}},
    },
  });
  assert.ok(editQueue.some((result) => result.document?.name.endsWith("/" + businessId)));
  let item = await inQueue();
  assert.equal(item.isProfileEdit, true);
  assert.equal(item.name, input.businessName);
  await callable("reviewBusinessApplication", reviewer, {businessId, registrationRevision, decision: "approved"}, 400);
  await callable("reviewBusinessApplication", reviewer, {
    businessId, profileEditRevision: item.profileEditRevision, decision: "rejected", reason: "Use the verified name.",
  });
  assert.equal((await callable("resolveBusinessWorkspace", owner)).business.name, original.businessName);
  assert.deepEqual(await loadBank(), approvedBank);
  assert.equal(await inQueue(), undefined);

  await callable("registerBusinessApplication", owner, input);
  const previousItem = item;
  item = await inQueue();
  assert.notEqual(item.profileEditRevision, previousItem.profileEditRevision);
  await callable("reviewBusinessApplication", reviewer, {
    businessId, profileEditRevision: previousItem.profileEditRevision, decision: "approved",
  }, 400);
  await callable("reviewBusinessApplication", reviewer, {
    businessId, profileEditRevision: item.profileEditRevision, decision: "approved",
  });
  const updated = await callable("resolveBusinessWorkspace", owner);
  assert.equal(updated.business.name, input.businessName);
  assert.equal(updated.registrationRevision, registrationRevision);
  assert.equal(updated.profileEditStatus, undefined);
  assert.deepEqual(await loadBank(), approvedBank);

  // Reproduce an edit submitted before profile edit requests existed.
  const legacyRevision = randomUUID();
  const legacyFields = {
    registrationRevision: string(legacyRevision),
    status: string("pending"), approvalStatus: string("pending"),
    verificationStatus: string("pending"), published: {booleanValue: false},
  };
  await request(firestore + ":commit", "owner", {writes: [{
    update: {name: documentRoot + "/businesses/" + businessId, fields: legacyFields},
    updateMask: {fieldPaths: Object.keys(legacyFields)},
  }]});
  assert.equal((await callable("resolveBusinessWorkspace", owner)).profileEditStatus, "legacy_pending");
  assert.equal((await inQueue()).isProfileEdit, true);
  assert.deepEqual(await loadBank(), approvedBank);
  await callable("reviewBusinessApplication", reviewer, {
    businessId, registrationRevision: legacyRevision, decision: "approved",
  });
  assert.equal((await callable("resolveBusinessWorkspace", owner)).status, "approved");
  assert.deepEqual(await loadBank(), approvedBank);
  console.log("Passed business edit review, private proposals, preserved bank verification and legacy recovery.");
}

async function check() {
  const draftOwner = await signUp("draft-reset");
  await callable("saveBusinessRegistrationDraft", draftOwner, {
    registration: {businessName: "Draft to clear"},
    kycDetails: {accountNumber: "0001234567"},
    attachment: {kind: "pan", name: "pan.pdf", bytes: pdf},
  });
  await callable("saveBusinessRegistrationDraft", draftOwner, {
    attachment: {kind: "logo", name: "logo.png", bytes: logo},
  });
  const clear = await callable("saveBusinessRegistrationDraft", draftOwner, {clearDraft: true});
  assert.equal(clear.cleared, true);
  const reopened = await callable("loadBusinessRegistrationDraft", draftOwner, {files: true});
  assert.equal(reopened.cleared, true);
  assert.deepEqual(reopened.registration, {});
  assert.deepEqual(reopened.kycDetails, {});
  assert.deepEqual(reopened.attachments, {});
  await callable("saveBusinessRegistrationDraft", draftOwner, {registration: {businessName: "New draft"}});
  const next = await callable("loadBusinessRegistrationDraft", draftOwner, {files: true});
  assert.deepEqual(next.registration, {businessName: "New draft"});
  assert.deepEqual(next.attachments, {});

  let owner = await signUp("owner");
  const workspace = await callable("resolveBusinessWorkspace", owner, {summaryOnly: true});
  assert.equal(workspace.status, "registration_required");
  assert.equal(workspace.hasDraft, false);
  const id = workspace.businessId;
  assert.equal((await callable("loadBusinessRegistrationDraft", owner)).exists, false);
  await request(firestore + "/businesses/" + id, "owner", undefined, 404);
  // Older drafts can contain files that are no longer accepted for new uploads.
  const legacyAttachment = (name) => ({mapValue: {fields: {
    name: string(name), path: string("business-drafts/" + owner.localId + "/" + name),
  }}});
  await commit({idToken: "owner"}, "businessApplicationDrafts/" + owner.localId, {
    attachments: {mapValue: {fields: {
      gst: legacyAttachment("gst.tiff"), ownerIdentity: legacyAttachment("identity.tiff"),
    }}},
  });

  await callable("saveBusinessRegistrationDraft", owner, {
    attachment: {kind: "pan", name: "pan.pdf", bytes: "dGVzdA=="},
  }, 400);
  await callable("saveBusinessRegistrationDraft", owner, {
    attachment: {kind: "unknown", name: "unknown.pdf", bytes: pdf},
  }, 400);

  const registration = {
    businessName: "Sample Company", category: "Dining", businessRegistrationId: id,
    pan: "ABCDE1234F", businessEmail: "business@example.com", businessPhone: "+919876543210",
    ownerName: "Sample Owner", registeredAddress: "1 Sample Street", country: "India",
    operatingAddress: "1 Sample Street", gstin: "36ABCDE1234F1Z7", businessRegistrationNumber: "BR-123",
  };
  const kycDetails = {
    username: "Sample Owner", email: "business@example.com", mobile: "+919876543210",
    line1: "1 Sample Street", city: "Hyderabad", state: "Telangana", pincode: "500001",
    bankName: "Sample Bank", accountNumber: "0001234567", ifsc: "ABCD0123456", merchantId: "merchant-1",
  };
  await callable("saveBusinessRegistrationDraft", owner, {
    traceId: runId.replaceAll("-", ""),
    registration: {
      businessName: registration.businessName,
      city: "Hyderabad", state: "Telangana", postalCode: "500001",
    },
    kycDetails,
    attachment: {kind: "pan", name: "pan.pdf", bytes: pdf},
  });
  owner = await signIn("owner");
  const resume = await callable("resolveBusinessWorkspace", owner, {summaryOnly: true});
  assert.equal(resume.businessId, id);
  assert.equal(resume.hasDraft, true);
  const draft = await callable("loadBusinessRegistrationDraft", owner, {files: true});
  assert.equal(draft.registration.businessName, registration.businessName);
  assert.equal(draft.registration.city, "Hyderabad");
  assert.equal(draft.registration.state, "Telangana");
  assert.equal(draft.registration.postalCode, "500001");
  assert.equal(draft.kycDetails.city, kycDetails.city);
  assert.equal(draft.kycDetails.accountNumber, kycDetails.accountNumber);
  assert.equal(draft.attachments.pan.bytes, pdf);
  assert.deepEqual(draft.pdfReplacements.sort(), ["gst", "ownerIdentity"]);
  assert.equal(draft.attachments.gst, undefined);
  assert.equal(draft.attachments.ownerIdentity, undefined);
  await callable("saveBusinessRegistrationDraft", owner, {
    attachment: {kind: "ownerIdentity", name: "representative.pdf", bytes: pdf},
  });
  const draftMetadata = await callable("loadBusinessRegistrationDraft", owner, {
    files: true, documentMetadataOnly: true,
  });
  assert.deepEqual(draftMetadata.draftDocumentNames, {pan: "pan.pdf", ownerIdentity: "representative.pdf"});
  assert.deepEqual(draftMetadata.attachments, {});
  assert.deepEqual(draftMetadata.pdfReplacements, ["gst"]);
  const privateDraft = await request(firestore + "/businessApplicationDrafts/" + owner.localId, "owner");
  const panPath = privateDraft.fields.attachments.mapValue.fields.pan.mapValue.fields.path.stringValue;
  await request(storage + encodeURIComponent(panPath) + "?alt=media", owner.idToken, undefined, 403);
  await request(firestore + "/businessApplicationDrafts/" + owner.localId, owner.idToken, undefined, 403);

  const submission = {
    ...registration, kycDetails, logo: {name: "logo.png", bytes: logo},
    kycDocuments: {pan: pdf, registration: pdf},
  };
  await callable("registerBusinessApplication", owner, {
    ...submission, kycDocuments: {...submission.kycDocuments, gst: "dGVzdA=="},
  }, 400);
  await callable("registerBusinessApplication", owner, {
    ...submission, kycDocuments: {...submission.kycDocuments, unknown: pdf},
  }, 400);
  await callable("registerBusinessApplication", owner, {
    ...submission, draftKycDocumentKinds: ["authorization"],
  }, 400);
  const pending = await callable("registerBusinessApplication", owner, {
    ...submission, kycDocuments: {registration: pdf}, draftKycDocumentKinds: ["pan", "ownerIdentity"],
  });
  assert.equal(pending.status, "pending");
  assert.equal(pending.businessId, id);
  assert.equal((await callable("loadBusinessRegistrationDraft", owner)).exists, false);
  owner = await signIn("owner");
  assert.equal((await callable("resolveBusinessWorkspace", owner)).status, "pending");
  const beforeReview = await request(firestore + "/businesses/" + id, "owner");
  assert.equal(beforeReview.fields.published.booleanValue, false);
  assert.equal((await request(firestore + "/businesses/" + id, owner.idToken)).fields.status.stringValue, "pending");
  await request(firestore + "/businesses/" + id, null, undefined, 403);
  await callable("reviewBusinessApplication", owner, {businessId: id, decision: "approved"}, 403);

  const reviewer = await signUp("reviewer");
  await setClaims(reviewer, {role: "Business Verification Admin", isActive: true});
  const admin = await signIn("reviewer");
  const superAdminAccount = await signUp("super-admin");
  const detailsCollection = firestore + "/" + encodeURIComponent("Business details");
  const detailsDocument = detailsCollection + "/" + id;
  await setClaims(superAdminAccount, {role: "Super Admin"});
  const roleOnly = await signIn("super-admin");
  await request(detailsDocument, roleOnly.idToken, undefined, 403);
  await setClaims(superAdminAccount, {role: "Super Admin", isActive: true});
  const superAdmin = await signIn("super-admin");
  const details = await request(detailsDocument, superAdmin.idToken);
  assert.equal(details.fields.businessName.stringValue, registration.businessName);
  assert.ok((await request(detailsCollection, superAdmin.idToken)).documents.some(
    (details) => details.name.endsWith("/" + id),
  ));
  await request(firestore + "/businesses/" + id, superAdmin.idToken);
  await request(firestore + "/businesses/" + id + "/plans", superAdmin.idToken);
  await request(detailsDocument, owner.idToken, undefined, 403);
  await request(detailsDocument, admin.idToken, undefined, 403);
  await request(firestore + "/businesses/" + id + "/private/application", superAdmin.idToken);
  await commit(superAdmin, "Business details/" + id, {businessName: string("Unauthorized edit")}, 403);
  const kycRecordPath = firestore + "/" + encodeURIComponent("business kyc") + "/" + id;
  await request(kycRecordPath, superAdmin.idToken);
  await request(kycRecordPath, admin.idToken, undefined, 403);
  await request(firestore + "/users/" + owner.localId + "/expenses", superAdmin.idToken, undefined, 403);
  for (const collection of ["portalProfiles", "customers", "customerMemberships", "subscriptions", "transactions",
    "bankVerificationRequests", "customerMembershipPayments", "customerCatalog", "customerCatalogMetadata"]) {
    await request(firestore + "/" + collection, superAdmin.idToken);
  }
  const kycRecord = await request(kycRecordPath, "owner");
  const kycPath = kycRecord.fields.kycDocuments.arrayValue.values[0].mapValue.fields.path.stringValue;
  await request(storage + encodeURIComponent(kycPath) + "?alt=media", superAdmin.idToken, undefined, 403);
  const queue = await callable("listBusinessApplications", superAdmin);
  assert.deepEqual(new Set(queue.applications.find((item) => item.businessId === id).kycDocuments),
    new Set(["registration", "pan", "ownerIdentity"]));
  const missingDocument = {businessId: id, kind: "authorization"};
  await callable("viewBusinessKycDocument", superAdmin, missingDocument, 404);
  await setClaims(superAdminAccount, {role: "Super Admin", isActive: false});
  const inactiveSuperAdmin = await signIn("super-admin");
  await request(detailsDocument, inactiveSuperAdmin.idToken, undefined, 403);
  for (const collection of ["customerMembershipPayments", "customerCatalog", "customerCatalogMetadata"]) {
    await request(firestore + "/" + collection, inactiveSuperAdmin.idToken, undefined, 403);
    await request(firestore + "/" + collection, owner.idToken, undefined, 403);
  }
  await request(firestore + "/businesses/" + id, inactiveSuperAdmin.idToken, undefined, 403);
  await callable("viewBusinessKycDocument", inactiveSuperAdmin, missingDocument, 403);
  const withdrawal = {businessId: id, registrationRevision: pending.registrationRevision};
  assert.ok(withdrawal.registrationRevision);
  await callable("withdrawBusinessApplication", admin, withdrawal, 403);
  const withdrawn = await callable("withdrawBusinessApplication", owner, withdrawal);
  assert.equal(withdrawn.status, "registration_required");
  assert.equal(withdrawn.withdrawn, true);
  assert.equal((await callable("withdrawBusinessApplication", owner, withdrawal)).registrationRevision, pending.registrationRevision);
  assert.equal((await callable("resolveBusinessWorkspace", owner, {summaryOnly: true})).hasDraft, true);
  assert.equal((await request(firestore + "/businesses/" + id, "owner")).fields.status.stringValue, "withdrawn");
  assert.ok(!(await callable("listBusinessApplications", admin)).applications.some((item) => item.businessId === id));
  await callable("reviewBusinessApplication", admin, {...withdrawal, decision: "approved"}, 400);
  await callable("viewBusinessKycDocument", admin, {businessId: id, kind: "pan"}, 403);

  const withdrawnDraft = await callable("loadBusinessRegistrationDraft", owner, {files: true});
  assert.equal(withdrawnDraft.registration.businessName, registration.businessName);
  assert.equal(withdrawnDraft.kycDetails.accountNumber, kycDetails.accountNumber);
  assert.equal(withdrawnDraft.attachments.pan.bytes, pdf);
  const withdrawnMetadata = await callable("loadBusinessRegistrationDraft", owner, {
    files: true, documentMetadataOnly: true,
  });
  assert.deepEqual(withdrawnMetadata.draftDocumentNames, {});
  assert.ok(withdrawnMetadata.submittedDocuments.some(({kind}) => kind === "ownerIdentity"));
  assert.ok(withdrawn.business.imageUrl);
  await callable("saveBusinessRegistrationDraft", owner, {registration: {businessName: "Renamed Company"}});
  assert.equal((await callable("loadBusinessRegistrationDraft", owner, {files: true})).registration.businessName, "Renamed Company");
  await callable("registerBusinessApplication", owner, submission, 400);
  const resumed = await callable("registerBusinessApplication", owner, {
    ...submission, businessName: "Renamed Company", country: undefined,
    pan: undefined, gstin: undefined, businessRegistrationNumber: undefined, logo: undefined, kycDocuments: {},
    resumeWithdrawn: true, registrationRevision: withdrawn.registrationRevision,
  });
  assert.equal(resumed.status, "pending");
  assert.equal(resumed.businessId, id);
  assert.notEqual(resumed.registrationRevision, withdrawal.registrationRevision);
  const resumedDetails = (await request(detailsDocument, "owner")).fields;
  for (const field of ["country", "pan", "gstin", "businessRegistrationNumber"]) {
    assert.equal(resumedDetails[field].stringValue, registration[field]);
  }
  const resumedApplication = (await request(firestore + "/businesses/" + id + "/private/application", "owner")).fields;
  assert.equal(resumedApplication.pan.stringValue, registration.pan);
  assert.equal(resumedApplication.gstin.stringValue, registration.gstin);
  await callable("withdrawBusinessApplication", owner, withdrawal, 400);
  const minimalOwner = await signUp("minimal-owner");
  const {businessId: minimalId} = await callable("resolveBusinessWorkspace", minimalOwner);
  await callable("registerBusinessApplication", minimalOwner, {
    businessName: " ", businessRegistrationId: minimalId,
  }, 400);
  const minimalSubmission = await callable("registerBusinessApplication", minimalOwner, {
    businessName: "Name Only Business", businessRegistrationId: minimalId,
  });
  assert.equal(minimalSubmission.status, "pending");
  await callable("verifyBusinessBankAccount", minimalOwner, {businessId: minimalId, ...bankAccount}, 400);
  assert.equal(Object.hasOwn((await request(detailsCollection + "/" + minimalId, "owner")).fields, "country"), false);
  const minimalApplication = (await callable("listBusinessApplications", admin))
    .applications.find((item) => item.businessId === minimalId);
  assert.deepEqual(minimalApplication.kycDocuments, []);
  await callable("reviewBusinessApplication", admin, {
    businessId: minimalId, decision: "approved", registrationRevision: minimalApplication.registrationRevision,
  });
  const minimalOwnerSession = await signIn("minimal-owner");
  const minimalWorkspace = await callable("resolveBusinessWorkspace", minimalOwnerSession);
  assert.equal(minimalWorkspace.status, "approved");
  await callable("verifyBusinessBankAccount", admin, {businessId: minimalId, ...bankAccount}, 403);
  let application = (await callable("listBusinessApplications", admin)).applications.find((item) => item.businessId === id);
  assert.ok(application.registrationRevision);
  assert.equal(application.contactEmail, registration.businessEmail);
  await callable("reviewBusinessApplication", admin, {
    businessId: id, decision: "rejected", reason: "Upload clearer proof.",
    registrationRevision: application.registrationRevision,
  });
  assert.equal((await callable("resolveBusinessWorkspace", owner)).message, "Upload clearer proof.");
  const rejectedDraft = await callable("loadBusinessRegistrationDraft", owner, {files: true});
  assert.equal(rejectedDraft.registration.pan, registration.pan);
  assert.equal(rejectedDraft.kycDetails.accountNumber, kycDetails.accountNumber);
  assert.equal(rejectedDraft.attachments.registration.bytes, pdf);

  const rejected = await callable("resolveBusinessWorkspace", owner);
  const corrected = await callable("registerBusinessApplication", owner, {
    ...submission, registrationRevision: rejected.registrationRevision,
  });
  await callable("reviewBusinessApplication", admin, {
    businessId: id, decision: "corrections_requested", registrationRevision: corrected.registrationRevision,
  }, 400);
  await callable("reviewBusinessApplication", admin, {
    businessId: id, decision: "corrections_requested", reason: "Confirm the registered address.",
    registrationRevision: corrected.registrationRevision,
  });
  const needsCorrections = await callable("resolveBusinessWorkspace", owner);
  assert.equal(needsCorrections.status, "corrections_requested");
  assert.equal(needsCorrections.message, "Confirm the registered address.");
  assert.equal((await callable("loadBusinessRegistrationDraft", owner, {files: true})).registration.pan, registration.pan);
  const noticesPath = "businesses/" + id + "/verificationNotices";
  const notices = (await request(firestore + "/" + noticesPath, owner.idToken)).documents;
  assert.ok(notices.some(({fields}) => fields.status.stringValue === "corrections_requested" &&
    fields.remarks.stringValue === "Confirm the registered address."));
  await request(firestore + "/" + noticesPath, admin.idToken, undefined, 403);
  await callable("registerBusinessApplication", owner, submission, 400);

  // Retrying a submission preserves the current review revision.
  const first = await callable("registerBusinessApplication", owner, {
    ...submission, registrationRevision: needsCorrections.registrationRevision,
  });
  const retry = await callable("registerBusinessApplication", owner, submission);
  assert.equal(first.businessId, id);
  assert.equal(retry.businessId, id);
  application = (await callable("listBusinessApplications", admin)).applications.find((item) => item.businessId === id);
  await setClaims(superAdminAccount, {role: "Super Admin", isActive: true});
  const activeSuperAdmin = await signIn("super-admin");
  await callable("reviewBusinessApplication", activeSuperAdmin, {
    businessId: id, decision: "approved", registrationRevision: application.registrationRevision,
  });
  await callable("viewBusinessKycDocument", admin, missingDocument, 403);
  await callable("viewBusinessKycDocument", inactiveSuperAdmin, missingDocument, 403);
  await callable("viewBusinessKycDocument", activeSuperAdmin, missingDocument, 404);
  await request(storage + encodeURIComponent(kycPath) + "?alt=media", activeSuperAdmin.idToken, undefined, 403);
  owner = await signIn("owner");
  const summary = await callable("resolveBusinessWorkspace", owner, {summaryOnly: true});
  assert.equal(summary.status, "approved");
  assert.equal(summary.businessRole, "owner");
  assert.equal(summary.registrationPan, undefined);
  assert.equal(summary.kycDetails, undefined);
  assert.equal(summary.kycDocuments, undefined);
  const editableWorkspace = await callable("resolveBusinessWorkspace", owner);
  assert.equal(editableWorkspace.registrationPan, registration.pan);
  assert.equal(editableWorkspace.kycDetails.accountNumber, kycDetails.accountNumber);
  assert.ok(editableWorkspace.kycDocuments.length > 0);
  owner = await signIn("owner");
  assert.equal((await request(firestore + "/businesses/" + id, owner.idToken)).fields.published.booleanValue, true);
  await request(firestore + "/businesses/" + id + "/private/application", owner.idToken, undefined, 403);
  await request(firestore + "/bankdetails/" + id, owner.idToken, undefined, 403);

  for (const collection of ["subscriptions", "transactions"]) {
    const recordId = collection + "-" + runId;
    await commit({idToken: "owner"}, collection + "/" + recordId, {
      businessId: string(id), paymentVerificationStatus: string("verified"),
    });
    const results = await request(firestore + ":runQuery", owner.idToken, {
      structuredQuery: {
        from: [{collectionId: collection}],
        where: {fieldFilter: {field: {fieldPath: "businessId"}, op: "EQUAL", value: string(id)}},
      },
    });
    assert(results.some((item) => item.document?.name.endsWith("/" + recordId)));
  }

  const newPlan = {
    name: "Annual membership", enabled: true, planType: "purchaseMembership", basePricePaise: 0,
    validity: {value: 1, unit: "years"}, minimumBillPaise: 10000, startingDiscountPercent: 0,
    maximumDiscountPercent: 20, rewardTerms: {version: 1, totalValueWeight: 50, annualSpendingTargetPaise: 100000},
  };
  const {name, enabled, planType, validity, rewardTerms, ...numericTerms} = newPlan;
  const rewardFields = (terms) => ({mapValue: {fields:
    Object.fromEntries(Object.entries(terms).map(([field, value]) => [field, integer(value)])),
  }});
  const plan = {
    name: string(name), enabled: {booleanValue: enabled}, planType: string(planType),
    validity: {mapValue: {fields: {value: integer(validity.value), unit: string(validity.unit)}}},
    rewardTerms: rewardFields(rewardTerms),
    ...Object.fromEntries(Object.entries(numericTerms).map(([field, value]) => [field, integer(value)])),
  };
  const annualPlan = "businesses/" + id + "/plans/membership";
  const verification = "businesses/" + id + "/verification/payment";
  await callable("createBusinessMembership", owner, {businessId: id, plan: newPlan}, 400);
  await commit(owner, annualPlan, plan, 403);
  await commit(owner, annualPlan, {...plan, enabled: {booleanValue: false}}, 403);
  const createRequest = {data: {businessId: id, plan: {...newPlan, enabled: false}}};
  const creationAttempts = await Promise.all(Array.from({length: 2}, () =>
    request(functions + "/createBusinessMembership", owner.idToken, createRequest, [200, 409])));
  assert.deepEqual(creationAttempts.flatMap(({result}) => result?.planId ?? []), ["membership"]);
  assert.deepEqual(creationAttempts.flatMap(({error}) => error?.status ?? []), ["ALREADY_EXISTS"]);
  await commit(owner, annualPlan, plan, 403);
  await commit(owner, verification, {status: string("verified")}, 403);
  await request(firestore + "/" + annualPlan, null, undefined, 403);
  await request(firestore + "/" + verification, null, undefined, 403);
  // Emulate a previously enabled plan and verify that payment gates still hide it.
  await commit({idToken: "owner"}, annualPlan, plan);
  await commit(owner, annualPlan, {...plan, basePricePaise: integer(101)}, 403);
  await commit(owner, "businesses/" + id + "/plans/invalid", {...plan, basePricePaise: integer(9900)}, 403);
  assert.equal((await request(firestore + "/" + annualPlan, owner.idToken)).fields.basePricePaise.integerValue, "0");
  const customer = await signUp("customer");
  await commit(customer, "businesses/" + id + "/plans/unauthorized", plan, 403);
  await callable("createBusinessMembership", customer, {businessId: id, plan: newPlan}, 403);
  const customerSignIn = await signIn("customer");
  assert.equal(customerSignIn.localId, customer.localId);
  await request(firestore + ":commit", customerSignIn.idToken, {writes: [{
    update: {name: documentRoot + "/portalProfiles/" + customer.localId, fields: {
      role: string("customer"), name: string("Sample Customer"),
    }},
    updateTransforms: [{fieldPath: "createdAt", setToServerValue: "REQUEST_TIME"}],
  }]});
  assert.equal((await request(firestore + "/portalProfiles/" + customer.localId,
    customerSignIn.idToken)).fields.role.stringValue, "customer");
  assert.ok(!(await callable("listCustomerCatalog", customerSignIn)).businesses.some((business) => business.id === id));
  await callable("activateCustomerTestMembership", customerSignIn, {businessId: id, planId: "membership"}, 400);
  const submittedBank = {businessId: id, ...bankAccount};
  const bankRequestPath = "bankVerificationRequests/" + id;
  await callable("verifyBusinessBankAccount", owner, {...submittedBank, upiId: ""}, 400);
  assert.equal((await callable("verifyBusinessBankAccount", owner, submittedBank)).status, "pending");
  const firstBankReview = (await callable("listBusinessBankReviews", activeSuperAdmin)).requests[0];
  assert.equal(firstBankReview.businessId, id);
  assert.deepEqual(Object.keys(firstBankReview).sort(), ["businessId", "businessName", "reference"]);
  await callable("verifyBusinessBankAccount", owner, submittedBank);
  assert.equal((await callable("listBusinessBankReviews", activeSuperAdmin)).requests[0].reference, firstBankReview.reference);
  const statusDuringReview = (await request(firestore + "/" + verification, owner.idToken)).fields;
  assert.equal(statusDuringReview.status.stringValue, "pending");
  assert.ok(!JSON.stringify(statusDuringReview).includes(bankAccount.accountNumber));
  await request(firestore + "/" + bankRequestPath, owner.idToken, undefined, 403);
  const pendingAccount = await request(firestore + "/" + bankRequestPath, activeSuperAdmin.idToken);
  assert.equal(pendingAccount.fields.account.mapValue.fields.upiId.stringValue, bankAccount.upiId);
  await callable("listBusinessBankReviews", admin, {}, 403);
  await callable("loadBusinessBankReview", owner, firstBankReview, 403);
  await callable("reviewBusinessBankAccount", admin, {...firstBankReview, decision: "approved"}, 403);
  const bankReviewDetails = await callable("loadBusinessBankReview", activeSuperAdmin, firstBankReview);
  assert.equal(bankReviewDetails.account.accountNumber, bankAccount.accountNumber);
  assert.equal(bankReviewDetails.account.upiId, bankAccount.upiId);
  assert.equal(bankReviewDetails.account.confirmAccountNumber, undefined);
  await callable("reviewBusinessBankAccount", activeSuperAdmin, {
    ...firstBankReview, decision: "rejected", remarks: "Please check the account name.",
  });
  const rejectedBank = (await request(firestore + "/" + verification, owner.idToken)).fields;
  assert.equal(rejectedBank.status.stringValue, "rejected");
  assert.equal(rejectedBank.message.stringValue, "Please check the account name.");
  await request(firestore + "/" + bankRequestPath, "owner", undefined, 404);
  await callable("verifyBusinessBankAccount", owner, submittedBank);
  const secondBankReview = (await callable("listBusinessBankReviews", activeSuperAdmin)).requests[0];
  assert.notEqual(secondBankReview.reference, firstBankReview.reference);
  await callable("reviewBusinessBankAccount", activeSuperAdmin, {...firstBankReview, decision: "approved"}, 400);
  assert.equal((await callable("reviewBusinessBankAccount", activeSuperAdmin, {
    ...secondBankReview, decision: "approved",
  })).status, "verified");
  await request(firestore + "/" + bankRequestPath, "owner", undefined, 404);
  const bankSummaryPath = "businesses/" + id + "/verification/bankAccountSummary";
  const approvedBank = await callable("loadBusinessBankReview", activeSuperAdmin, {businessId: id});
  assert.deepEqual(approvedBank.accountSummary, {
    bankName: bankAccount.bankName, accountHolderName: bankAccount.accountHolderName,
    accountNumberLast4: bankAccount.accountNumber.slice(-4), ifsc: bankAccount.ifsc,
    upiId: bankAccount.upiId,
  });
  const savedBank = await request(firestore + "/" + bankSummaryPath, activeSuperAdmin.idToken);
  assert.equal(savedBank.fields.upiId.stringValue, bankAccount.upiId);
  assert.ok(!JSON.stringify(savedBank).includes(bankAccount.accountNumber));
  await request(firestore + "/" + bankSummaryPath, owner.idToken, undefined, 403);
  await callable("loadBusinessBankReview", owner, {businessId: id}, 403);
  assert.deepEqual((await callable("loadOwnBusinessBankAccount", owner, {businessId: id})).accountSummary,
    approvedBank.accountSummary);
  await callable("loadOwnBusinessBankAccount", activeSuperAdmin, {businessId: id}, 403);

  const bankEdit = {...submittedBank, accountNumber: "", confirmAccountNumber: "", upiId: "updated.owner@bank"};
  assert.equal((await callable("verifyBusinessBankAccount", owner, bankEdit)).status, "pending");
  const editReview = (await callable("listBusinessBankReviews", activeSuperAdmin)).requests[0];
  const editState = (await request(firestore + "/" + verification, owner.idToken)).fields;
  assert.equal(editState.status.stringValue, "verified");
  assert.equal(editState.summaryReviewStatus.stringValue, "pending");
  assert.deepEqual((await callable("loadOwnBusinessBankAccount", owner, {businessId: id})).accountSummary,
    approvedBank.accountSummary);
  const editForReview = await callable("loadBusinessBankReview", activeSuperAdmin, editReview);
  assert.equal(editForReview.account.upiId, bankEdit.upiId);
  assert.equal(editForReview.account.accountNumber, "•••• " + bankAccount.accountNumber.slice(-4));
  await callable("verifyBusinessBankAccount", owner, submittedBank, 400);
  await callable("reviewBusinessBankAccount", activeSuperAdmin, {
    ...editReview, decision: "rejected", remarks: "Please verify the UPI ID.",
  });
  const rejectedEdit = (await request(firestore + "/" + verification, owner.idToken)).fields;
  assert.equal(rejectedEdit.summaryReviewStatus.stringValue, "rejected");
  assert.equal(rejectedEdit.summaryReviewMessage.stringValue, "Please verify the UPI ID.");
  assert.deepEqual((await callable("loadOwnBusinessBankAccount", owner, {businessId: id})).accountSummary,
    approvedBank.accountSummary);
  await callable("verifyBusinessBankAccount", owner, bankEdit);
  const resubmittedEdit = (await callable("listBusinessBankReviews", activeSuperAdmin)).requests[0];
  await callable("reviewBusinessBankAccount", activeSuperAdmin, {...editReview, decision: "approved"}, 400);
  await callable("reviewBusinessBankAccount", activeSuperAdmin, {...resubmittedEdit, decision: "approved"});
  const approvedEdit = await callable("loadBusinessBankReview", activeSuperAdmin, {businessId: id});
  assert.equal(approvedEdit.summaryReviewStatus, null);
  assert.deepEqual(approvedEdit.accountSummary, {...approvedBank.accountSummary, upiId: bankEdit.upiId});

  // Exercise an older verified status whose raw request was already removed.
  await request(firestore + ":commit", "owner", {writes: [
    {delete: documentRoot + "/" + bankSummaryPath},
    {update: {name: documentRoot + "/" + verification, fields: {}},
      updateMask: {fieldPaths: ["accountSummaryAvailable"]}},
  ]});
  assert.equal((await callable("loadBusinessBankReview", activeSuperAdmin, {businessId: id})).accountSummary, null);
  const upiOnly = {businessId: id, upiId: bankAccount.upiId};
  assert.equal((await callable("verifyBusinessBankAccount", owner, upiOnly)).status, "pending");
  assert.equal((await request(firestore + "/" + verification, owner.idToken)).fields.status.stringValue, "verified");
  const refreshedReview = (await callable("listBusinessBankReviews", activeSuperAdmin)).requests[0];
  assert.equal((await callable("reviewBusinessBankAccount", activeSuperAdmin, {
    ...refreshedReview, decision: "approved",
  })).status, "verified");
  assert.deepEqual((await callable("loadBusinessBankReview", activeSuperAdmin, {businessId: id})).accountSummary,
    {bankName: "", accountHolderName: "", accountNumberLast4: "", ifsc: "", upiId: bankAccount.upiId});
  const upiOnlySummary = await request(firestore + "/" + bankSummaryPath, activeSuperAdmin.idToken);
  assert.equal(upiOnlySummary.fields.upiId.stringValue, bankAccount.upiId);
  await commit(owner, annualPlan, plan);
  await commit(owner, "businesses/" + id + "/plans/second", plan, 403);
  await callable("createBusinessMembership", owner, {businessId: id, plan: newPlan}, 409);
  await commit({idToken: "owner"}, "businesses/" + id + "/plans/zz-legacy", plan);
  await request(firestore + "/" + annualPlan);
  const catalog = await callable("listCustomerCatalog", customerSignIn);
  const listed = catalog.businesses.find((business) => business.id === id);
  assert.deepEqual(listed.plans.map(({id, pricePaise}) => [id, pricePaise]), [["membership", 100]]);
  assert.equal(listed.kyc, undefined);
  const logoURL = new URL(listed.logo);
  const logoResponse = await fetch("http://127.0.0.1:9199" + logoURL.pathname + logoURL.search, {
    headers: {Connection: "close"},
  });
  assert.equal(logoResponse.status, 200);
  assert.equal(Buffer.from(await logoResponse.arrayBuffer()).toString("base64"), logo);
  await callable("listCustomerCatalog", owner, {}, 403);
  await callable("activateCustomerTestMembership", customerSignIn, {businessId: id, planId: "missing"}, 400);
  await callable("activateCustomerTestMembership", customerSignIn, {businessId: id, planId: "zz-legacy"}, 400);
  const requestData = {businessId: id, planId: "membership", customerId: owner.localId};
  const attempts = await Promise.all([
    callable("activateCustomerTestMembership", customerSignIn, requestData),
    callable("activateCustomerTestMembership", customerSignIn, requestData),
  ]);
  assert.equal(attempts[0].membershipId, attempts[1].membershipId);
  assert.deepEqual(attempts.map((result) => result.alreadyActive).sort(), [false, true]);
  const membershipId = attempts[0].membershipId;
  const membershipPath = "customerMemberships/" + membershipId;
  const membershipURL = firestore + "/" + membershipPath;
  const stored = (await request(membershipURL, customerSignIn.idToken)).fields;
  assert.equal(stored.customerId.stringValue, customer.localId);
  assert.equal(stored.testMode.booleanValue, true);
  await request(membershipURL, owner.idToken, undefined, 403);
  const another = await signUp("another");
  await request(firestore + ":commit", another.idToken, {writes: [{
    update: {name: documentRoot + "/portalProfiles/" + another.localId, fields: {
      role: string("customer"), name: string("Another Customer"),
    }},
    updateTransforms: [{fieldPath: "createdAt", setToServerValue: "REQUEST_TIME"}],
  }]});
  await request(membershipURL, another.idToken, undefined, 403);
  await commit(customerSignIn, membershipPath, {status: string("expired")}, 403);
  await callable("quoteCustomerTestBill", another, {membershipId, amountPaise: 20000}, 404);
  assert.deepEqual(await callable("quoteCustomerTestBill", customerSignIn, {membershipId, amountPaise: 20000}),
    {amountPaise: 20000, discountPaise: 0, payablePaise: 20000, eligible: true});
  assert.deepEqual((await request(membershipURL, customerSignIn.idToken)).fields, stored);

  const paidMembershipId = "direct-upi-paid-member";
  await commit({idToken: "owner"}, "customerMemberships/" + paidMembershipId, {
    ...stored, testMode: {booleanValue: false},
  });
  const directBill = {membershipId: paidMembershipId, amountPaise: 20000, expectedPayablePaise: 20000};
  await callable("prepareDirectCustomerBillPayment", customerSignIn, directBill, 400);

  const activationNotice = "portalProfiles/" + customer.localId + "/notifications/" + membershipId + "-activated";
  assert.equal((await request(firestore + "/" + activationNotice, customerSignIn.idToken)).fields.read.booleanValue, false);
  await request(firestore + "/" + activationNotice, another.idToken, undefined, 403);
  const patchNotice = (field, value, expected) => request(firestore + ":commit", customerSignIn.idToken, {
    writes: [{
      update: {name: documentRoot + "/" + activationNotice, fields: {[field]: value}},
      updateMask: {fieldPaths: [field]},
    }],
  }, expected);
  await patchNotice("read", {booleanValue: true});
  await patchNotice("title", string("Unauthorized title"), 403);
  assert.equal((await request(firestore + "/" + activationNotice, customerSignIn.idToken)).fields.read.booleanValue, true);

  await commit(owner, annualPlan, {...plan, rewardTerms: rewardFields({...rewardTerms, totalValueWeight: 60})});
  const noticesURL = firestore + "/portalProfiles/" + customer.localId + "/notifications";
  const updateNotice = await waitForNotice(noticesURL, customerSignIn, "business_update");
  assert.equal(updateNotice.fields.membershipId.stringValue, membershipId);
  assert.deepEqual((await request(membershipURL, customerSignIn.idToken)).fields, stored);
  await request(firestore + ":commit", customerSignIn.idToken, {writes: [{
    update: {name: documentRoot + "/portalProfiles/" + customer.localId, fields: {name: string("Updated Customer")}},
    updateMask: {fieldPaths: ["name"]},
  }]});
  const accountNotice = await waitForNotice(noticesURL, customerSignIn, "account_update");
  assert.equal(accountNotice.fields.read.booleanValue, false);
  assert.equal(accountNotice.fields.body.stringValue.includes("Updated Customer"), false);
  await commit({idToken: "owner"}, verification, {status: string("action_required")});
  await request(firestore + "/" + annualPlan, null, undefined, 403);
  await commit(owner, annualPlan, plan, 403);
  assert.ok(!(await callable("listCustomerCatalog", customerSignIn)).businesses.some((business) => business.id === id));
  await request(membershipURL, customerSignIn.idToken);
  console.log("Passed customer catalog, duplicate activation, isolation, read permissions, saved plan terms, bill estimates, retired direct UPI checkout, and update notifications.");
  console.log("Passed owner signup, draft recovery, withdrawal, resubmission, name-only submission, optional KYC, private files, rejection, retry, approval, plan permissions, and customer sign-in.");
}

async function checkSupportTickets() {
  const customer = await signUp("support-customer");
  const other = await signUp("support-other");
  await signUp("support-owner");
  const ownerAccount = await signIn("support-owner");
  const adminAccount = await signUp("support-admin");
  const businessId = "support-business-" + runId;
  const emulatorAdmin = {idToken: "owner"};
  await commit(emulatorAdmin, "portalProfiles/" + customer.localId, {
    role: string("customer"), name: string("Support Customer"),
  });
  await commit(emulatorAdmin, "businesses/" + businessId, {
    name: string("Support Test Business"), published: {booleanValue: true},
  });
  await commit(emulatorAdmin, "businessUsers/" + ownerAccount.localId, {
    businessId: string(businessId), businessRole: string("owner"),
  });
  await setClaims(ownerAccount, {businessId, businessRole: "owner"});
  await setClaims(adminAccount, {role: "Super Admin", isActive: true});
  const owner = await signIn("support-owner");
  const admin = await signIn("support-admin");
  const id = () => randomUUID().replaceAll("-", "").slice(0, 20);
  const ticketId = id();
  const input = {ticketId, businessId, subject: "Membership question", body: "When can I visit?"};
  const ticketUrl = (id) => firestore + "/supportTickets/" + id;
  const list = async (account, fieldPath, value, expected) => request(
    firestore + ":runQuery", account.idToken, {
      structuredQuery: {
        from: [{collectionId: "supportTickets"}],
        where: {fieldFilter: {field: {fieldPath}, op: "EQUAL", value: string(value)}},
        orderBy: [{field: {fieldPath: "updatedAt"}, direction: "DESCENDING"}],
        limit: 30,
      },
    }, expected,
  );

  await callable("openSupportTicket", other, {...input, ticketId: id()}, 403);
  assert.deepEqual(await callable("openSupportTicket", customer, input), {ticketId});
  await callable("openSupportTicket", customer, input);
  await request(ticketUrl(ticketId), other.idToken, undefined, 403);
  await request(ticketUrl(ticketId) + "/messages", other.idToken, undefined, 403);
  await request(ticketUrl(ticketId), admin.idToken, undefined, 403);
  await commit(customer, "supportTickets/" + ticketId, {status: string("resolved")}, 403);
  const customerInbox = await list(customer, "openerUid", customer.localId);
  const businessInbox = await list(owner, "recipientBusinessId", businessId);
  for (const inbox of [customerInbox, businessInbox]) {
    assert.ok(inbox.some(({document}) => document?.name.endsWith("/" + ticketId)));
  }
  await list(other, "recipientBusinessId", businessId, 403);
  const reply = {ticketId, action: "reply", messageId: id(), body: "We are open on Saturday."};
  await callable("updateSupportTicket", other, reply, 403);
  await callable("updateSupportTicket", owner, reply);
  await callable("updateSupportTicket", owner, reply);
  const messages = await request(ticketUrl(ticketId) + "/messages", customer.idToken);
  assert.equal(messages.documents.length, 2);
  const notice = await waitForNotice(
    firestore + "/portalProfiles/" + customer.localId + "/notifications",
    customer, "supportReply",
  );
  assert.equal(notice.fields.ticketId.stringValue, ticketId);
  await callable("updateSupportTicket", customer, {ticketId, action: "read", revision: 2});
  await callable("updateSupportTicket", customer, {ticketId, action: "read", revision: 1});
  assert.equal((await request(ticketUrl(ticketId), customer.idToken)).fields.openerRead.integerValue, "2");
  await callable("updateSupportTicket", customer, {ticketId, action: "resolve"});
  await callable("updateSupportTicket", owner, {...reply, messageId: id()}, 400);

  for (const account of [owner, customer]) {
    const supportId = id();
    await callable("openSupportTicket", account, {
      ticketId: supportId, subject: "Payout or payment help", body: "Please check my account.",
    });
    await request(ticketUrl(supportId), other.idToken, undefined, 403);
    const supportInbox = await list(admin, "recipient", "support");
    assert.ok(supportInbox.some(({document}) => document?.name.endsWith("/" + supportId)));
    await callable("updateSupportTicket", admin, {...reply, ticketId: supportId, messageId: id()});
    const thread = await request(ticketUrl(supportId) + "/messages", account.idToken);
    assert.equal(thread.documents.length, 2);
  }
  console.log("Passed support routing, access rules, replies, unread state, notifications, and resolution.");
}

const scenario = process.argv.includes("--support") ? checkSupportTickets
  : process.argv.includes("--profile-edits") ? checkProfileEdits : check;
scenario().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
