import assert from "node:assert/strict";
import { groceryReviewHandler } from "./index.ts";

const owner = "00000000-0000-4000-8000-000000000001";
const other = "00000000-0000-4000-8000-000000000002";
const config = {
  mode: "development",
  markets: ["US", "CA"],
  allowedOwners: [owner, other],
  apiKey: "synthetic-development-key",
};
const official =
  "https://www.instacart.com/store/shopping_lists/qa-list?aff_id=123";

function request(value: unknown, token = "synthetic.member.jwt") {
  return new Request(
    "https://qa.example.test/functions/v1/grocery-review-link-v1",
    {
      method: "POST",
      headers: {
        "content-type": "application/json",
        authorization: "Bearer " + token,
      },
      body: JSON.stringify(value),
    },
  );
}

function list(quantity = 125) {
  return {
    title: "Groceries",
    link_type: "shopping_list",
    line_items: [{
      name: "Rice",
      display_text: "أرز",
      line_item_measurements: [{ quantity, unit: "g" }],
    }, {
      name: "Lemon",
      display_text: "ليمون",
      line_item_measurements: [{ quantity: 2, unit: "each" }],
    }],
  };
}

const create = { action: "create_review", market: "CA", shopping_list: list() };

Deno.test("availability authenticates the owner without fetching Instacart", async () => {
  let authCalls = 0;
  const handler = groceryReviewHandler(config, {
    authenticate: async (token) => {
      authCalls++;
      return token === "synthetic.member.jwt" ? owner : null;
    },
    fetch: () => Promise.reject(new Error("unexpected upstream request")),
  });
  const result = await handler(
    request({ action: "availability", market: "US" }),
  );
  assert.equal(result.status, 200);
  assert.deepEqual(await result.json(), { available: true });
  assert.equal((await handler(request(create, "invalid"))).status, 401);
  assert.equal(
    (await handler(request({ ...create, market: "JO" }))).status,
    403,
  );
  assert.equal(authCalls, 1);
  const unauthorized = groceryReviewHandler({
    ...config,
    allowedOwners: [other],
  }, {
    authenticate: async () => owner,
    fetch: () => Promise.reject(new Error("unexpected upstream request")),
  });
  assert.equal((await unauthorized(request(create))).status, 403);
});

Deno.test("creates the reviewed list with exact measurements, coalesces and caches per owner and market", async () => {
  const payloads: unknown[] = [];
  const handler = groceryReviewHandler(config, {
    authenticate: async (token) => token.endsWith("other") ? other : owner,
    fetch: async (url, options) => {
      assert.equal(
        String(url),
        "https://connect.dev.instacart.tools/idp/v1/products/products_link",
      );
      assert.equal(options?.redirect, "error");
      const headers = new Headers(options?.headers);
      assert.equal(headers.get("authorization"), "Bearer " + config.apiKey);
      assert.equal(headers.get("cookie"), null);
      payloads.push(JSON.parse(String(options?.body)));
      return Response.json({ products_link_url: official });
    },
  });
  for (
    const result of await Promise.all([
      handler(request(create)),
      handler(request(create)),
    ])
  ) {
    assert.deepEqual(await result.json(), { url: official });
  }
  assert.deepEqual(payloads, [{
    ...list(),
    expires_in: 7,
  }]);
  await handler(request(create));
  assert.equal(payloads.length, 1);
  await handler(request(create, "synthetic.member.other"));
  assert.equal(payloads.length, 2);
  await handler(request({ ...create, shopping_list: list(126) }));
  assert.equal(payloads.length, 3);
  await handler(request({ ...create, market: "US" }));
  assert.equal(payloads.length, 4);
  assert.deepEqual(payloads[3], payloads[0]);
  await handler(request({ ...create, market: "US" }));
  assert.equal(payloads.length, 4);
});

Deno.test("blocks unknown input and never passes partner failure details through", async () => {
  let calls = 0;
  const handler = groceryReviewHandler(config, {
    authenticate: async () => owner,
    fetch: async () => {
      calls++;
      return Response.json({
        products_link_url: "https://www.instacart.com/store/checkout",
      });
    },
  });
  for (
    const shopping_list of [
      { ...list(), pantry: ["private-only"] },
      list(0),
      list(-1),
    ]
  ) {
    assert.equal(
      (await handler(request({ ...create, shopping_list }))).status,
      400,
    );
  }
  assert.equal(calls, 0);
  const result = await handler(request(create));
  assert.equal(result.status, 502);
  assert.deepEqual(await result.json(), { error: "unavailable" });
  assert.equal(calls, 1);
});

Deno.test("unconfigured route stays unavailable and partner requests are rate limited", async () => {
  let calls = 0;
  const runtime = {
    authenticate: async () => owner,
    fetch: async () => {
      calls++;
      return new Response("synthetic timeout", { status: 503 });
    },
    now: () => 1733270400000,
  };
  assert.equal(
    (await groceryReviewHandler({ ...config, mode: "", apiKey: "" }, runtime)(
      request(create),
    )).status,
    503,
  );
  const handler = groceryReviewHandler(config, runtime);
  for (let i = 0; i < 12; i++) {
    assert.equal((await handler(request(create))).status, 502);
  }
  assert.equal((await handler(request(create))).status, 429);
  assert.equal(calls, 12);
});
