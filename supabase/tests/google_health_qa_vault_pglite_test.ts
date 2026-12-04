import assert from "node:assert/strict";
import { PGlite } from "npm:@electric-sql/pglite@0.3.15";
import {
  GoogleHealthActivityConnector,
  googleHealthActivityScope,
} from "../functions/_shared/google_health_activity_connector.ts";
import { GoogleHealthEncryptedVault } from "../functions/_shared/google_health_encrypted_vault.ts";
import {
  GoogleHealthPostgresVaultStore,
  type GoogleHealthSqlDatabase,
} from "../functions/_shared/google_health_postgres_vault_store.ts";
import {
  createGoogleHealthQaHandler,
  googleHealthQaAuthenticator,
  loadGoogleHealthQaConfiguration,
} from "../functions/_shared/google_health_qa_handler.ts";

const user1 = "00000000-0000-4000-8000-000000000001";
const user2 = "00000000-0000-4000-8000-000000000002";
const otherId = "00000000-0000-4000-8000-000000000003";
const app = "https://qa.bil.example";
const api = "https://googlehealthqa.supabase.co";
const route = api + "/functions/v1/google-health-activity";
const token1 = "fixture-token-for-user-1";
const token2 = "fixture-token-for-user-2";
const otherToken = "fixture-token-for-user-3";
const testClock = () => Date.parse("2026-12-03T12:00:00Z");
const key = new Uint8Array(32).fill(9);
const migration = new URL(
  "../migrations/20261203142520_bil_google_health_private_vault_v1.sql",
  import.meta.url,
);

function environment() {
  return new Map([
    ["BIL_GOOGLE_HEALTH_MODE", "isolated-qa"],
    ["SUPABASE_URL", api],
    ["SUPABASE_ANON_KEY", "fixture-public-key"],
    ["BIL_GOOGLE_HEALTH_QA_SUPABASE_URL", api],
    ["BIL_GOOGLE_HEALTH_QA_WEB_ORIGIN", app],
    ["BIL_GOOGLE_HEALTH_QA_RELAY_URL", app + "/google-health/return"],
    ["BIL_GOOGLE_HEALTH_QA_REDIRECT_URI", route + "/callback"],
    ["BIL_GOOGLE_HEALTH_QA_CLIENT_ID", "test-client-id"],
    ["BIL_GOOGLE_HEALTH_QA_CLIENT_SECRET", "fixture-gated-secret"],
    ["BIL_GOOGLE_HEALTH_QA_VAULT_KEY", btoa(String.fromCharCode(...key))],
    ["BIL_GOOGLE_HEALTH_QA_OWNER_IDS", [user1, user2].join(",")],
    [
      "BIL_GOOGLE_HEALTH_QA_DATABASE_URL",
      "postgresql://bil_google_health_edge.googlehealthqa:fixture@aws.qa.pooler.supabase.com:6543/postgres",
    ],
    ["BIL_GOOGLE_HEALTH_QA_DATABASE_HOST", "aws.qa.pooler.supabase.com"],
  ]);
}

async function openLocalDatabase() {
  const db = new PGlite();
  await db.exec(
    "create role anon; create role authenticated; create role service_role bypassrls; " +
      "create schema auth; create table auth.users (id uuid primary key);",
  );
  await db.query("insert into auth.users values ($1::uuid), ($2::uuid)", [
    user1,
    user2,
  ]);
  await db.exec(await Deno.readTextFile(migration));
  const database: GoogleHealthSqlDatabase = {
    async transaction(run) {
      return await db.transaction(async (tx) => {
        await tx.exec("set local role bil_google_health_vault");
        return await run({
          async query(query, args) {
            return (await tx.query(query, [...args])).rows as Record<
              string,
              unknown
            >[];
          },
        });
      });
    },
  };
  return { db, database, store: new GoogleHealthPostgresVaultStore(database) };
}

function post(
  action: string,
  body: Record<string, unknown> = {},
  token: string | null = token1,
  origin: string | null = app,
) {
  const headers = new Headers({ "content-type": "application/json" });
  if (token !== null) headers.set("authorization", "Bearer " + token);
  if (origin !== null) headers.set("origin", origin);
  return new Request(route + "/" + action, {
    method: "POST",
    headers,
    body: JSON.stringify(body),
  });
}

