import { assertEquals } from "jsr:@std/assert@1.0.14";
import {
  createRecipeShareHandler,
  isIsolatedRecipeShareOrigin,
  type RecipeSharePort,
} from "./handler.ts";

const id = "25110000-0000-4000-8000-000000000001";
const owner = "25110000-0000-4000-8000-000000000002";
const other = "25110000-0000-4000-8000-000000000003";
const requestId = "25110000-0000-4000-8000-000000000004";
const token = "A".repeat(42) + "Q";
const recipe = { name: "Skillet beans", cookedWeightGrams: 1200 };

Deno.test("Edge configuration rejects public hosts and aliases even when both isolation variables match", () => {
  const allowed = "https://recipe-stage.example.invalid";
  assertEquals(isIsolatedRecipeShareOrigin(allowed, allowed), true);
  assertEquals(isIsolatedRecipeShareOrigin(allowed, undefined), false);
  assertEquals(
    isIsolatedRecipeShareOrigin(allowed, "https://other-stage.example.invalid"),
    false,
  );
  for (
    const raw of [
      "https://bilhealth.com",
      "https://www.bilhealth.com.",
      "https://tgmanzhqulksykhslrzb.supabase.co.",
      "https://tgmanzhqulksykhslrzb.supabase%2eco",
      "https://user@recipe-stage.example.invalid",
      "https://recipe-stage.example.invalid/path",
      "https://recipe-stage.example.invalid?query=1",
      "https://recipe-stage.example.invalid?",
      "https://recipe-stage.example.invalid#",
      "http://recipe-stage.example.invalid",
    ]
  ) {
    assertEquals(isIsolatedRecipeShareOrigin(raw, raw), false);
  }
});

function fixture() {
  const calls: unknown[][] = [];
  const port: RecipeSharePort = {
    authenticatedOwner: (jwt) => {
      calls.push(["auth", jwt]);
      return Promise.resolve(
        jwt === "owner-jwt" ? owner : jwt === "other-jwt" ? other : null,
      );
    },
    create: (...args) => {
      calls.push(["create", ...args]);
      return Promise.resolve({ data: id, error: null });
    },
    resolve: (key) => {
      calls.push(["resolve", key]);
      return Promise.resolve({
        data: key === token ? recipe : null,
        error: null,
      });
    },
    list: (authenticatedId, after) => {
      calls.push(["list", authenticatedId, after]);
      return Promise.resolve({ data: { shares: [], next: null }, error: null });
    },
    revoke: (authenticatedId, shareId) => {
      calls.push(["revoke", authenticatedId, shareId]);
      return Promise.resolve({ data: authenticatedId === owner, error: null });
    },
  };
  return { calls, port, handler: createRecipeShareHandler(port) };
}

function req(value: unknown, jwt?: string) {
  return new Request("https://isolated.example.invalid/recipe-share-v1", {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      ...(jwt ? { Authorization: `Bearer ${jwt}` } : {}),
    },
    body: JSON.stringify(value),
  });
}

Deno.test("resolve is case-sensitive, anonymous and returns only the exported recipe", async () => {
  const { handler, calls } = fixture();
  const response = await handler(req({ action: "resolve", token }));
  assertEquals(response.status, 200);
  assertEquals(response.headers.get("Cache-Control"), "no-store");
  assertEquals(response.headers.get("Referrer-Policy"), "no-referrer");
  assertEquals(
    response.headers.get("X-Robots-Tag"),
    "noindex, nofollow, noarchive",
  );
  assertEquals(await response.json(), { recipe });
  assertEquals(calls, [["resolve", token]]);
  const invalid = await handler(req({ action: "resolve", token: "short" }));
  const missing = await handler(
    req({ action: "resolve", token: token.toLowerCase() }),
  );
  assertEquals(invalid.status, 404);
  assertEquals(missing.status, 404);
  assertEquals(await invalid.text(), await missing.text());
  assertEquals(calls, [["resolve", token], ["resolve", token.toLowerCase()]]);
});

Deno.test("create/revoke bind owner to Auth and reject any body-supplied identity", async () => {
  const { handler, calls } = fixture();
  const newRecipe = { action: "create", requestId, token, recipe };
  assertEquals((await handler(req(newRecipe))).status, 401);
  assertEquals((await handler(req(newRecipe, "invalid-jwt"))).status, 401);
  assertEquals(
    (await handler(req({ ...newRecipe, ownerId: other }, "owner-jwt"))).status,
    400,
  );
  const created = await handler(req(newRecipe, "owner-jwt"));
  assertEquals(await created.json(), { id });
  assertEquals(
    (await handler(req({ action: "revoke", id }, "other-jwt"))).status,
    404,
  );
  assertEquals(
    await (await handler(req({ action: "revoke", id }, "owner-jwt"))).json(),
    { revoked: true },
  );
  assertEquals(calls, [
    ["auth", "invalid-jwt"],
    ["auth", "owner-jwt"],
    ["auth", "owner-jwt"],
    ["create", owner, requestId, token, recipe],
    ["auth", "other-jwt"],
    ["revoke", other, id],
    ["auth", "owner-jwt"],
    ["revoke", owner, id],
  ]);
});

Deno.test("rejects extra-large streamed uploads before any backend access", async () => {
  const { handler, calls } = fixture();
  const bytes = new Uint8Array(70 * 1024);
  const body = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue(bytes);
      controller.close();
    },
  });
  const response = await handler(
    new Request("https://isolated.example.invalid", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body,
    }),
  );
  assertEquals(response.status, 413);
  assertEquals(calls, []);
});

Deno.test("owner list accepts only an authenticated owner and its UUID cursor", async () => {
  const { handler, calls } = fixture();
  assertEquals((await handler(req({ action: "list" }))).status, 401);
  assertEquals(
    (await handler(req({ action: "list", after: token }, "owner-jwt"))).status,
    400,
  );
  const response = await handler(
    req({ action: "list", after: id }, "owner-jwt"),
  );
  assertEquals(await response.json(), { shares: [], next: null });
  assertEquals(calls, [["auth", "owner-jwt"], ["auth", "owner-jwt"], [
    "list",
    owner,
    id,
  ]]);
});

Deno.test("server errors preserve retry semantics without disclosing request data", async () => {
  const { port } = fixture();
  port.resolve = () => Promise.reject(new Error(token));
  port.create = () => Promise.resolve({ data: null, error: { code: "22023" } });
  const handler = createRecipeShareHandler(port);
  const unavailable = await handler(req({ action: "resolve", token }));
  assertEquals(unavailable.status, 503);
  assertEquals(await unavailable.json(), { error: "recipe_share_unavailable" });
  assertEquals(
    (await handler(
      req({ action: "create", requestId, token, recipe }, "owner-jwt"),
    )).status,
    400,
  );
  port.create = () => Promise.resolve({ data: null, error: { code: "PT410" } });
  const retired = await handler(
    req({ action: "create", requestId, token, recipe }, "owner-jwt"),
  );
  assertEquals(retired.status, 410);
  assertEquals(await retired.json(), { error: "recipe_share_request_retired" });
  assertEquals(retired.headers.get("Cache-Control"), "no-store");
  const method = await handler(new Request("https://isolated.example.invalid"));
  assertEquals(method.status, 405);
  assertEquals(method.headers.get("Allow"), "POST");
});
