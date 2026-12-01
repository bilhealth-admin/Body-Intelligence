import {
  assert,
  assertEquals,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  handler,
  type StoreBackendHandlerDependencies,
} from "./store_backend.ts";
import { deriveAppleAppAccountToken } from "./apple_purchase_ownership.ts";

const owner = "00000000-0000-4000-8000-000000000001";
const ownerToken = await deriveAppleAppAccountToken(owner);
const googleAccountHash = Array.from(
  new Uint8Array(
    await crypto.subtle.digest("SHA-256", new TextEncoder().encode(owner)),
  ),
  (part) => part.toString(16).padStart(2, "0"),
).join("");
const storePackage = "fixture.bil.test";
const transaction = "fixture-transaction";
const boostSku = "bil_ai_boost";
type RpcError = { code: string; message: string };

function fixture(options: {
  lookupError?: RpcError;
  bindError?: RpcError;
  persistenceError?: RpcError;
  storeError?: Error;
  grantRefunded?: boolean;
} = {}) {
  const calls: string[] = [];
  let consumes = 0;
  const result = (data: unknown, error: RpcError | null = null) =>
    Promise.resolve({ data, error });
  const apple = {
    provider: "apple" as const,
    environment: "sandbox" as const,
    productId: boostSku,
    transactionId: transaction,
    originalTransactionId: "fixture-chain",
    packageOrBundleId: storePackage,
    appAccountToken: ownerToken,
    lifecycle: "active" as const,
  };
  const deps: StoreBackendHandlerDependencies = {
    readEnvironment: (key) =>
      key === "GOOGLE_PLAY_PACKAGE_NAME" ? storePackage : "",
    requireIntegrity: ({ body }) => Promise.resolve(body),
    clients: (() => ({
      auth: {
        auth: { getUser: () => result({ user: { id: owner } }) },
        rpc: (name: string) => {
          calls.push(name);
          return result(null);
        },
      },
      admin: {
        rpc: (name: string, args: Record<string, unknown>) => {
          calls.push(name);
          switch (name) {
            case "bil_resolve_google_purchase_owner":
              return result([], options.lookupError ?? null);
            case "bil_bind_google_purchase_token":
              return result(!options.bindError, options.bindError ?? null);
            case "bil_lookup_ai_boost_owner":
              return result([]);
            case "bil_persist_verified_store_purchase":
              return result({
                active: true,
                lifecycle: "active",
                verified_at: args.p_verified_at,
              }, options.persistenceError ?? null);
            case "bil_credit_ai_boost_verified":
              return result(
                options.grantRefunded
                  ? { credited: false, refunded: true, tokens_granted: 0 }
                  : {
                    credited: true,
                    tokens_granted: 2500,
                    tokens_per_boost: 2500,
                  },
              );
            default:
              throw new Error("Unexpected RPC " + name);
          }
        },
      },
    })) as never,
    verifyGoogle: () => {
      if (options.storeError) throw options.storeError;
      return Promise.resolve({
        ...apple,
        provider: "google",
        productId: "bil_premium",
        googleObfuscatedAccountId: googleAccountHash,
      });
    },
    verifyAppleTransaction: () => {
      if (options.storeError) throw options.storeError;
      return Promise.resolve(apple);
    },
    readAppleTransaction: () => Promise.resolve(apple),
    verifyGoogleConsumable: () =>
      Promise.resolve({
        provider: "google",
        environment: "sandbox",
        packageOrBundleId: storePackage,
        productId: boostSku,
        transactionId: transaction,
        verifiedAt: "2026-11-29T01:00:00Z",
        googleObfuscatedAccountId: googleAccountHash,
        purchaseState: 0,
      }),
    consumeGoogleConsumable: () => {
      consumes++;
      return Promise.resolve();
    },
  };

  return {
    calls,
    consumes: () => consumes,
    async send(
      source: string,
      action = "verify_purchase",
      deliveryVersion?: number,
    ) {
      const response = await handler(
        new Request("https://fixture.invalid", {
          method: "POST",
          headers: {
            authorization: "Bearer fixture",
            "content-type": "application/json",
          },
          body: JSON.stringify({
            source,
            action,
            product_id: action === "verify_ai_boost" ? boostSku : "bil_premium",
            verification_data: transaction,
            delivery_version: deliveryVersion,
            // Even an explicit client finish request cannot consume a refund.
            finish_store: true,
          }),
        }),
        deps,
      );
      return { status: response.status, body: await response.json() };
    },
  };
}

