const {getFirestore: adminFirestore} = require("firebase-admin/firestore");
const {defineString} = require("firebase-functions/params");

const database = defineString("SUBBERRY_FIRESTORE_DATABASE", {default: "(default)"});

function getFirestore() {
  const databaseId = process.env.SUBBERRY_FIRESTORE_DATABASE;
  return !databaseId || databaseId === "(default)" ? adminFirestore() : adminFirestore(databaseId);
}

module.exports = {database, getFirestore};
