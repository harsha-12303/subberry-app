const assert = require("node:assert/strict");
const test = require("node:test");

const {
  businessApplicationData,
  businessReviewStatus,
  canReviewerViewBusinessKyc,
  hasBusinessReviewAdminClaims,
  parseBusinessRegistration,
  parseBusinessLogo,
  parseKycDetails,
  publicBusinessData,
  registrationDetailsWithFallback,
  savedOwnerKycDetails,
  savedOwnerKycDocuments,
  workspaceResponse,
} = require("./business_onboarding");
const {validateKycDocuments} = require("./business_kyc");

const validRegistration = {
  businessName: "Hyderabad Pet Care",
  category: "Pet Care",
  description: "Local pet care services.",
  businessEmail: "hello@example.com",
  businessPhone: "+91 9876543210",
  ownerName: "Aarav Owner",
  registeredAddress: "Registered address, Hyderabad",
  operatingAddress: "Operating address, Hyderabad",
  gstin: "",
};

test("structured KYC validates details and preserves account-number zeros", () => {
  const details = {
    username: "Owner", email: "owner@example.test", mobile: "+91 9876543210",
    line1: "Market Street", city: "Hyderabad", state: "Telangana", pincode: "500001",
    bankName: "Fixture Bank", accountNumber: "00123456789", ifsc: "abcd0123456",
    merchantId: "merchant-123", businessId: "untrusted-id",
  };
  const parsed = parseKycDetails(details);
  assert.equal(parsed.bankDetails.accountNumber, "00123456789");
  assert.equal(parsed.bankDetails.ifsc, "ABCD0123456");
  assert.equal(parsed.bankDetails.upiId, "");
  assert.equal(parsed.address.line2, "");
  assert.equal(parsed.businessId, undefined);
  assert.throws(() => parseKycDetails({...details, pincode: "123"}), /PIN code/);
  assert.throws(() => parseKycDetails({...details, ifsc: "ABCD1123456"}), /IFSC/);
  assert.equal(parseKycDetails(undefined), null);
});

test("registration accepts an external business ID and PAN without a description", () => {
  const {description, ...details} = validRegistration;
  const input = {...details, businessRegistrationId: "REG-12345", pan: "abcde1234f"};
  const parsed = parseBusinessRegistration(input);
  assert.equal(parsed.about, "");
  assert.equal(parsed.businessRegistrationId, "REG-12345");
  assert.equal(parsed.pan, "ABCDE1234F");
  assert.throws(() => parseBusinessRegistration({...input, pan: "invalid"}), /valid PAN/);
  assert.throws(() => parseBusinessRegistration({...input, businessRegistrationId: ""}), /businessRegistrationId/);
});

test("KYC accepts optional PDF, JPEG, and PNG uploads and rejects invalid files", () => {
  const pdf = Buffer.from("%PDF-example").toString("base64");
  const jpeg = Buffer.from([0xff, 0xd8, 0xff, 1]).toString("base64");
  const png = Buffer.from("89504e470d0a1a0a01", "hex").toString("base64");
  assert.deepEqual(validateKycDocuments(), []);
  assert.deepEqual(validateKycDocuments({}), []);
  assert.equal(validateKycDocuments({gst: pdf}).length, 1);
  assert.equal(validateKycDocuments({pan: jpeg})[0].contentType, "image/jpeg");
  assert.equal(validateKycDocuments({registration: png})[0].contentType, "image/png");
  assert.equal(validateKycDocuments({ownerIdentity: pdf})[0].contentType, "application/pdf");
  assert.throws(() => validateKycDocuments({pan: "dGVzdA=="}), /valid PDF/);
  const oversized = Buffer.concat([Buffer.from("%PDF-"), Buffer.alloc(4 * 1024 * 1024)]);
  assert.throws(() => validateKycDocuments({pan: oversized.toString("base64")}), /4 MB/);
  assert.throws(() => validateKycDocuments({extra: pdf}), /Unknown/);
});

test("business name is the only required registration field", () => {
  const minimal = parseBusinessRegistration({businessName: " Sample Company "});
  assert.equal(minimal.name, "Sample Company");
  assert.equal(minimal.contactEmail, "");
  assert.equal(minimal.pan, "");
  assert.equal(Object.hasOwn(minimal, "country"), false);
  assert.throws(() => parseBusinessRegistration({businessName: "  "}), /businessName/);

  const parsed = parseBusinessRegistration(validRegistration);

  assert.equal(parsed.name, "Hyderabad Pet Care");
  assert.equal(parsed.category, "Pet Care");
  assert.equal(parsed.address, "Operating address, Hyderabad");
  assert.equal(parsed.gstin, "");
  assert.equal("ownerUid" in parsed, false);
});