Deno.test("exact Google ownership conflicts stay explicit and stop before granting access", async () => {
  const ownership: RpcError = {
    code: "P0001",
    message: "purchase_owned_by_another_account",
  };
  for (
    const options of [
      { lookupError: ownership },
      { bindError: ownership },
      { persistenceError: ownership },
    ]
  ) {
    const f = fixture(options);
    const { status, body } = await f.send("google_play");
    assertEquals(status, 400);
    assertEquals(body, {
      error: "purchase_owned_by_another_account",
      verified: false,
      entitlement_active: false,
    });
    if (!options.persistenceError) {
      assert(!f.calls.includes("bil_persist_verified_store_purchase"));
      assert(!f.calls.includes("bil_credit_ai_boost_verified"));
    }
    if (options.lookupError) {
      assert(!f.calls.includes("bil_bind_google_purchase_token"));
    }
  }
});

Deno.test("look-alike transport and database errors do not accuse the buyer or disclose raw text", async () => {
  for (
    const { options, expected } of [
      {
        options: {
          lookupError: {
            code: "08006",
            message: "purchase_owned_by_another_account",
          },
        },
        expected: "google_ownership_check_unavailable",
      },
      {
        options: {
          bindError: {
            code: "P0001",
            message: "purchase_owned_by_another_account trace 15",
          },
        },
        expected: "google_ownership_bind_failed",
      },
      {
        options: {
          persistenceError: {
            code: "XX000",
            message: "upstream market_plan_mismatch trace",
          },
        },
        expected: "persistence_failed",
      },
    ]
  ) {
    const { status, body } = await fixture(options).send("google_play");
    assertEquals(status, 503);
    assertEquals(body, {
      error: expected,
      verified: false,
      entitlement_active: false,
    });
  }
  for (
    const [source, action, error] of [
      [
        "google_play",
        "verify_purchase",
        new Error(
          "API request failed: https://fixture.invalid/private/store/token",
        ),
      ],
      [
        "app_store",
        "verify_ai_boost",
        new Error("sdk_private_receipt_identifier"),
      ],
    ] as const
  ) {
    const { status, body } = await fixture({ storeError: error }).send(
      source,
      action,
    );
    assertEquals(status, 503);
    assertEquals(body, {
      error: "verification_failed",
      verified: false,
      entitlement_active: false,
    });
  }
});

Deno.test("exact market restriction remains distinct from backend outage and unsupported store source", async () => {
  const actual = await fixture({
    persistenceError: { code: "P0001", message: "market_plan_mismatch" },
  }).send("google_play");
  assertEquals(actual, {
    status: 400,
    body: {
      error: "market_plan_mismatch",
      verified: false,
      entitlement_active: false,
    },
  });
  const wrongSource = await fixture().send("unknown-store");
  assertEquals(wrongSource, {
    status: 400,
    body: {
      error: "invalid_store_source",
      verified: false,
      entitlement_active: false,
    },
  });
});

Deno.test("the authoritative refund blocks legacy false success and sends zero v2 delivery without consuming", async () => {
  for (const source of ["app_store", "google_play"]) {
    const f = fixture({ grantRefunded: true });
    const legacy = await f.send(source, "verify_ai_boost");
    assertEquals(legacy, {
      status: 400,
      body: {
        error: "boost_refunded",
        verified: false,
        entitlement_active: false,
      },
    });
    const result = await f.send(source, "verify_ai_boost", 2);
    assertEquals(result.status, 200);
    assertEquals(result.body.credited, false);
    assertEquals(result.body.delivery.active, false);
    assertEquals(result.body.delivery.credited_now, false);
    assertEquals(result.body.delivery.quantity, 0);
    assertEquals(result.body.delivery.finish_pending, false);
    assert(f.calls.includes("bil_credit_ai_boost_verified"));
    assertEquals(f.consumes(), 0);
  }
  const active = fixture();
  const delivered = await active.send("google_play", "verify_ai_boost");
  assertEquals(delivered.status, 200);
  assertEquals(delivered.body.verified, true);
  assertEquals(delivered.body.credited, true);
  assertEquals(active.consumes(), 1);
});
