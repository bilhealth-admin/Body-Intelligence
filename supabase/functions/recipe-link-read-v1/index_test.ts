import assert from "node:assert/strict";
import { recipeLinkGateway } from "./index.ts";

const config = {
  project: "https://auth.example.test",
  publishableKey: "test-publishable-key",
  relay: "https://relay.example.test/read-recipe",
  relayKey: "synthetic-gateway-relay-key-12345",
  webOrigin: "https://diary.example.test",
};
const member = {
  id: "00000000-0000-4000-8000-000000000001",
  role: "authenticated",
  is_anonymous: false,
};

function incoming({
  method = "POST",
  origin,
  authorization = "Bearer synthetic.session.jwt",
  body = { url: "http://recipes.example.test/عشاء#ignored" },
}: {
  method?: string;
  origin?: string;
  authorization?: string;
  body?: object;
} = {}) {
  return new Request(
    "https://auth.example.test/functions/v1/recipe-link-read-v1",
    {
      method,
      headers: {
        authorization,
        "content-type": "application/json",
        ...(origin ? { origin } : {}),
      },
      body: method === "POST" ? JSON.stringify(body) : undefined,
    },
  );
}

Deno.test("passes only the public URL and verified actor to the private relay", async () => {
  const calls: string[] = [];
  const handler = recipeLinkGateway(config, async (url, options) => {
    calls.push(String(url));
    const headers = new Headers(options?.headers);
    assert.equal(options?.redirect, "error");
    if (String(url).endsWith("/auth/v1/user")) {
      assert.equal(
        headers.get("authorization"),
        "Bearer synthetic.session.jwt",
      );
      assert.equal(headers.get("x-bil-recipe-relay-key"), null);
      return Response.json(member);
    }
    assert.equal(String(url), config.relay);
    assert.equal(headers.get("authorization"), null);
    assert.equal(headers.get("apikey"), null);
    assert.equal(headers.get("x-bil-recipe-relay-key"), config.relayKey);
    assert.equal(headers.get("x-bil-recipe-relay-owner"), member.id);
    assert.deepEqual(JSON.parse(String(options?.body)), {
      url: "http://recipes.example.test/%D8%B9%D8%B4%D8%A7%D8%A1",
    });
    return Response.json({
      source: "http://recipes.example.test/stew",
      recipes: [],
    });
  });
  const result = await handler(incoming({ origin: config.webOrigin }));
  assert.equal(result.status, 200);
  assert.equal(
    result.headers.get("access-control-allow-origin"),
    config.webOrigin,
  );
  assert.equal(result.headers.get("cache-control"), "no-store");
  assert.deepEqual(await result.json(), {
    source: "http://recipes.example.test/stew",
    recipes: [],
  });
  assert.deepEqual(calls, [
    "https://auth.example.test/auth/v1/user",
    config.relay,
  ]);
});

Deno.test("anonymous identities, wrong origins and missing credentials cannot relay", async () => {
  let calls = 0;
  const handler = recipeLinkGateway(config, async () => {
    calls++;
    return Response.json({ ...member, is_anonymous: true });
  });
  const preflight = await handler(
    incoming({ method: "OPTIONS", origin: config.webOrigin }),
  );
  assert.equal(preflight.status, 204);
  assert.equal(
    preflight.headers.get("access-control-allow-origin"),
    config.webOrigin,
  );
  assert.equal(
    (await handler(incoming({ origin: "https://elsewhere.example.test" })))
      .status,
    403,
  );
  assert.equal((await handler(incoming({ authorization: "" }))).status, 401);
  assert.equal(calls, 0);
  assert.equal((await handler(incoming())).status, 401);
  assert.equal(calls, 1);
});

Deno.test("disabled relay and invalid public URL fail closed", async () => {
  const unused = () => Promise.reject(new Error("Unexpected network call"));
  const unavailable = recipeLinkGateway({
    ...config,
    relay: "http://relay.example.test/read-recipe",
  }, unused);
  assert.equal((await unavailable(incoming())).status, 503);
  const handler = recipeLinkGateway(config, unused);
  assert.equal(
    (await handler(
      incoming({ body: { url: "ftp://recipes.example.test/file" } }),
    )).status,
    400,
  );
  assert.equal(
    (await handler(incoming({ body: { url: "a".repeat(9000) } }))).status,
    413,
  );
});

Deno.test("returns quota status without leaking upstream contents", async () => {
  const handler = recipeLinkGateway(
    config,
    async (url) =>
      String(url).endsWith("/auth/v1/user")
        ? Response.json(member)
        : Response.json({ error: "synthetic upstream debug text" }, {
          status: 429,
        }),
  );
  const result = await handler(incoming());
  assert.equal(result.status, 429);
  assert.deepEqual(await result.json(), { error: "rate_limited" });
});
