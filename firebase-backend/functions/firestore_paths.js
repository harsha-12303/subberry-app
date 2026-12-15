const collections = Object.freeze({
  adminAuditLogs: "adminAuditLogs",
  bankDetails: "bankdetails",
  bankVerificationRequests: "bankVerificationRequests",
  businessApplicationDrafts: "businessApplicationDrafts",
  businessProfileEditRequests: "businessProfileEditRequests",
  businessDetails: "Business details",
  businessKyc: "business kyc",
  businessRegistrations: "business register",
  businessRegistrationIds: "businessRegistrationIds",
  businesses: "businesses",
  businessUsers: "businessUsers",
  customers: "customers",
  customerMemberships: "customerMemberships",
  customerCatalog: "customerCatalog",
  customerCatalogMetadata: "customerCatalogMetadata",
  customerMembershipKeys: "customerMembershipKeys",
  customerMembershipPayments: "customerMembershipPayments",
  loyaltyMembers: "loyaltyMembers",
  membershipLevels: "membershipLevels",
  notifications: "notifications",
  businessVerification: "verification",
  businessVerificationNotices: "verificationNotices",
  plans: "plans",
  portalProfiles: "portalProfiles",
  privateBusinessRecords: "private",
  subscriptions: "subscriptions",
  supportTickets: "supportTickets",
  transactions: "transactions",
});

const documents = Object.freeze({
  businessApplication: "application",
  paymentVerification: "payment",
  bankAccountSummary: "bankAccountSummary",
  standardMembershipLevels: "standard",
});

module.exports = {collections, documents};
