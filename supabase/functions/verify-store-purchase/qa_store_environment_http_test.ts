import {
  assert,
  assertEquals,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  handler,
  type StoreBackendHandlerDependencies,
} from "./store_backend.ts";
import { deriveAppleAppAccountToken } from "./apple_purchase_ownership.ts";

const qa = "https://tkwtnoycdelthnxwtpdo.supabase.co";
const production = "https://live-control.invalid";
const owner = "00000000-0000-4000-8000-000000000001";
const packageName = "fixture.bil.test";
const subscriptionProduct = "bil_premium";
const boostProduct = "bil_ai_boost";
const accountToken = await deriveAppleAppAccountToken(owner);
type Environment = "sandbox" | "production";
type Provider = "apple" | "google";
type Options = {
  runtimeOrigin?: string;
  outerEnvironment?: Environment;
  appleProofEnvironment?: Environment;
  canonicalEnvironment?: Environment;
  storedEnvironment?: Environment;
  leaseEnvironment?: Environment;
  leaseLineage?: string;
  noAuth?: boolean;
  noPushIdentity?: boolean;
  purchaseState?: 0 | 1 | 2;
  terminalSubscription?: boolean;
  hasBoostTombstone?: boolean;
};

function fixture(options: Options = {}) {
  const rpcCalls: { name: string; args: Record<string, unknown> }[] = [];
  const storeReads: { name: string; detail?: string }[] = [];
  const phases: string[] = [];
  const ownershipReads: string[] = [];
  const proofEnv = options.appleProofEnvironment ?? "sandbox";
  const canonicalEnv = options.canonicalEnvironment ?? "sandbox";
  const storedEnv = options.storedEnvironment ?? "sandbox";
  const when = new Date(Date.now() - 1000).toISOString();
  let routeProvider: Provider = "apple";
  const bodyResult = (data: unknown) => Promise.resolve({ data, error: null });
  const subscription = (
    provider: Provider,
    lineage: string,
    id: string,
    environment: Environment,
  ) => ({
    provider,
    originalTransactionId: lineage,
    transactionId: id,
    productId: subscriptionProduct,
    packageOrBundleId: packageName,
    environment,
    appAccountToken: provider === "apple" ? accountToken : undefined,
    lifecycle: options.terminalSubscription
      ? "expired" as const
      : "active" as const,
    signedAt: when,
    storeOrderId: "synthetic-order",
  });
  const boost = (id: string, environment: Environment) => ({
    provider: "google" as const,
    transactionId: id,
    productId: boostProduct,
    packageOrBundleId: packageName,
    environment,
    verifiedAt: when,
    purchaseState: options.purchaseState ?? 0,
    orderId: "synthetic-order",
  });
  const dep: StoreBackendHandlerDependencies = {
    readEnvironment(name) {
      if (name === "SUPABASE_URL") return options.runtimeOrigin ?? qa;
      if (name === "GOOGLE_PLAY_PACKAGE_NAME") return packageName;
      if (name === "BIL_RECONCILIATION_SECRET") return "fixture-reconcile";
      return "";
    },
    clients: () => ({
      auth: {
        auth: { getUser: () => bodyResult({ user: { id: owner } }) },
        rpc: (name: string) => {
          phases.push(name);
          assertEquals(name, "bil_consume_rate_limit");
          return bodyResult(null);
        },
        from: (table: string) => {
          assertEquals(table, "bil_subscriptions");
          ownershipReads.push(table);
          phases.push("owner select");
          return {
            select: (fields: string) => {
              assertEquals(
                fields,
                "owner_id,provider,original_transaction_id,latest_transaction_id,environment",
              );
              return {
                eq: (field: string, value: string) => {
                  assertEquals([field, value], ["owner_id", owner]);
                  return {
                    maybeSingle: () =>
                      bodyResult({
                        owner_id: owner,
                        provider: routeProvider,
                        original_transaction_id: "qa-lineage",
                        latest_transaction_id: "qa-token",
                        environment: storedEnv,
                      }),
                  };
                },
              };
            },
          };
        },
      } as never,
      admin: {
        from: (table: string) => {
          assertEquals(table, "bil_ai_boost_store_state");
          const query = {
            select: () => query,
            eq: () => query,
            maybeSingle: () =>
              bodyResult(
                options.hasBoostTombstone
                  ? {
                    store: "google_play",
                    transaction_id: "qa-token",
                    product_id: boostProduct,
                    environment: "sandbox",
                    owner_id: owner,
                    state: "refunded",
                    purchase_credited: true,
                  }
                  : null,
              ),
          };
          return query;
        },
        rpc: (name: string, args: Record<string, unknown>) => {
          rpcCalls.push({ name, args });
          phases.push(name);
          switch (name) {
            case "bil_lookup_store_subscription_owner":
              return bodyResult({ owner_id: owner, environment: canonicalEnv });
            case "bil_resolve_google_purchase_owner":
              return bodyResult({
                owner_id: owner,
                root_purchase_token: "qa-lineage",
              });
            case "bil_lookup_ai_boost_owner":
              return bodyResult({ owner_id: owner });
            case "bil_bind_google_purchase_token":
            case "bil_claim_store_notification":
            case "bil_finish_store_notification":
              return bodyResult(true);
            case "bil_apply_ai_boost_store_event":
              return bodyResult({ applied: true });
            case "bil_credit_ai_boost_verified":
              return bodyResult({ credited: true, tokens_granted: 2500 });
            case "bil_persist_verified_store_purchase":
            case "bil_persist_refreshed_store_purchase":
            case "bil_persist_reconciled_store_purchase":
              return bodyResult({
                active: true,
                lifecycle: "active",
                verified_at: when,
              });
            case "bil_claim_own_subscription_refresh":
              assertEquals(args.p_owner_id, owner);
              return bodyResult({
                status: "claimed",
                lease_id: "fixture-lease",
                snapshot: {
                  owner_id: owner,
                  provider: routeProvider,
                  original_transaction_id: options.leaseLineage ?? "qa-lineage",
                  latest_transaction_id: "qa-token",
                  package_or_bundle_id: packageName,
                  environment: options.leaseEnvironment ?? storedEnv,
                  revision: 1,
                },
              });
            case "bil_release_own_subscription_refresh":
              return bodyResult(null);
            case "bil_list_store_subscription_snapshots_page":
              return bodyResult([
                {
                  owner_id: owner,
                  provider: "apple",
                  original_transaction_id: "live-lineage",
                  latest_transaction_id: "live-token",
                  environment: "production",
                  revision: 1,
                },
                {
                  owner_id: owner,
                  provider: "google",
                  original_transaction_id: "qa-lineage",
                  latest_transaction_id: "qa-token",
                  environment: "sandbox",
                  revision: 1,
                },
              ]);
            default:
              throw Error("unexpected fixture RPC " + name);
          }
        },
      } as never,
    }),
    requireIntegrity: (input) => {
      phases.push(input.action);
      assertEquals(input.ownerId, owner);
      assertEquals(
        input.enforcement,
        (options.runtimeOrigin ?? qa).replace(/\/$/, "") === qa
          ? "enforce"
          : undefined,
      );
      return Promise.resolve(input.body);
    },
    verifyAppleJws: () => {
      phases.push("apple notification proof");
      return Promise.resolve({
        notificationUUID: "fixture-notice",
        notificationType: "DID_RENEW",
        data: {
          environment: options.outerEnvironment ?? "sandbox",
          signedTransactionInfo: "fixture-notice-transaction",
        },
      });
    },
    verifyAppleTransaction: (jws) => {
      phases.push("apple transaction proof");
      return Promise.resolve({
        ...subscription("apple", "qa-lineage", "qa-token", proofEnv),
        productId: jws === "fixture-boost" ? boostProduct : subscriptionProduct,
      });
    },
    reconcileApple: (lineage, env) => {
      phases.push("apple server status");
      storeReads.push({ name: "appleStatus", detail: env });
      return Promise.resolve(
        subscription("apple", lineage, "qa-token", canonicalEnv),
      );
    },
    readAppleTransaction: (transactionId, env) => {
      phases.push("apple server transaction");
      storeReads.push({ name: "appleTransaction", detail: env });
      return Promise.resolve({
        ...subscription("apple", "qa-lineage", transactionId, canonicalEnv),
        productId: boostProduct,
      });
    },
    verifyGoogle: (requestedPackage, token) => {
      assertEquals(requestedPackage, packageName);
      phases.push("google canonical subscription");
      storeReads.push({ name: "googleSubscription" });
      return Promise.resolve(
        subscription("google", "qa-lineage", token, canonicalEnv),
      );
    },
    readGoogleConsumable: (requestedPackage, product, token) => {
      assertEquals([requestedPackage, product], [packageName, boostProduct]);
      phases.push("google canonical refund");
      storeReads.push({ name: "googleRefund" });
      return Promise.resolve(boost(token, canonicalEnv));
    },
    verifyGoogleConsumable: (requestedPackage, product, token) => {
      assertEquals([requestedPackage, product], [packageName, boostProduct]);
      phases.push("google canonical product");
      storeReads.push({ name: "googleProduct" });
      return Promise.resolve(boost(token, canonicalEnv));
    },
    consumeGoogleConsumable: () => {
      phases.push("google consume");
      storeReads.push({ name: "googleConsume" });
      return Promise.resolve();
    },
    verifyGooglePushIdentity: () => {
      phases.push("pubsub authenticate");
      return options.noPushIdentity
        ? Promise.reject(new Error("invalid_google_notification_auth"))
        : Promise.resolve();
    },
    googleVoidedPurchases: () => {
      phases.push("google broad void scan");
      storeReads.push({ name: "googleVoided" });
      return Promise.resolve([]);
    },
  };
  async function request(payload: Record<string, unknown>) {
    const http = await handler(
      new Request(qa + "/functions/v1/verify-store-purchase", {
        method: "POST",
        headers: options.noAuth ? {} : {
          authorization: "Bearer local-fixture",
          "x-bil-reconciliation-secret": "fixture-reconcile",
        },
        body: JSON.stringify(payload),
      }),
      dep,
    );
    return { status: http.status, body: await http.json() };
  }
  async function purchase(
    provider: Provider,
    productId: string,
    extra: Record<string, unknown> = {},
  ) {
    return await request({
      action: productId === boostProduct
        ? "verify_ai_boost"
        : "verify_purchase",
      source: provider === "apple" ? "app_store" : "google_play",
      verification_data: provider === "google"
        ? "qa-token"
        : productId === boostProduct
        ? "fixture-boost"
        : "fixture-subscription",
      product_id: productId,
      delivery_version: 2,
      finish_store: true,
      environment: "sandbox",
      ...extra,
    });
  }
  const push = (notification: Record<string, unknown>) =>
    request({
      environment: "sandbox",
      message: {
        messageId: "fixture-message",
        data: btoa(JSON.stringify({
          packageName,
          eventTimeMillis: Date.now() - 1000,
          ...notification,
        })),
      },
    });
  const refresh = (provider: Provider) => {
    routeProvider = provider;
    return request({ action: "refresh_subscription" });
  };
  return {
    request,
    purchase,
    push,
    refresh,
    rpcCalls,
    storeReads,
    phases,
    ownershipReads,
  };
}