test("business registrations store the current category labels", () => {
  for (const [input, expected] of [
    [" Cafés ", "Food & Dining"],
    ["Dining", "Food & Dining"],
    ["Shopping", "Retail & Shopping"],
    ["Retail and Shopping", "Retail & Shopping"],
    ["Wellness", "Health & Wellness"],
    ["Movies & Entertainment", "Movies & Entertainment"],
    ["", ""],
  ]) {
    assert.equal(parseBusinessRegistration({...validRegistration, category: input}).category, expected);
  }
  assert.throws(
    () => parseBusinessRegistration({...validRegistration, category: "Unsupported"}),
    {code: "invalid-argument"},
  );
});

test("business registration validates contact and GSTIN values when provided", () => {
  assert.throws(
    () => parseBusinessRegistration({...validRegistration, businessEmail: "bad"}),
    /valid business email/,
  );
  assert.throws(
    () => parseBusinessRegistration({...validRegistration, gstin: "invalid"}),
    /valid GSTIN/,
  );
  assert.throws(
    () => parseBusinessRegistration({...validRegistration, businessPhone: "12"}),
    /valid business phone/,
  );
});

test("KYC and bank details accept blanks and validate supplied values", () => {
  const details = parseKycDetails({email: "", accountNumber: "0001"});
  assert.equal(details.email, "");
  assert.equal(details.address.pincode, "");
  assert.equal(details.bankDetails.accountNumber, "0001");
  assert.equal(details.bankDetails.bankName, "");
  assert.throws(() => parseKycDetails({mobile: "( )-"}), /mobile number/);
  assert.throws(() => parseKycDetails({accountNumber: "abc"}), /bank account number/);
});

test("business logo accepts only small PNG or JPG image data", () => {
  const png = Buffer.concat([
    Buffer.from("89504e470d0a1a0a", "hex"),
    Buffer.from("logo"),
  ]).toString("base64");
  const logo = parseBusinessLogo({name: "my-logo.png", bytes: png});
  assert.equal(logo.contentType, "image/png");
  assert.equal(logo.extension, "png");
  assert.equal(parseBusinessLogo(undefined), null);
  assert.throws(
    () => parseBusinessLogo({name: "logo.txt", bytes: Buffer.from("text").toString("base64")}),
    /valid JPG or PNG/,
  );
});

test("published legacy businesses remain operational while pending and rejected are gated", () => {
  assert.equal(businessReviewStatus({published: true}), "approved");
  assert.equal(
    businessReviewStatus({
      published: false,
      status: "pending",
      verificationStatus: "pending",
    }),
    "pending",
  );
  assert.equal(
    businessReviewStatus({
      published: false,
      status: "rejected",
      approvalStatus: "rejected",
    }),
    "rejected",
  );
  assert.equal(
    businessReviewStatus({
      published: false,
      status: "suspended",
      verificationStatus: "approved",
    }),
    "suspended",
  );
});

test("public business data does not expose stored legal or owner fields", () => {
  const publicData = publicBusinessData({
    name: "Hyderabad Pet Care",
    ownerName: "Legacy owner",
    ownerEmail: "owner@example.com",
    registeredAddress: "Private registered address",
    gstin: "123456789012345",
    pan: "ABCDE1234F",
  });

  assert.equal(publicData.name, "Hyderabad Pet Care");
  assert.equal(publicData.imageUrl, "");
  assert.equal(publicData.ownerName, "");
  assert.equal(publicData.registeredAddress, "");
  assert.equal(publicData.gstin, "");
  assert.equal("ownerEmail" in publicData, false);
  assert.equal("pan" in publicData, false);

  const ownerData = publicBusinessData(
    {name: "Hyderabad Pet Care"},
    {
      ownerName: "Aarav Owner",
      registeredAddress: "Registered address, Hyderabad",
      gstin: "123456789012345",
      pan: "ABCDE1234F",
    },
  );
  assert.equal(ownerData.ownerName, "Aarav Owner");
  assert.equal(ownerData.registeredAddress, "Registered address, Hyderabad");
  assert.equal("pan" in ownerData, false);
});

