const {FieldValue} = require("firebase-admin/firestore");
const {collections} = require("./firestore_paths");

const titles = {
  business: {
    pending: "Business verification pending",
    corrections_requested: "Business corrections requested",
    rejected: "Business application rejected",
    approved: "Business verified",
    withdrawn: "Business application withdrawn",
    suspended: "Business access suspended",
  },
  business_edit: {
    pending: "Business edit request submitted",
    corrections_requested: "Corrections requested for your business edits",
    rejected: "Business edit request rejected",
    approved: "Business changes approved",
  },
  payment: {
    pending: "Bank verification started",
    under_review: "Bank verification under review",
    action_required: "Bank verification needs attention",
    rejected: "Bank verification failed",
    verified: "Bank account verified",
    summary_pending: "Bank details submitted for review",
    summary_rejected: "Bank details need to be resubmitted",
  },
};

function recordVerificationNotice(transaction, businessRef, type, status, remarks = "") {
  transaction.create(businessRef.collection(collections.businessVerificationNotices).doc(), {
    type,
    status,
    title: titles[type][status],
    remarks,
    createdAt: FieldValue.serverTimestamp(),
    read: false,
  });
}

module.exports = {recordVerificationNotice};
