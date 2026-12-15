const {getFirestore} = require("./firestore_database");

let ready = false;
let check;

function cutoverReady() {
  if (ready) return Promise.resolve(true);
  return check ??= getFirestore().doc("deploymentState/mumbaiCutover").get()
    .then((snapshot) => (ready = snapshot.get("ready") === true))
    .catch(() => false)
    .finally(() => { check = undefined; });
}

function gateMumbaiHttpFunctions(functions) {
  if (process.env.SUBBERRY_MUMBAI_CUTOVER_GATE !== "true") return;
  if (process.env.SUBBERRY_FIRESTORE_DATABASE !== "subberry-mumbai") {
    throw new Error("The Mumbai cutover gate requires the Mumbai database.");
  }
  for (const [name, handler] of Object.entries(functions)) {
    const endpoint = handler.__endpoint;
    if (!endpoint?.callableTrigger && !endpoint?.httpsTrigger) continue;
    functions[name] = Object.assign(async (request, response) => {
      if (await cutoverReady()) return handler(request, response);
      // Razorpay retries a non-success response. The app receives a callable error.
      if (endpoint.callableTrigger) {
        return response.status(503).json({
          error: {status: "UNAVAILABLE", message: "The app is updating. Try again shortly."},
        });
      }
      return response.sendStatus(503);
    }, handler);
  }
}

module.exports = {gateMumbaiHttpFunctions};