test("saved PAN is returned only to the approved owner of the same application", () => {
  const businessId = "business-1";
  const business = {ownerUid: "owner-uid"};
  const application = {businessId, ownerUid: "owner-uid", pan: " abcde1234f "};
  const owner = {uid: "owner-uid", role: "owner"};
  const resolve = (status, actor, record = application) =>
    workspaceResponse(status, businessId, business, undefined, record, actor);

  assert.equal(resolve("approved", owner).registrationPan, "ABCDE1234F");
  assert.equal(resolve("approved", {uid: owner.uid, role: "staff"}).registrationPan, undefined);
  assert.equal(resolve("approved", {uid: "other-uid", role: "owner"}).registrationPan, undefined);
  assert.equal(resolve("pending", owner).registrationPan, undefined);
  assert.equal(resolve("approved", owner, {...application, businessId: "other"}).registrationPan, undefined);
  assert.equal(resolve("approved", owner, {...application, ownerUid: "previous-owner"}).registrationPan, undefined);
  assert.equal(resolve("approved", owner, {...application, pan: ""}).registrationPan, undefined);
  assert.equal(
    resolve("approved", owner, {pan: "ABCDE1234F"}).registrationPan,
    "ABCDE1234F",
  );
});

test("saved KYC values are flattened only for the confirmed business owner", () => {
  const businessId = "business-1";
  const business = {ownerUid: "owner-uid"};
  const application = {businessId, ownerUid: "owner-uid", pan: "ABCDE1234F"};
  const owner = {uid: "owner-uid", role: "owner"};
  const details = savedOwnerKycDetails(
    {
      kycDetails: {
        username: "Aarav",
        email: "owner@example.com",
        address: {line1: "Market Street", city: "Hyderabad"},
      },
    },
    {bankName: "Fixture Bank", accountNumber: "00123456789", ifsc: "ABCD0123456"},
  );

  const response = workspaceResponse(
    "approved", businessId, business, undefined, application, owner, details,
  );
  assert.deepEqual(response.kycDetails, {
    username: "Aarav",
    email: "owner@example.com",
    line1: "Market Street",
    city: "Hyderabad",
    bankName: "Fixture Bank",
    accountNumber: "00123456789",
    ifsc: "ABCD0123456",
  });
  assert.equal(
    workspaceResponse(
      "approved", businessId, business, undefined, application,
      {uid: owner.uid, role: "staff"}, details,
    ).kycDetails,
    undefined,
  );
});

test("legacy business details backfill only missing legal registration fields", () => {
  const registration = registrationDetailsWithFallback(
    {ownerName: "Current Owner", businessId: "business-1"},
    {
      ownerName: "Old Owner",
      registeredAddress: "Old registered address",
      gstin: "36ABCDE1234F1Z5",
      pan: "ABCDE1234F",
    },
  );
  assert.equal(registration.ownerName, "Current Owner");
  assert.equal(registration.registeredAddress, "Old registered address");
  assert.equal(registration.gstin, "36ABCDE1234F1Z5");
  assert.equal(registration.pan, "ABCDE1234F");
  assert.equal(
    registrationDetailsWithFallback({gstin: ""}, {gstin: "36ABCDE1234F1Z5"}).gstin,
    "",
  );
});

test("saved KYC document metadata excludes private storage paths", () => {
  const kinds = ["pan", "gst", "registration", "ownerIdentity", "authorization", "addressProof"];
  const documents = savedOwnerKycDocuments({
    kycDocuments: kinds.map((kind) => ({
      kind,
      contentType: "application/pdf",
      size: 26881,
      path: `business-kyc/private-owner-id/${kind}`,
    })),
  });
  assert.deepEqual(documents, kinds.map((kind) => ({kind, contentType: "application/pdf", size: 26881})));
});

test("business review admin access requires an active supported admin role", () => {
  assert.equal(
    hasBusinessReviewAdminClaims({isActive: true, role: "Super Admin"}),
    true,
  );
  assert.equal(
    hasBusinessReviewAdminClaims({
      isActive: true,
      role: "Business Verification Admin",
    }),
    true,
  );
  assert.equal(
    hasBusinessReviewAdminClaims({isActive: false, role: "Super Admin"}),
    false,
  );
  assert.equal(
    hasBusinessReviewAdminClaims({isActive: true, role: "Finance Admin"}),
    false,
  );
});