function expectWrongEnvironment(
  result: { status: number; body: Record<string, unknown> },
) {
  assertEquals(result.status, 400);
  assertEquals(result.body.error, "wrong_environment");
}

for (const provider of ["apple", "google"] as const) {
  for (const product of [subscriptionProduct, boostProduct]) {
    Deno.test(
      "QA requires a store-proven sandbox environment: " + provider + " " +
        product,
      async () => {
        const denied = fixture({
          appleProofEnvironment: "production",
          canonicalEnvironment: "production",
        });
        expectWrongEnvironment(
          await denied.purchase(provider, product, { restored: true }),
        );
        assertEquals(denied.rpcCalls, []);
        assert(denied.phases.includes("bil_consume_rate_limit"));
        if (provider === "apple") assertEquals(denied.storeReads, []);
        assert(!denied.storeReads.some(({ name }) => name === "googleConsume"));

        const allowed = fixture();
        const receipt = await allowed.purchase(provider, product, {
          environment: "production",
        });
        assertEquals(receipt.status, 200);
        assertEquals(receipt.body.verified, true);
        assertEquals(receipt.body.delivery.environment, "sandbox");
        assert(
          allowed.rpcCalls.filter((entry) =>
            entry.name.startsWith("bil_persist_") ||
            entry.name === "bil_credit_ai_boost_verified"
          ).every((entry) => entry.args.p_environment === "sandbox"),
        );
        if (provider === "google" && product === boostProduct) {
          assert(
            allowed.storeReads.some((call) => call.name === "googleConsume"),
          );
        }
      },
    );
  }
}

