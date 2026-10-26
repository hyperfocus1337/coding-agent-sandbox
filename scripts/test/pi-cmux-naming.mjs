#!/usr/bin/env node
// Run with node scripts/test/pi-cmux-naming.mjs. No model request is made.
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import naming from "../cmux/pi-cmux-naming.ts";

const directory = mkdtempSync(join(tmpdir(), "pi-cmux-naming-test-"));
const original = process.env.CMUX_PI_STATE_FILE;
const realNow = Date.now;
const realInterval = globalThis.setInterval;
const realClearInterval = globalThis.clearInterval;
const handlers = new Map();
let tick;
let now = realNow();
let calls = 0;
let idle = true;
let queued = false;
let response;
let complete;
let signal;
let lastRequest;
let sessionId = "33333333-3333-4333-8333-333333333333";
const flush = () => new Promise((resolve) => setImmediate(resolve));
const record = () => JSON.parse(readFileSync(join(directory, "naming-result"), "utf8"));
const permit = (enabled = true, expires = now / 1000 + 15) =>
  writeFileSync(
    join(directory, "naming-control"),
    JSON.stringify({ enabled, expires_at: expires }),
  );
const message = (role, text) => ({
  type: "message",
  message: { role, content: [{ type: "text", text }] },
});
const ctx = {
  model: { id: "test-model" },
  isIdle: () => idle,
  hasPendingMessages: () => queued,
  sessionManager: {
    getSessionId: () => sessionId,
    getBranch: () => [
      message("user", "Fix Pi naming"),
      message("toolResult", "SECRET TOOL OUTPUT"),
      message("assistant", "Add container title generation"),
    ],
  },
  modelRegistry: {
    streamSimple(model, request, options) {
      calls++;
      signal = options.signal;
      lastRequest = request;
      assert.equal(model.id, "test-model");
      assert.equal(request.tools, undefined);
      return {
        result: () =>
          response ??
          Promise.resolve({
            stopReason: "stop",
            content: [{ type: "text", text: '"Debug Pi naming"\nextra output' }],
          }),
      };
    },
  },
};

try {
  delete process.env.CMUX_PI_STATE_FILE;
  naming({ on: (name, handler) => handlers.set(name, handler) });
  assert.equal(handlers.size, 0, "inactive outside the launcher");
  process.env.CMUX_PI_STATE_FILE = join(directory, "state");
  Date.now = () => now;
  globalThis.setInterval = (callback) => {
    tick = callback;
    return { unref() {} };
  };
  globalThis.clearInterval = () => {
    tick = undefined;
  };
  naming({ on: (name, handler) => handlers.set(name, handler) });
  handlers.get("session_start")({}, ctx);
  assert.equal(record().title, undefined);
  assert.equal(record().session_id, sessionId, "identity is published without naming permission");

  await tick();
  await flush();
  assert.equal(calls, 0, "no permission file means no model request");
  permit(false);
  handlers.get("agent_settled")({}, ctx);
  await flush();
  permit(true, now / 1000 - 1);
  await tick();
  await flush();
  assert.equal(calls, 0, "disabled or expired permission fails closed");

  permit();
  idle = false;
  await tick();
  idle = true;
  queued = true;
  await tick();
  queued = false;
  assert.equal(calls, 0, "busy and queued work cannot start naming");
  handlers.get("agent_settled")({}, ctx);
  await flush();
  assert.equal(calls, 1);
  assert.equal(record().title, "Debug Pi naming");
  assert(!lastRequest.messages[0].content.includes("SECRET TOOL OUTPUT"));
  assert(!JSON.stringify(record()).includes("Fix Pi naming"), "no transcript crosses the channel");
  assert.equal(readFileSync(join(directory, "naming-result"), "utf8").length < 2048, true);
  await tick();
  await flush();
  assert.equal(calls, 1, "unchanged idle sessions do not keep naming");

  handlers.get("agent_start")({}, ctx);
  handlers.get("agent_settled")({}, ctx);
  await flush();
  assert.equal(calls, 1, "new work obeys the 180-second cooldown");
  now += 180001;
  permit();
  response = new Promise((resolve) => {
    complete = resolve;
  });
  await tick();
  await flush();
  assert.equal(calls, 2);
  handlers.get("agent_start")({}, ctx);
  assert.equal(signal.aborted, true, "new work cancels a title request");
  complete({ stopReason: "stop", content: [{ type: "text", text: "Stale title" }] });
  await flush();
  assert.equal(record().title, undefined, "stale results cannot publish");

  now += 180001;
  permit();
  response = Promise.reject(new Error("provider unavailable"));
  await tick();
  await flush();
  assert.equal(calls, 3);
  await tick();
  await flush();
  assert.equal(calls, 3, "failed requests also obey the cooldown");

  now += 180001;
  permit();
  response = new Promise((resolve) => {
    complete = resolve;
  });
  await tick();
  await flush();
  handlers.get("session_shutdown")();
  assert.equal(signal.aborted, true);
  assert.equal(tick, undefined, "shutdown clears the timer");
  complete({ stopReason: "stop", content: [{ type: "text", text: "Old session title" }] });
  await flush();
  assert.equal(record().title, undefined);
  assert.equal(record().session_id, undefined, "shutdown clears the session mapping");
  const oldEpoch = record().epoch;
  sessionId = "44444444-4444-4444-8444-444444444444";
  handlers.get("session_start")({}, ctx);
  assert.notEqual(record().epoch, oldEpoch, "session replacement has a fresh identity");
  assert.equal(record().session_id, sessionId, "replacement publishes the new Pi session ID");
  handlers.get("session_shutdown")();
  handlers.get("session_shutdown")();
  console.log(
    "PASS: naming permission, title generation, filtering, cooldown, stale results, and shutdown",
  );
} finally {
  globalThis.setInterval = realInterval;
  globalThis.clearInterval = realClearInterval;
  Date.now = realNow;
  if (original === undefined) delete process.env.CMUX_PI_STATE_FILE;
  else process.env.CMUX_PI_STATE_FILE = original;
  rmSync(directory, { recursive: true, force: true });
}
