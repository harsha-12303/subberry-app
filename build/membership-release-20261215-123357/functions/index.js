const onboarding = require("./business_onboarding");
const drafts = require("./business_drafts");
const customer = require("./customer_memberships");
const payments = require("./payment_verification");
const checkout = require("./customer_membership_payments");
const catalog = require("./customer_catalog");
const membershipLevels = require("./business_membership_levels");

// Use separate trigger names so the US triggers remain available during cutover.
const triggerSuffix = process.env.SUBBERRY_FIRESTORE_DATABASE === "subberry-mumbai" ? "Mumbai" : "";

exports.resolveBusinessWorkspace = onboarding.resolveBusinessWorkspace;
exports.registerBusinessApplication = onboarding.registerBusinessApplication;
exports.withdrawBusinessApplication = onboarding.withdrawBusinessApplication;
exports.reviewBusinessApplication = onboarding.reviewBusinessApplication;
exports.listBusinessApplications = onboarding.listBusinessApplications;
exports.viewBusinessKycDocument = onboarding.viewBusinessKycDocument;
exports.loadBusinessRegistrationDraft = drafts.loadBusinessRegistrationDraft;
exports.saveBusinessRegistrationDraft = drafts.saveBusinessRegistrationDraft;
exports["syncBusinessMembershipLevel" + triggerSuffix] = membershipLevels.syncBusinessMembershipLevel;
exports.createBusinessMembership = require("./business_plans").createBusinessMembership;
exports.listCustomerCatalog = catalog.listCustomerCatalog;
exports["syncCustomerCatalogBusiness" + triggerSuffix] = catalog.syncCustomerCatalogBusiness;
exports["syncCustomerCatalogPlan" + triggerSuffix] = catalog.syncCustomerCatalogPlan;
exports["syncCustomerCatalogBank" + triggerSuffix] = catalog.syncCustomerCatalogBank;
exports.activateCustomerTestMembership = customer.activateCustomerTestMembership;
exports.activateFreeCustomerMembership = customer.activateFreeCustomerMembership;
exports.quoteCustomerTestBill = customer.quoteCustomerTestBill;
exports.simulateCustomerQualifyingVisit = customer.simulateCustomerQualifyingVisit;
exports.prepareCustomerMembershipCheckout = checkout.prepareCustomerMembershipCheckout;
exports.quoteCustomerBill = checkout.quoteCustomerBill;
exports.prepareDirectCustomerBillPayment = checkout.prepareDirectCustomerBillPayment;
exports.prepareCustomerBillCheckout = checkout.prepareCustomerBillCheckout;
exports.abandonCustomerBillCheckout = checkout.abandonCustomerBillCheckout;
exports.verifyCustomerMembershipCheckout = checkout.verifyCustomerMembershipCheckout;
exports.razorpayMembershipWebhook = checkout.razorpayMembershipWebhook;
exports["notifyCustomerPlanUpdate" + triggerSuffix] = customer.notifyCustomerPlanUpdate;
exports["notifyCustomerProfileUpdate" + triggerSuffix] = customer.notifyCustomerProfileUpdate;
exports.verifyBusinessBankAccount = payments.verifyBusinessBankAccount;
exports.loadOwnBusinessBankAccount = payments.loadOwnBusinessBankAccount;
exports.listBusinessBankReviews = payments.listBusinessBankReviews;
exports.loadBusinessBankReview = payments.loadBusinessBankReview;
exports.reviewBusinessBankAccount = payments.reviewBusinessBankAccount;

require("./mumbai_cutover").gateMumbaiHttpFunctions(module.exports);