Deno.test("production runtime still accepts production despite the request host and QA body hints", async () => {
  for (const provider of ["apple", "google"] as const) {
    const f = fixture({
      runtimeOrigin: production,
      appleProofEnvironment: "production",
      canonicalEnvironment: "production",
    });
    const result = await f.purchase(provider, subscriptionProduct);
    assertEquals(result.status, 200);
    assertEquals(result.body.delivery.environment, "production");
    assert(
      f.rpcCalls.some((call) =>
        call.name === "bil_persist_verified_store_purchase"
      ),
    );
  }
});

Deno.test("a canonical Apple response cannot change the sandbox environment", async () => {
  const f = fixture({ canonicalEnvironment: "production" });
  expectWrongEnvironment(await f.purchase("apple", subscriptionProduct));
  assertEquals(f.storeReads, [{ name: "appleStatus", detail: "sandbox" }]);
  assertEquals(f.rpcCalls, []);
});

Deno.test("QA refresh checks the JWT owner's projected lineage before claiming and rechecks the claim", async () => {
  const existing = fixture({ storedEnvironment: "production" });
  expectWrongEnvironment(await existing.refresh("apple"));
  assertEquals(existing.ownershipReads, ["bil_subscriptions"]);
  assertEquals(existing.storeReads, []);
  assertEquals(existing.rpcCalls, []);
  const changed = fixture({ leaseEnvironment: "production" });
  expectWrongEnvironment(await changed.refresh("apple"));
  assertEquals(changed.storeReads, []);
  assertEquals(changed.rpcCalls.map((call) => call.name), [
    "bil_claim_own_subscription_refresh",
    "bil_release_own_subscription_refresh",
  ]);
  const otherChain = fixture({ leaseLineage: "other-lineage" });
  assertEquals((await otherChain.refresh("apple")).status, 503);
  assertEquals(otherChain.storeReads, []);
  assertEquals(
    otherChain.rpcCalls.at(-1)?.name,
    "bil_release_own_subscription_refresh",
  );
});

