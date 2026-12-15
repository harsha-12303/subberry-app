const assert = require("node:assert/strict");
const {test} = require("node:test");
const {HttpsError} = require("firebase-functions/v2/https");
const {traceRegistration} = require("./workflow_diagnostics");

test("registration diagnostics preserve a valid trace ID and exclude request payloads", async () => {
  const events = [];
  const traceId = "0123456789abcdef0123456789abcdef";
  const handler = traceRegistration("registerBusinessApplication", async () => ({saved: true}), {
    info: (_, event) => events.push(event),
  });
  assert.deepEqual(await handler({data: {traceId, ownerEmail: "private@example.test"}}), {saved: true});
  assert.deepEqual(events.map(({status}) => status), ["started", "succeeded"]);
  assert.ok(events.every((event) => event.traceId === traceId));
  assert.doesNotMatch(JSON.stringify(events), /private@example\.test/);
});

test("registration diagnostics discard malformed IDs and preserve callable failures", async () => {
  const events = [];
  const rejection = new HttpsError("permission-denied", "Sensitive details");
  const handler = traceRegistration("saveBusinessRegistrationDraft", async () => { throw rejection; }, {
    info: (_, event) => events.push(event),
    warn: (_, event) => events.push(event),
  });
  await assert.rejects(handler({data: {traceId: "private@example.test"}}), (error) => error === rejection);
  assert.match(events[0].traceId, /^[a-f0-9]{32}$/);
  assert.equal(events[1].traceId, events[0].traceId);
  assert.equal(events[1].errorCode, "permission-denied");
  assert.doesNotMatch(JSON.stringify(events), /Sensitive details|private@example\.test/);
});

test("unexpected failures surface a safe callable error", async () => {
  const events = [];
  const handler = traceRegistration("registerBusinessApplication", async () => { throw new Error("Private payload"); }, {
    info: (_, event) => events.push(event),
    error: (_, event) => events.push(event),
  });
  await assert.rejects(handler({data: {}}), (error) =>
    error instanceof HttpsError && error.code === "internal" && !error.message.includes("Private payload"));
  assert.equal(events[1].errorCode, "unexpected");
  assert.doesNotMatch(JSON.stringify(events), /Private payload/);
});