test("reviewers can view KYC only for a pending application with a trusted owner", () => {
  const claims = {isActive: true, role: "Business Verification Admin"};
  const business = {
    ownerUid: "owner-uid",
    isBusinessApplication: true,
    status: "pending",
  };
  const mapping = {
    businessId: "business-1",
    businessRole: "owner",
    userId: "owner-uid",
  };

  assert.equal(canReviewerViewBusinessKyc(claims, "business-1", business, mapping), true);
  assert.equal(
    canReviewerViewBusinessKyc(
      {isActive: false, role: claims.role}, "business-1", business, mapping,
    ),
    false,
  );
  assert.equal(
    canReviewerViewBusinessKyc(
      claims,
      "business-1",
      {
        ...business,
        status: "active",
        approvalStatus: "approved",
        verificationStatus: "approved",
        published: true,
      },
      mapping,
    ),
    false,
  );
  assert.equal(
    canReviewerViewBusinessKyc(
      claims, "business-1", business, {...mapping, businessId: "other-business"},
    ),
    false,
  );
});

test("active Super Admins can view approved and previously submitted business KYC with a trusted owner", () => {
  const claims = {isActive: true, role: "Super Admin"};
  const business = {
    ownerUid: "owner-uid",
    status: "active",
    approvalStatus: "approved",
    verificationStatus: "verified",
    published: true,
  };
  const mapping = {
    businessId: "business-1",
    businessRole: "owner",
    userId: "owner-uid",
  };
  const canView = (token, record, assignment) =>
    canReviewerViewBusinessKyc(token, mapping.businessId, record, assignment);

  assert.equal(canView(claims, business, mapping), true);
  assert.equal(canView(claims, {...business, isBusinessApplication: true}, mapping), true);
  assert.equal(canView({...claims, isActive: false}, business, mapping), false);
  assert.equal(canView({...claims, role: "Business Verification Admin"}, business, mapping), false);
  assert.equal(canView(claims, {...business, published: false}, mapping), false);
  assert.equal(canView(claims, {...business, status: "suspended"}, mapping), false);
  assert.equal(canView(claims, {...business, status: "rejected"}, mapping), false);
  assert.equal(canView(claims, business, null), false);
  assert.equal(canView(claims, business, {...mapping, userId: "other-owner"}), false);
  for (const status of ["rejected", "withdrawn", "suspended"]) {
    const submitted = {...business, isBusinessApplication: true, published: false, status};
    assert.equal(canView(claims, submitted, mapping), true);
    assert.equal(canView({...claims, isActive: false}, submitted, mapping), false);
    assert.equal(canView({...claims, role: "Business Verification Admin"}, submitted, mapping), false);
    assert.equal(canView(claims, submitted, {...mapping, businessId: "other-business"}), false);
  }
});

test("admin application response includes private review details without owner UID", () => {
  const application = businessApplicationData(
    "business-1",
    {
      name: "Cream Stone",
      category: "Food & Dining",
      contactEmail: "business@example.com",
      registrationRevision: "profile-update-revision",
      createdAt: {toDate: () => new Date("2026-11-27T06:18:43.000Z")},
      ownerUid: "private-uid",
    },
    {
      ownerName: "Business Owner",
      ownerEmail: "owner@example.com",
      registeredAddress: "Registered address",
      gstin: "GSTIN",
      pan: "ABCDE1234F",
    },
    {
      kycDetails: {
        username: "Aarav",
        email: "kyc@example.com",
        mobile: "9876543210",
        address: {
          line1: "Market Road",
          city: "Hyderabad",
          state: "Telangana",
          pincode: "500001",
        },
      },
      pendingBankDetails: {
        bankName: "Fixture Bank",
        accountNumber: "00123456789",
        ifsc: "ABCD0123456",
        merchantId: "merchant-1",
        upiId: "owner@example",
      },
      kycDocuments: [
        {
          kind: "pan",
          contentType: "application/pdf",
          size: 26881,
          path: "business-kyc/private-owner-id/file",
        },
      ],
    },
  );

  assert.equal(application.businessId, "business-1");
  assert.equal(application.registrationRevision, "profile-update-revision");
  assert.equal(application.contactEmail, "business@example.com");
  assert.equal(application.ownerEmail, "owner@example.com");
  assert.equal(application.ownerName, "Business Owner");
  assert.equal(application.createdAt, "2026-11-27T06:18:43.000Z");
  assert.equal(application.pan, "ABCDE1234F");
  assert.deepEqual(application.kycDetails, {
    username: "Aarav",
    email: "kyc@example.com",
    mobile: "9876543210",
    line1: "Market Road",
    city: "Hyderabad",
    state: "Telangana",
    pincode: "500001",
    bankName: "Fixture Bank",
    accountNumber: "00123456789",
    ifsc: "ABCD0123456",
    merchantId: "merchant-1",
    upiId: "owner@example",
  });
  assert.deepEqual(application.kycDocuments, ["pan"]);
  assert.equal("ownerUid" in application, false);
  assert.equal(JSON.stringify(application).includes("business-kyc"), false);
});
