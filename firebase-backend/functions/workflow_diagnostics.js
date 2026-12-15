const {randomUUID} = require("node:crypto");
const logger = require("firebase-functions/logger");
const {HttpsError} = require("firebase-functions/v2/https");

const traceIdPattern = /^[a-f0-9]{32}$/;

function traceRegistration(operation, handler, log = logger) {
  return traceWorkflow("business_registration", operation, handler, {
    log, label: "Registration", failureMessage: "Could not complete the business request. Try again.",
  });
}

function traceWorkflow(feature, operation, handler, {
  log = logger, label = "Customer", failureMessage = "Could not complete the request. Try again.",
} = {}) {
  return async (request) => {
    const supplied = request.data?.traceId;
    const traceId = typeof supplied === "string" && traceIdPattern.test(supplied) ?
      supplied : randomUUID().replaceAll("-", "");
    const context = {feature, layer: "functions", operation, traceId};
    const startedAt = performance.now();
    log.info(label + " operation started", {...context, status: "started"});
    try {
      const result = await handler(request, async (step, action) => {
        const started = performance.now();
        try {
          return await action();
        } finally {
          log.info(label + " operation step", {
            ...context, step, durationMs: Math.round(performance.now() - started),
          });
        }
      });
      log.info(label + " operation completed", {...context, status: "succeeded", durationMs: Math.round(performance.now() - startedAt)});
      return result;
    } catch (error) {
      const errorCode = error instanceof HttpsError ? error.code : "unexpected";
      const report = {...context, status: "failed", errorCode, durationMs: Math.round(performance.now() - startedAt)};
      if (["internal", "data-loss", "unexpected"].includes(errorCode)) {
        log.error(label + " operation failed", report);
      } else {
        log.warn(label + " operation failed", report);
      }
      if (error instanceof HttpsError) throw error;
      throw new HttpsError("internal", failureMessage);
    }
  };
}

module.exports = {traceRegistration, traceWorkflow};