Deno.test("Google Health QA is disabled and rejects mismatched project, relay or database host configuration", () => {
  assert.equal(loadGoogleHealthQaConfiguration(() => undefined), null);
  for (
    const [name, value] of [
      ["BIL_GOOGLE_HEALTH_MODE", "production"],
      ["SUPABASE_URL", "https://different-project.supabase.co"],
      ["BIL_GOOGLE_HEALTH_QA_WEB_ORIGIN", "https://qa.bil.example/with/path"],
      ["BIL_GOOGLE_HEALTH_QA_RELAY_URL", "https://other.example/callback"],
      ["BIL_GOOGLE_HEALTH_QA_REDIRECT_URI", "https://other.example/callback"],
      ["BIL_GOOGLE_HEALTH_QA_DATABASE_HOST", "alternative.db.example"],
      [
        "BIL_GOOGLE_HEALTH_QA_DATABASE_URL",
        "postgresql://postgres:fixture@aws.qa.pooler.supabase.com:6543/postgres",
      ],
    ]
  ) {
    const env = environment();
    env.set(name, value);
    assert.equal(
      loadGoogleHealthQaConfiguration((key) => env.get(key)),
      null,
      name,
    );
  }
  assert.ok(loadGoogleHealthQaConfiguration((name) => environment().get(name)));
});

Deno.test("vault in PostgreSQL encrypts data, fences stale revisions and enforces RLS and deletion", async () => {
  const { db, store } = await openLocalDatabase();
  try {
    const vault = new GoogleHealthEncryptedVault(store, "test-client-id", key);
    const binding = {
      version: "v1",
      grant: {
        version: "v1",
        healthUserId: "734534",
        refreshToken: "sensitive-refresh",
        accessToken: "sensitive-access",
        expiresAt: testClock() + 5000,
      },
    };
    assert.equal(await vault.getBinding(user1), null);
    assert.equal(await vault.compareAndSwapBinding(user1, null, binding), true);
    assert.equal(
      await vault.compareAndSwapBinding(user1, null, binding),
      false,
    );
    assert.deepEqual(await vault.getBinding(user1), binding);
    assert.equal(await vault.getBinding(user2), null);
    const race = await Promise.all([
      vault.compareAndSwapBinding(user1, "v1", { ...binding, version: "v2" }),
      vault.compareAndSwapBinding(user1, "v1", { ...binding, version: "v3" }),
    ]);
    assert.deepEqual(race.sort(), [false, true]);
    const protectedRows = await db.query<{ count: number; sealed: string }>(
      "select 1::int as count, encode(sealed, 'base64') as sealed " +
        "from bil_google_health_private.vault",
    );
    assert.equal(protectedRows.rows.length, 1);
    assert.ok(
      !atob(protectedRows.rows[0].sealed).includes("sensitive-refresh"),
    );
    for (const role of ["anon", "authenticated", "service_role"]) {
      await assert.rejects(
        () =>
          db.transaction(async (tx) => {
            await tx.exec("set local role " + role);
            await tx.query("select * from bil_google_health_private.vault");
          }),
        /permission denied/i,
      );
    }
    await db.transaction(async (tx) => {
      await tx.exec("set local role bil_google_health_vault");
      await tx.query("select set_config('bil.google_health_owner', $1, true)", [
        user2,
      ]);
      const result = await tx.query(
        "select * from bil_google_health_private.vault",
      );
      assert.equal(result.rows.length, 0);
    });
    await db.transaction(async (tx) => {
      await tx.exec("set local role bil_google_health_vault");
      const result = await tx.query(
        "select * from bil_google_health_private.vault",
      );
      assert.equal(result.rows.length, 0);
    });
    const state = "H".repeat(43);
    await vault.storeAuthorization(user1, state, {
      verifier: "state-pkce-fixture",
      expectedVersion: null,
      expiresAt: Date.now() + 5000,
    });
    const consumed = await Promise.all([
      vault.consumeAuthorization(user1, state),
      vault.consumeAuthorization(user1, state),
    ]);
    assert.equal(consumed.filter(Boolean).length, 1);
    await db.query("delete from auth.users where id = $1::uuid", [user1]);
    assert.equal(await vault.getBinding(user1), null);
  } finally {
    await db.close();
  }
});

