import assert from "node:assert/strict";
import test from "node:test";

import {
  appleServerStatusLifecycle,
  appleTransactionLifecycle,
} from "./apple_subscription_lifecycle.ts";

const nowMs = Date.parse("2026-08-28T12:00:00.000Z");

function trialPayload(overrides: Record<string, unknown> = {}) {
  return {
    productId: "bil_premium_ai_coach",
    purchaseDate: nowMs,
    expiresDate: Date.parse("2026-09-04T12:00:00.000Z"),
    offerType: 1,
    offerDiscountType: "FREE_TRIAL",
    ...overrides,
  };
}

test("recognizes trials for both Premium AI Coach subscription products", () => {
  for (
    const productId of [
      "bil_premium_ai_coach",
      "bil_premium_ai_coach_annual",
    ]
  ) {
    assert.equal(
      appleTransactionLifecycle(trialPayload({ productId }), nowMs),
      "trial",
    );
  }
});

test("recognizes a signed seven-day free trial for both regular Premium products", () => {
  for (const productId of ["bil_premium", "bil_premium_annual"]) {
    const payload = trialPayload({ productId, environment: "Production" });
    assert.equal(appleTransactionLifecycle(payload, nowMs), "trial");
    assert.equal(
      appleTransactionLifecycle({ ...payload, expiresDate: undefined }, nowMs),
      "expired",
    );
    assert.equal(
      appleTransactionLifecycle({
        ...payload,
        offerDiscountType: "PAY_AS_YOU_GO",
        price: 1000,
      }, nowMs),
      "active",
    );
  }
});

test("preserves a trial when App Store Server status is active", () => {
  assert.equal(appleServerStatusLifecycle(1, "trial"), "trial");
  assert.equal(appleServerStatusLifecycle(1, "active"), "active");
});

test("expiry and revocation override trial metadata", () => {
  assert.equal(
    appleTransactionLifecycle(trialPayload({ expiresDate: nowMs }), nowMs),
    "expired",
  );
  assert.equal(
    appleTransactionLifecycle(trialPayload({ revocationDate: nowMs }), nowMs),
    "revoked",
  );
});

test("fails closed for discounted intros, malformed metadata, and unknown ids", () => {
  assert.equal(
    appleTransactionLifecycle(
      trialPayload({ offerDiscountType: "PAY_AS_YOU_GO", price: 1 }),
      nowMs,
    ),
    "active",
  );
  assert.equal(
    appleTransactionLifecycle(trialPayload({ offerType: 2 }), nowMs),
    "active",
  );
  assert.equal(
    appleTransactionLifecycle(
      trialPayload({ productId: "bil_ai_boost" }),
      nowMs,
    ),
    "active",
  );
  assert.equal(
    appleTransactionLifecycle(trialPayload({ expiresDate: undefined }), nowMs),
    "expired",
  );
  for (
    const productId of [
      null,
      "",
      "BIL_PREMIUM",
      "bil_premium_annual ",
      "bil_premium_legacy",
      " bil_premium_ai_coach",
      "bil_premium_ai_coach ",
      "BIL_PREMIUM_AI_COACH",
      "premium_ai_coach",
    ]
  ) {
    assert.equal(
      appleTransactionLifecycle(trialPayload({ productId }), nowMs),
      "revoked",
    );
  }
});

test("exact Boost consumable stays valid but aliases are revoked", () => {
  assert.equal(
    appleTransactionLifecycle({ productId: "bil_ai_boost" }, nowMs),
    "active",
  );
  for (
    const productId of [
      " bil_ai_boost",
      "bil_ai_boost ",
      "BIL_AI_BOOST",
      "bil_ai_boost_legacy",
    ]
  ) {
    assert.equal(
      appleTransactionLifecycle({ productId }, nowMs),
      "revoked",
    );
  }
});

test("accepts explicit zero price only for an introductory known subscription", () => {
  assert.equal(
    appleTransactionLifecycle(
      trialPayload({ offerDiscountType: undefined, price: 0 }),
      nowMs,
    ),
    "trial",
  );
});

test("requires one exact seven-day signed Apple trial window", () => {
  assert.equal(
    appleTransactionLifecycle(trialPayload({ purchaseDate: undefined }), nowMs),
    "active",
  );
  assert.equal(
    appleTransactionLifecycle(
      trialPayload({
        expiresDate: Date.parse("2026-09-05T12:00:00.000Z"),
      }),
      nowMs,
    ),
    "active",
  );
  assert.equal(
    appleTransactionLifecycle(
      trialPayload({
        purchaseDate: Date.parse("2026-08-29T12:00:00.000Z"),
      }),
      nowMs,
    ),
    "active",
  );
});

test("maps server lifecycle failures without silently granting access", () => {
  assert.equal(appleServerStatusLifecycle(2, "trial"), "expired");
  assert.equal(appleServerStatusLifecycle(3, "trial"), "billing_retry");
  assert.equal(appleServerStatusLifecycle(4, "trial"), "grace_period");
  assert.equal(appleServerStatusLifecycle(5, "trial"), "revoked");
  assert.equal(appleServerStatusLifecycle(1, "suspended"), "revoked");
  assert.equal(appleServerStatusLifecycle(4, "suspended"), "revoked");
  assert.equal(appleServerStatusLifecycle(0, "unexpected"), "revoked");
});

test("accelerated signed Sandbox free trials use Apple's expiry for each subscription", () => {
  for (
    const productId of [
      "bil_premium",
      "bil_premium_annual",
      "bil_premium_ai_coach",
      "bil_premium_ai_coach_annual",
    ]
  ) {
    const payload = trialPayload({
      productId,
      environment: "Sandbox",
      expiresDate: nowMs + 3 * 60 * 1000,
    });
    assert.equal(appleTransactionLifecycle(payload, nowMs), "trial");
    assert.equal(
      appleTransactionLifecycle(payload, nowMs + 3 * 60 * 1000),
      "expired",
    );
    assert.equal(
      appleTransactionLifecycle({ ...payload, revocationDate: nowMs }, nowMs),
      "revoked",
    );
  }
});

test("Sandbox acceleration does not invent production trials or extend signed boundaries", () => {
  const shortTrial = trialPayload({ expiresDate: nowMs + 60 * 1000 });
  for (const environment of [undefined, "Production", "unknown"]) {
    assert.equal(
      appleTransactionLifecycle({ ...shortTrial, environment }, nowMs),
      "active",
    );
  }
  assert.equal(
    appleTransactionLifecycle({
      ...shortTrial,
      environment: "Sandbox",
      offerType: 2,
    }, nowMs),
    "active",
  );
  assert.equal(
    appleTransactionLifecycle({
      ...shortTrial,
      environment: "Sandbox",
      offerDiscountType: "PAY_UP_FRONT",
      price: 500,
    }, nowMs),
    "active",
  );
  assert.equal(
    appleTransactionLifecycle(
      trialPayload({
        environment: "Sandbox",
        expiresDate: nowMs + 8 * 24 * 60 * 60 * 1000,
      }),
      nowMs,
    ),
    "active",
  );
});
