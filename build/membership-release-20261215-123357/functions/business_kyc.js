const {randomUUID} = require("node:crypto");
const {getStorage} = require("firebase-admin/storage");
const {HttpsError} = require("firebase-functions/v2/https");

const maxDocumentBytes = 4 * 1024 * 1024;
const uploadLabels = {
  pan: "PAN",
  gst: "GST registration certificate",
  registration: "business registration proof",
  ownerIdentity: "owner identity proof",
  authorization: "authorization letter",
  addressProof: "business address proof",
};
const pdfSignature = Buffer.from("%PDF-");
const pngSignature = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
const isKycUploadKind = (kind) => Object.hasOwn(uploadLabels, kind);
const isPdfName = (name) => typeof name === "string" && /\.pdf$/i.test(name);
const isImageName = (name) => typeof name === "string" && /\.(jpe?g|png)$/i.test(name);
const isAcceptedDocumentName = (name) => isPdfName(name) || isImageName(name);

function validateKycDocuments(input = {}) {
  if (!input || typeof input !== "object" || Array.isArray(input)) {
    throw new HttpsError("invalid-argument", "Choose valid KYC documents.");
  }
  return Object.entries(input).map(([kind, encoded]) => validateKycDocument(kind, encoded));
}

function validateKycDocument(kind, encoded) {
  if (!isKycUploadKind(kind)) {
    throw new HttpsError("invalid-argument", "Unknown KYC document type.");
  }
  const label = uploadLabels[kind];
  if (typeof encoded !== "string" || encoded.length === 0 ||
      encoded.length > Math.ceil(maxDocumentBytes / 3) * 4) {
    throw new HttpsError("invalid-argument", `Upload a PDF, JPG, JPEG, or PNG for ${label}, up to 4 MB.`);
  }
  const bytes = Buffer.from(encoded, "base64");
  if (bytes.length > maxDocumentBytes || bytes.toString("base64") !== encoded) {
    throw new HttpsError("invalid-argument", `Upload a valid PDF, JPG, JPEG, or PNG for ${label}, up to 4 MB.`);
  }
  let contentType;
  if (bytes.length >= pdfSignature.length &&
      bytes.subarray(0, pdfSignature.length).equals(pdfSignature)) {
    contentType = "application/pdf";
  } else if (bytes.length >= pngSignature.length &&
      bytes.subarray(0, pngSignature.length).equals(pngSignature)) {
    contentType = "image/png";
  } else if (bytes.length >= 3 &&
      bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) {
    contentType = "image/jpeg";
  } else {
    throw new HttpsError("invalid-argument", `Upload a valid PDF, JPG, JPEG, or PNG for ${label}, up to 4 MB.`);
  }
  return {kind, bytes, contentType};
}

async function saveKycDocuments(uid, validated) {
  if (validated.length === 0) return {records: [], remove: async () => {}};
  const bucket = getStorage().bucket();
  const folder = `business-kyc/${encodeURIComponent(uid)}/${randomUUID()}`;
  const files = validated.map(({kind, bytes, contentType}) => ({
    kind, bytes, contentType, file: bucket.file(`${folder}/${kind}`),
  }));
  const remove = () => Promise.allSettled(files.map(({file}) => file.delete({ignoreNotFound: true})));
  try {
    for (const {file, bytes, contentType} of files) {
      await file.save(bytes, {
        resumable: false,
        preconditionOpts: {ifGenerationMatch: 0},
        metadata: {
          contentType,
          cacheControl: "private, no-store",
          contentDisposition: "attachment",
        },
      });
    }
  } catch {
    await remove();
    throw new HttpsError("unavailable", "Could not store your KYC documents. Please try again.");
  }
  const records = files.map(({kind, bytes, contentType, file}) => ({
    kind, path: file.name, contentType, size: bytes.length,
  }));
  return {records, remove};
}

module.exports = {
  isKycUploadKind,
  isPdfName,
  isImageName,
  isAcceptedDocumentName,
  validateKycDocument,
  validateKycDocuments,
  saveKycDocuments,
};
