
const assert = require("node:assert/strict");
const test = require("node:test");
const {maskedBankAccount, parseBankAccount, requireOwnerApproval} = require("./payment_verification");
const {hasVerifiedBankAccount} = require("./customer_memberships");

test("bank input preserves leading zeros and validates name, IFSC, UPI ID and confirmation", () => {
  const input = {
    accountHolderName: "  Asha  Rao ", accountNumber: "001234567890",
    confirmAccountNumber: "001234567890", ifsc: "hdfc0000053", bankName: " Sample  Bank ",
    upiId: " Sample.Owner@bank ",
  };
  assert.deepEqual(parseBankAccount(input), {
    accountHolderName: "Asha Rao", accountNumber: "001234567890", ifsc: "HDFC0000053", bankName: "Sample Bank",
    upiId: "Sample.Owner@bank",
  });
  for (const invalid of [{accountHolderName: "!!"}, {bankName: "!!"}, {accountNumber: 12345},
    {accountNumber: ""}, {ifsc: "ABCDEXYZ000"}, {confirmAccountNumber: "1234567890"}]) {
    assert.throws(() => parseBankAccount({...input, ...invalid}), {code: "invalid-argument"});
  }
  for (const upiId of [undefined, " ", "sample.owner", "sample owner@bank"]) {
    assert.throws(() => parseBankAccount({...input, upiId}), {code: "invalid-argument", message: /UPI ID/});
  }
});

test("UPI ID alone is enough and account confirmation can be omitted", () => {
  const upiId = "sample.owner@bank";
  assert.deepEqual(parseBankAccount({upiId}), {
    upiId, bankName: "", accountHolderName: "", accountNumber: "", ifsc: "",
  });
  assert.equal(parseBankAccount({upiId, accountNumber: "0012345"}).accountNumber, "0012345");
});

test("bank verification accepts an approved business without a second review", () => {
  const business = {ownerUid: "owner", published: true, status: "active", registrationRevision: "review-1"};
  const assignment = {businessId: "business", businessRole: "owner"};
  assert.throws(() => requireOwnerApproval({...business, status: "pending"}, assignment, "owner", "business"), {code: "failed-precondition"});
  assert.throws(() => requireOwnerApproval(business, assignment, "other", "business"), {code: "permission-denied"});
  assert.equal(requireOwnerApproval(business, assignment, "owner", "business"), "review-1");
});

test("approved bank summaries retain the UPI ID and mask the account number", () => {
  const legacyAccount = {bankName: "Sample Bank", accountHolderName: "Sample Owner",
    accountNumber: "1234560042", ifsc: "HDFC0000053"};
  const legacySummary = {
    bankName: "Sample Bank", accountHolderName: "Sample Owner", accountNumberLast4: "0042", ifsc: "HDFC0000053",
  };
  assert.deepEqual(maskedBankAccount(legacyAccount), legacySummary);
  assert.deepEqual(maskedBankAccount({...legacyAccount, upiId: "sample.owner@bank"}), {
    ...legacySummary, upiId: "sample.owner@bank",
  });
});

test("only a manual approval for the current application unlocks publishing", () => {
  const business = {registrationRevision: "review-1"};
  const verified = {provider: "manual", status: "verified", registrationRevision: "review-1"};
  assert.ok(hasVerifiedBankAccount(business, verified));
  assert.ok(!hasVerifiedBankAccount(business, {...verified, status: "pending"}));
  assert.ok(!hasVerifiedBankAccount(business, {...verified, provider: "previous"}));
  assert.ok(!hasVerifiedBankAccount(business, {status: "verified"}));
  assert.ok(!hasVerifiedBankAccount({...business, registrationRevision: "review-2"}, verified));
});
