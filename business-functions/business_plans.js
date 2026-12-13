const {FieldValue} = require("firebase-admin/firestore");
const {getFirestore} = require("./firestore_database");

const {HttpsError, onCall} = require("firebase-functions/v2/https");
const {hasVerifiedBankAccount, identifier, isCustomerBusiness, paymentVerificationRef} = require("./customer_memberships");
const {collections} = require("./firestore_paths");
const {traceWorkflow} = require("./workflow_diagnostics");

const managerRoles = ["owner", "admin", "manager"];
const verifiedStatuses = ["approved", "verified"];
const positiveInt = (value) => Number.isSafeInteger(value) && value > 0;
const discountPercent = (value) => Number.isFinite(value) && value > 0 && value <= 100;

function newMembershipPlan(plan) {
  if (plan?.planType !== "purchaseMembership" || typeof plan.name !== "string" ||
      !plan.name.trim() || typeof plan.enabled !== "boolean" || plan.basePricePaise !== 100 ||
      plan.validity?.value !== 1 || plan.validity.unit !== "years" ||
      !positiveInt(plan.minimumBillPaise) || !discountPercent(plan.startingDiscountPercent) ||
      !discountPercent(plan.maximumDiscountPercent) || plan.maximumDiscountPercent < plan.startingDiscountPercent ||
      !discountPercent(plan.discountIncreasePercent) || !discountPercent(plan.discountDecreasePercent) ||
      !positiveInt(plan.qualifyingPurchasesPerIncrease) || !positiveInt(plan.inactivityPeriodDays)) {
    throw new HttpsError("invalid-argument", "Check the membership's discount settings and try again.");
  }

  return {
    name: plan.name.trim(), enabled: plan.enabled, planType: plan.planType,
    description: typeof plan.description === "string" ? plan.description : "",
    branches: Array.isArray(plan.branches) ? plan.branches.filter((branch) => typeof branch === "string") : [],
    basePricePaise: 100, validity: {value: 1, unit: "years"},
    minimumBillPaise: plan.minimumBillPaise, startingDiscountPercent: plan.startingDiscountPercent,
    maximumDiscountPercent: plan.maximumDiscountPercent, discountIncreasePercent: plan.discountIncreasePercent,
    discountDecreasePercent: plan.discountDecreasePercent,
    qualifyingPurchasesPerIncrease: plan.qualifyingPurchasesPerIncrease, inactivityPeriodDays: plan.inactivityPeriodDays,
  };
}

async function createBusinessMembership(request) {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in to your business workspace.");
  const businessId = identifier(request.data?.businessId);
  const role = request.auth.token.businessRole;
  const accessError = () => new HttpsError("permission-denied", "You don't have access to manage this business's membership.");
  if (request.auth.token.businessId !== businessId || !managerRoles.includes(role)) throw accessError();

  const plan = newMembershipPlan(request.data?.plan);
  const db = getFirestore();
  const businessRef = db.collection(collections.businesses).doc(businessId);
  const assignmentRef = db.collection(collections.businessUsers).doc(uid);
  const plans = businessRef.collection(collections.plans);
  const planRef = plans.doc("membership");
  const duplicateError = () => new HttpsError("already-exists", "This business already has a membership. Open Plans to edit it.");

  try {
    return await db.runTransaction(async (transaction) => {
      const [business, assignment, payment] = await transaction.getAll(
        businessRef, assignmentRef, paymentVerificationRef(businessRef),
      );
      const {businessId: assignedBusinessId, businessRole, verificationStatus = "approved"} = assignment.data() ?? {};
      if (!isCustomerBusiness(business.data()) || assignedBusinessId !== businessId ||
          businessRole !== role || !verifiedStatuses.includes(verificationStatus)) throw accessError();
      if (!(await transaction.get(plans.limit(1))).empty) throw duplicateError();
      if (plan.enabled && !hasVerifiedBankAccount(business.data(), payment.data())) {
        throw new HttpsError("failed-precondition", "Complete bank account verification before publishing your membership.");
      }
      transaction.create(planRef, {...plan, updatedAt: FieldValue.serverTimestamp()});
      return {planId: planRef.id};
    });
  } catch (error) {
    if (error.code === 6) throw duplicateError();
    throw error;
  }
}

exports.createBusinessMembership = onCall({region: "asia-south1"},
  traceWorkflow("business_memberships", "createBusinessMembership", createBusinessMembership, {label: "Business membership"}));
