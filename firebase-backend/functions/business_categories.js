const {HttpsError} = require("firebase-functions/v2/https");

const categories = [
  "Food & Dining",
  "Fitness",
  "Pet Care",
  "Salon & Grooming",
  "Retail & Shopping",
  "Health & Wellness",
  "Movies & Entertainment",
  "More",
];

const byLabel = new Map(categories.map((category) => [category.toLowerCase(), category]));
for (const [alias, category] of [
  ["cafés", "Food & Dining"],
  ["cafes", "Food & Dining"],
  ["dining", "Food & Dining"],
  ["retail and shopping", "Retail & Shopping"],
  ["shopping", "Retail & Shopping"],
  ["wellness", "Health & Wellness"],
]) {
  byLabel.set(alias, category);
}

function normalizeBusinessCategory(value) {
  const label = typeof value === "string" ? value.trim().normalize("NFC").toLowerCase() : null;
  return label === "" || value == null ? "" : byLabel.get(label);
}

function parseBusinessCategory(value) {
  const category = normalizeBusinessCategory(value);
  if (category === undefined) {
    throw new HttpsError("invalid-argument", "Choose a valid business category.");
  }
  return category;
}

module.exports = {normalizeBusinessCategory, parseBusinessCategory};