Deno.test("isolated edge flow enforces browser origin, verified owner, one-use callback and encrypted storage", async () => {
  const { db, store } = await openLocalDatabase();
  const env = environment();
  const config = loadGoogleHealthQaConfiguration((name) => env.get(name));
  assert.ok(config);
  let googleCalls = 0;
  const connector = new GoogleHealthActivityConnector(
    {
      clientId: config.clientId,
      clientSecret: config.clientSecret,
      redirectUri: config.callbackUrl.href,
    },
    new GoogleHealthEncryptedVault(store, config.clientId, key, testClock),
    (input, request) => {
      googleCalls++;
      const url = new URL(String(input));
      if (url.href === "https://oauth2.googleapis.com/token") {
        assert.ok(request?.body instanceof URLSearchParams);
        assert.equal(request.body.get("code"), "one-time-google-code");
        assert.ok(request.body.get("code_verifier"));
        return Promise.resolve(Response.json({
          token_type: "Bearer",
          access_token: "fixture-google-access",
          refresh_token: "fixture-google-refresh",
          expires_in: 3600,
          scope: googleHealthActivityScope,
        }));
      }
      if (url.pathname === "/v4/users/me/identity") {
        return Promise.resolve(Response.json({ healthUserId: "778899" }));
      }
      if (url.pathname.endsWith(":reconcile")) {
        return Promise.resolve(Response.json({
          dataPoints: [{
            steps: {
              interval: {
                startTime: "2026-12-03T10:00:00Z",
                endTime: "2026-12-03T10:01:00Z",
              },
              count: "75",
            },
          }],
        }));
      }
      assert.equal(url.hostname, "oauth2.googleapis.com");
      assert.equal(url.pathname, "/revoke");
      return Promise.resolve(new Response(null, { status: 200 }));
    },
    testClock,
  );
  let authCalls = 0;
  const authenticate = googleHealthQaAuthenticator(config, (input, request) => {
    authCalls++;
    assert.equal(String(input), api + "/auth/v1/user");
    assert.equal(request?.redirect, "error");
    const bearer = new Headers(request?.headers).get("authorization");
    const owner = bearer === "Bearer " + token1
      ? user1
      : bearer === "Bearer " + token2
      ? user2
      : bearer === "Bearer " + otherToken
      ? otherId
      : null;
    return Promise.resolve(
      owner
        ? Response.json({ id: owner, is_anonymous: false })
        : Response.json({}, { status: 401 }),
    );
  });
  const handle = createGoogleHealthQaHandler(config, connector, authenticate);
  try {
    assert.equal((await handle(post("begin", {}, null))).status, 401);
    assert.equal(
      (await handle(post("begin", {}, token1, "https://other.example"))).status,
      403,
    );
    assert.equal(authCalls, 0);
    assert.equal((await handle(post("status", {}, otherToken))).status, 403);
    assert.equal(
      (await handle(post("status", { ownerId: user2 }))).status,
      400,
    );
    assert.equal((await handle(post("begin"))).status, 400);

    const started = await handle(post("begin", { userConsented: true }));
    assert.equal(started.status, 200);
    assert.equal(started.headers.get("access-control-allow-origin"), app);
    const consent = new URL((await started.json()).url);
    const state = consent.searchParams.get("state");
    assert.ok(state);
    const callback = new URL(config.callbackUrl);
    callback.search = new URLSearchParams({
      state,
      code: "one-time-google-code",
      redirect_uri: "https://evil.example/",
    }).toString();
    const relayed = await handle(new Request(callback));
    assert.equal(relayed.status, 303);
    assert.equal(relayed.headers.get("referrer-policy"), "no-referrer");
    const returned = new URL(relayed.headers.get("location")!);
    assert.equal(returned.origin, app);
    assert.equal(returned.search, "");
    const callbackFragment = Object.fromEntries(
      new URLSearchParams(returned.hash.slice(1)),
    );
    assert.deepEqual(callbackFragment, { state, code: "one-time-google-code" });
    assert.equal(googleCalls, 0);

    assert.equal(
      (await handle(post("complete", callbackFragment, token2))).status,
      400,
    );
    assert.equal(googleCalls, 0);
    const linked = await handle(post("complete", callbackFragment));
    assert.deepEqual(await linked.json(), { status: "awaitingFirstSync" });
    assert.equal(
      (await handle(post("complete", callbackFragment))).status,
      400,
    );
    const badDate = await handle(post("pull", {
      startAt: "2026-11-31T10:00:00Z",
      endAt: "2026-12-03T11:00:00Z",
    }));
    assert.equal(badDate.status, 400);

    const actual = await handle(post(
      "pull",
      {
        startAt: "2026-12-03T10:00:00Z",
        endAt: "2026-12-03T11:00:00Z",
      },
      token1,
      null,
    ));
    assert.equal(actual.status, 200);
    const snapshot = await actual.json();
    assert.equal(snapshot.snapshot.intervals[0].count, 75);
    assert.ok(!JSON.stringify(snapshot).includes("fixture-google"));
    assert.deepEqual(await (await handle(post("status"))).json(), {
      status: "connected",
    });
    assert.deepEqual(await (await handle(post("status", {}, token2))).json(), {
      status: "notConnected",
    });
    assert.deepEqual(await (await handle(post("disconnect"))).json(), {
      status: "notConnected",
    });
  } finally {
    await db.close();
  }
});