Deno.test("refresh permits proven sandbox, skips a Google void scan only in QA", async () => {
  for (const runtimeOrigin of [qa, production]) {
    const f = fixture({ runtimeOrigin });
    assertEquals((await f.refresh("google")).body, {
      refresh_status: "refreshed",
    });
    assertEquals(
      f.storeReads.map((call) => call.name),
      runtimeOrigin === qa
        ? ["googleSubscription"]
        : ["googleSubscription", "googleVoided"],
    );
    assert(
      f.rpcCalls.some((call) =>
        call.name === "bil_persist_refreshed_store_purchase"
      ),
    );
  }
  const f = fixture({ canonicalEnvironment: "production" });
  expectWrongEnvironment(await f.refresh("google"));
  assertEquals(f.storeReads.map((call) => call.name), ["googleSubscription"]);
  assert(
    !f.rpcCalls.some((call) =>
      call.name === "bil_persist_refreshed_store_purchase"
    ),
  );
});

Deno.test("Apple QA notifications reject either production proof before claim, and process sandbox", async () => {
  for (
    const options of [
      { outerEnvironment: "production" },
      { appleProofEnvironment: "production" },
    ] as const
  ) {
    const f = fixture(options);
    expectWrongEnvironment(
      await f.request({ signedPayload: "fixture-notice" }),
    );
    assertEquals(f.rpcCalls, []);
    assertEquals(f.storeReads, []);
  }
  const f = fixture();
  assertEquals(
    (await f.request({ signedPayload: "fixture-notice" })).status,
    200,
  );
  assertEquals(f.rpcCalls[0].args.p_environment, "sandbox");
  assert(
    f.phases.indexOf("apple transaction proof") <
      f.phases.indexOf("bil_claim_store_notification"),
  );
});

Deno.test("Google RTDN authenticates and verifies environment before a QA claim", async () => {
  const message = { subscriptionNotification: { purchaseToken: "qa-token" } };
  const denied = fixture({ canonicalEnvironment: "production" });
  expectWrongEnvironment(await denied.push(message));
  assertEquals(denied.rpcCalls, []);
  assertEquals(denied.phases, [
    "pubsub authenticate",
    "google canonical subscription",
  ]);
  const healthy = fixture();
  assertEquals((await healthy.push({ testNotification: {} })).body, {
    accepted: true,
    test: true,
  });
  assertEquals(healthy.rpcCalls, []);
  assertEquals(healthy.storeReads, []);
  const unauthorized = fixture({ noPushIdentity: true });
  assertEquals((await unauthorized.push(message)).status, 503);
  assertEquals(unauthorized.rpcCalls, []);
  assertEquals(unauthorized.storeReads, []);
  const allowed = fixture();
  assertEquals((await allowed.push(message)).status, 200);
  assertEquals(allowed.rpcCalls[0].args.p_environment, "sandbox");
  assert(
    allowed.phases.indexOf("google canonical subscription") <
      allowed.phases.indexOf("bil_claim_store_notification"),
  );
  const control = fixture({
    runtimeOrigin: production,
    canonicalEnvironment: "production",
  });
  assertEquals((await control.push(message)).status, 200);
  assert(
    control.phases.indexOf("bil_claim_store_notification") <
      control.phases.indexOf("google canonical subscription"),
  );
});

