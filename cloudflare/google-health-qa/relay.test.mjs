import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

import worker from "./worker.mjs";

const origin = "https://diary-stage.example";
const callback = origin + "/google-health/return";
const env = {
  BIL_GOOGLE_HEALTH_MODE: "isolated-qa",
  BIL_GOOGLE_HEALTH_QA_WEB_ORIGIN: origin,
};
const state = "abcdefghijklmnopqrstuvwxyz0123456789abcdefg";

function handle(url = callback, bindings = env, method = "GET") {
  return worker.fetch(new Request(url, { method }), bindings);
}

function runInline(html, location, { close = true } = {}) {
  const script = /<script nonce="[^"]+">([\s\S]+)<\/script>/.exec(html)?.[1];
  assert.ok(script);
  const sequence = [];
  const node = {};
  const payloads = [];
  const sandbox = {
    location,
    history: {
      replaceState(preservedState, title, path) {
        assert.equal(preservedState, null);
        assert.equal(title, "");
        assert.equal(path, "/google-health/return");
        sequence.push("scrubbed");
      },
    },
    get BroadcastChannel() {
      assert.deepEqual(sequence, ["scrubbed"]);
      return class {
        constructor(channel) {
          this.channel = channel;
        }
        postMessage(text) {
          sequence.push("sent");
          payloads.push({ channel: this.channel, body: JSON.parse(text) });
        }
        close() {
          if (close) sequence.push("closed");
        }
      };
    },
    document: {
      getElementById(id) {
        assert.equal(id, "status");
        return node;
      },
    },
    addEventListener(name, listener) {
      assert.equal(name, "DOMContentLoaded");
      listener();
    },
    URLSearchParams,
  };
  vm.runInNewContext(script, sandbox);
  return { sequence, message: node.textContent, payloads };
}

test("relay has no configured routes, public workers.dev or default mode", () => {
  const config = JSON.parse(readFileSync(new URL("./wrangler.jsonc", import.meta.url), "utf8"));
  assert.equal(config.workers_dev, false);
  assert.equal(config.preview_urls, false);
  assert.deepEqual(config.routes, []);
  assert.equal(config.observability.enabled, false);

  for (const [url, bindings, method] of [
    [callback, {}, "GET"],
    [callback, { ...env, BIL_GOOGLE_HEALTH_MODE: "production" }, "GET"],
    [callback, { ...env, BIL_GOOGLE_HEALTH_QA_WEB_ORIGIN: origin + "/" }, "GET"],
    ["https://bilhealth.com/google-health/return", {
      ...env, BIL_GOOGLE_HEALTH_QA_WEB_ORIGIN: "https://bilhealth.com",
    }, "GET"],
    ["https://diary-stage.example.invalid/google-health/return", env, "GET"],
    [origin + "/google-health/not-return", env, "GET"],
    [callback, env, "POST"],
  ]) {
    assert.equal(handle(url, bindings, method).status, 404);
  }
});

test("inert relay scrubs before messaging and never loads external scripts", async () => {
  const response = handle();
  assert.equal(response.status, 200);
  assert.match(response.headers.get("cache-control"), /no-store/);
  assert.equal(response.headers.get("referrer-policy"), "no-referrer");
  assert.match(response.headers.get("content-security-policy"), /default-src 'none'/);
  assert.match(response.headers.get("content-security-policy"), /frame-ancestors 'none'/);
  const html = await response.text();
  assert.ok(!html.includes("src="));
  assert.ok(!html.includes("href="));
  const output = runInline(html, {
    hash: "#" + new URLSearchParams({ state, code: "4/example-provider-code" }),
    search: "",
  });
  assert.deepEqual(output.sequence, ["scrubbed", "sent", "closed"]);
  assert.deepEqual(output.payloads, [{
    channel: "bil-google-health-qa:" + state,
    body: { code: "4/example-provider-code", state },
  }]);
  assert.ok(!output.message.includes("example-provider-code"));
});

test("query hints, duplicate states, bearer tokens and unknown keys are removed without handoff", async () => {
  const html = await handle().text();
  for (const [fragment, search] of [
    ["state=" + state + "&code=code", "?continue=https://attacker.example/"],
    ["state=" + state + "&state=" + state + "&code=code", ""],
    ["state=" + state + "&access_token=oauth-token", ""],
    ["state=" + state + "&code=code&owner=other", ""],
    ["state=invalid&code=code", ""],
  ]) {
    const output = runInline(html, { hash: "#" + fragment, search });
    assert.deepEqual(output.sequence, ["scrubbed"]);
    assert.deepEqual(output.payloads, []);
  }
});

test("provider consent cancellation is relayed as a code-free result", async () => {
  const html = await handle().text();
  const outcome = runInline(html, {
    hash: "#" + new URLSearchParams({ state, error: "access_denied" }),
    search: "",
  });
  assert.deepEqual(outcome.payloads, [{
    channel: "bil-google-health-qa:" + state,
    body: { error: "access_denied", state },
  }]);
});