Deno.test("one-time Play receipts and refunds in QA require proof before claim", async () => {
  for (const purchaseState of [0, 1] as const) {
    const message = {
      oneTimeProductNotification: {
        purchaseToken: "qa-token",
        sku: boostProduct,
        notificationType: purchaseState === 0 ? 1 : 2,
      },
    };
    const denied = fixture({
      canonicalEnvironment: "production",
      purchaseState,
    });
    expectWrongEnvironment(await denied.push(message));
    assertEquals(denied.rpcCalls, []);
    const allowed = fixture({ purchaseState });
    assertEquals((await allowed.push(message)).status, 200);
    assertEquals(allowed.rpcCalls[0].args.p_environment, "sandbox");
    assertEquals(
      allowed.rpcCalls.some((call) =>
        call.name === "bil_apply_ai_boost_store_event"
      ),
      purchaseState === 1,
    );
    assertEquals(allowed.storeReads.length, 1);
  }
});

Deno.test("QA does not simulate a refund timestamp or scan a package-wide void feed", async () => {
  const waiting = fixture({ purchaseState: 1 });
  const pending = await waiting.purchase("google", boostProduct);
  assertEquals(pending.status, 503);
  assertEquals(pending.body.error, "qa_google_refund_event_required");
  assertEquals(waiting.storeReads, [{ name: "googleRefund" }]);
  assert(
    !waiting.rpcCalls.some((call) =>
      call.name === "bil_apply_ai_boost_store_event"
    ),
  );
  const refunded = fixture({ purchaseState: 1, hasBoostTombstone: true });
  const result = await refunded.purchase("google", boostProduct);
  assertEquals(result.status, 200);
  assertEquals(result.body.delivery.active, false);
  assertEquals(refunded.storeReads, [{ name: "googleRefund" }]);

  const subscriptionVoid = {
    voidedPurchaseNotification: {
      productType: 1,
      purchaseToken: "qa-token",
      orderId: "synthetic-order",
    },
  };
  const early = fixture();
  assertEquals((await early.push(subscriptionVoid)).status, 503);
  assertEquals(early.storeReads, [{ name: "googleSubscription" }]);
  assert(
    !early.rpcCalls.some((call) =>
      call.name === "bil_persist_verified_store_purchase"
    ),
  );
  const terminal = fixture({ terminalSubscription: true });
  assertEquals((await terminal.push(subscriptionVoid)).status, 200);
  assertEquals(terminal.storeReads, [{ name: "googleSubscription" }]);
  assertEquals(
    terminal.rpcCalls.find((call) =>
      call.name === "bil_persist_verified_store_purchase"
    )?.args.p_lifecycle,
    "revoked",
  );
});

Deno.test("scheduled QA reconciliation avoids production Apple, skips mismatched responses, and keeps auth", async () => {
  const f = fixture({ canonicalEnvironment: "production" });
  const denied = await handler(
    new Request(qa, { method: "POST", body: '{"action":"reconcile"}' }),
    {
      readEnvironment: (name) =>
        name === "SUPABASE_URL" ? qa : "fixture-reconcile",
    },
  );
  assertEquals(denied.status, 403);
  const result = await f.request({
    action: "reconcile",
    environment: "production",
  });
  assertEquals(result.status, 200);
  assertEquals(result.body.skipped_environment, 2);
  assertEquals(result.body.voided_google_lookup_disabled, true);
  assertEquals(f.rpcCalls.map((call) => call.name), [
    "bil_list_store_subscription_snapshots_page",
  ]);
  assertEquals(f.storeReads, [{ name: "googleSubscription" }]);
  const allowed = fixture();
  const qaResult = await allowed.request({ action: "reconcile" });
  assertEquals(qaResult.body.reconciled, 1);
  assertEquals(qaResult.body.skipped_environment, 1);
  const prod = fixture({
    runtimeOrigin: production,
    canonicalEnvironment: "production",
  });
  const prodResult = await prod.request({ action: "reconcile" });
  assertEquals(prodResult.body.reconciled, 2);
  assert(!("skipped_environment" in prodResult.body));
  assert(
    prod.storeReads.some((call) =>
      call.name === "appleStatus" && call.detail === "production"
    ),
  );
  assert(prod.storeReads.some((call) => call.name === "googleVoided"));
});

Deno.test("QA purchase still needs authenticated session and integrity before its proof checks", async () => {
  const f = fixture({ noAuth: true });
  const result = await f.purchase("apple", subscriptionProduct);
  assertEquals(result.status, 401);
  assertEquals(f.phases, []);
  assertEquals(f.rpcCalls, []);
  assertEquals(f.storeReads, []);
});
