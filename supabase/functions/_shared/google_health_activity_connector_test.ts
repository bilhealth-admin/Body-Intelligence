import assert from "node:assert/strict";
import { DatabaseSync } from "node:sqlite";
import {
  GoogleHealthActivityConnector,
  googleHealthActivityScope,
  type GoogleHealthBinding,
  GoogleHealthError,
} from "./google_health_activity_connector.ts";
import {
  GoogleHealthEncryptedVault,
  type GoogleHealthVaultStore,
} from "./google_health_encrypted_vault.ts";

const account = "bill-test-user";
const alternateAccount = "other-bil-user";
const clientId = "google-health-fixture";
const dayStart = new Date("2026-12-01T10:00:00Z");
const dayEnd = new Date("2026-12-01T11:00:00Z");
const clockStart = Date.parse("2026-12-01T12:00:00Z");
const healthUserId = "111111256096816351";

class LocalSqliteStore implements GoogleHealthVaultStore {
  constructor(private readonly database: DatabaseSync) {
    database.exec(
      "CREATE TABLE vault (key TEXT PRIMARY KEY, revision TEXT NOT NULL, " +
        "bytes BLOB NOT NULL, expires_at INTEGER)",
    );
  }

  read(key: readonly string[]) {
    const row = this.database.prepare(
      "SELECT revision, bytes FROM vault WHERE key = ? " +
        "AND (expires_at IS NULL OR expires_at > ?)",
    ).get(JSON.stringify(key), Date.now());
    return Promise.resolve(
      row == null ? null : {
        revision: String(row.revision),
        bytes: new Uint8Array(row.bytes as Uint8Array),
      },
    );
  }

  compareAndSwap(
    key: readonly string[],
    revision: string | null,
    bytes: Uint8Array<ArrayBuffer> | null,
    expireIn?: number,
  ) {
    const serializedKey = JSON.stringify(key);
    this.database.exec("BEGIN IMMEDIATE");
    try {
      const now = Date.now();
      this.database.prepare(
        "DELETE FROM vault WHERE key = ? AND expires_at <= ?",
      ).run(serializedKey, now);
      const row = this.database.prepare(
        "SELECT revision FROM vault WHERE key = ?",
      ).get(serializedKey);
      if ((row == null ? null : String(row.revision)) !== revision) {
        this.database.exec("ROLLBACK");
        return Promise.resolve(false);
      }
      if (bytes === null) {
        this.database.prepare("DELETE FROM vault WHERE key = ?")
          .run(serializedKey);
      } else {
        this.database.prepare(
          "INSERT INTO vault VALUES (?, ?, ?, ?) " +
            "ON CONFLICT(key) DO UPDATE SET revision = excluded.revision, " +
            "bytes = excluded.bytes, expires_at = excluded.expires_at",
        ).run(
          serializedKey,
          crypto.randomUUID(),
          bytes,
          expireIn == null ? null : now + expireIn,
        );
      }
      this.database.exec("COMMIT");
      return Promise.resolve(true);
    } catch (error) {
      this.database.exec("ROLLBACK");
      throw error;
    }
  }
}

const tokens = {
  access_token: "fixture-access-token",
  token_type: "Bearer",
  refresh_token: "fixture-refresh-token",
  expires_in: 3600,
  scope: googleHealthActivityScope,
};

type PrepareOptions = {
  token?: (values: URLSearchParams) => Response;
  identity?: () => Response;
  steps?: (
    requested: URL,
    options: RequestInit,
  ) => Response | Promise<Response>;
  revoke?: () => Response;
};

function error(code: string, retryAfter?: number) {
  return (reason: unknown) =>
    reason instanceof GoogleHealthError &&
    reason.code === code &&
    (retryAfter === undefined || reason.retryAfterSeconds === retryAfter);
}

function makePoint(startMinute: string, endMinute: string, count: string) {
  return {
    steps: {
      interval: {
        startTime: "2026-12-01T10:" + startMinute + ":00Z",
        endTime: "2026-12-01T10:" + endMinute + ":00Z",
      },
      count,
    },
  };
}

function prepare(options: PrepareOptions = {}) {
  const localDatabase = new DatabaseSync(":memory:");
  const store = new LocalSqliteStore(localDatabase);
  let clock = clockStart;
  const now = () => clock;
  const observed: Array<{ url: URL; options: RequestInit }> = [];
  const vault = new GoogleHealthEncryptedVault(
    store,
    clientId,
    crypto.getRandomValues(new Uint8Array(32)),
    now,
  );
  const connector = new GoogleHealthActivityConnector(
    {
      clientId,
      clientSecret: "fixture-server-secret",
      redirectUri: "https://qa.bilhealth.example/oauth/google-health",
    },
    vault,
    async (input, init = {}) => {
      const url = new URL(String(input));
      observed.push({ url, options: init });
      assert.equal(init.redirect, "error");
      if (url.href === "https://oauth2.googleapis.com/token") {
        assert.equal(init.method, "POST");
        assert.ok(init.body instanceof URLSearchParams);
        assert.equal(init.body.get("client_secret"), "fixture-server-secret");
        return options.token?.(init.body) ?? Response.json(tokens);
      }
      if (url.href === "https://oauth2.googleapis.com/revoke") {
        assert.equal(init.method, "POST");
        assert.ok(init.body instanceof URLSearchParams);
        assert.equal(init.body.has("token"), true);
        return options.revoke?.() ?? new Response(null, { status: 200 });
      }
      assert.equal(url.origin, "https://health.googleapis.com");
      assert.equal(url.href.includes("fixture-access-token"), false);
      if (url.pathname === "/v4/users/me/identity") {
        assert.equal(
          new Headers(init.headers).get("authorization"),
          "Bearer fixture-access-token",
        );
        return options.identity?.() ??
          Response.json({ name: "users/me/identity", healthUserId });
      }
      assert.equal(
        url.pathname,
        "/v4/users/" + healthUserId + "/dataTypes/steps/dataPoints:reconcile",
      );
      assert.equal(
        url.searchParams.get("dataSourceFamily"),
        "users/" + healthUserId + "/dataSourceFamilies/google-wearables",
      );
      return await options.steps?.(url, init) ?? Response.json({});
    },
    now,
  );
  const start = async (owner = account) =>
    (await connector.beginAuthorization(owner)).searchParams.get("state")!;
  const authorize = async (owner = account) =>
    await connector.completeAuthorization(owner, {
      state: await start(owner),
      code: "fixture-code",
    });
  return {
    localDatabase,
    store,
    vault,
    connector,
    observed,
    start,
    authorize,
    advance: (millis: number) => clock += millis,
  };
}

Deno.test("OAuth state is one-use, bound to the BIL account and protected with PKCE", async () => {
  const { localDatabase, connector, observed } = prepare();
  try {
    const url = await connector.beginAuthorization(account);
    const state = url.searchParams.get("state")!;
    assert.equal(url.origin, "https://accounts.google.com");
    assert.equal(url.searchParams.get("scope"), googleHealthActivityScope);
    assert.equal(url.searchParams.get("access_type"), "offline");
    assert.equal(url.searchParams.get("code_challenge_method"), "S256");
    assert.ok(!url.href.includes("fixture-server-secret"));
    await assert.rejects(
      () =>
        connector.completeAuthorization(alternateAccount, {
          state,
          code: "code",
        }),
      error("invalidCallback"),
    );
    assert.equal(
      await connector.completeAuthorization(account, { state, code: "code" }),
      "awaitingFirstSync",
    );
    assert.equal(await connector.status(account), "awaitingFirstSync");
    assert.equal(await connector.status(alternateAccount), "notConnected");
    const body = observed[0].options.body as URLSearchParams;
    const verifier = body.get("code_verifier")!;
    const digest = new Uint8Array(
      await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier)),
    );
    const challenge = btoa(String.fromCharCode(...digest)).replace(/\+/g, "-")
      .replace(/\//g, "_").replace(/=+$/, "");
    assert.equal(url.searchParams.get("code_challenge"), challenge);
    await assert.rejects(
      () => connector.completeAuthorization(account, { state, code: "code" }),
      error("invalidCallback"),
    );
  } finally {
    localDatabase.close();
  }
});

Deno.test("expired and cancelled consent cannot call Google or mark connected", async () => {
  const { localDatabase, connector, observed, start, advance } = prepare();
  try {
    const abandoned = await start();
    advance(10 * 60_000);
    await assert.rejects(
      () =>
        connector.completeAuthorization(account, {
          state: abandoned,
          code: "code",
        }),
      error("invalidCallback"),
    );
    const state = await start();
    assert.equal(
      await connector.completeAuthorization(account, {
        state,
        error: "access_denied",
      }),
      "needsConsent",
    );
    assert.equal(await connector.status(account), "notConnected");
    assert.equal(observed.length, 0);
  } finally {
    localDatabase.close();
  }
});

Deno.test("exchanged consent without exact activity scope or linked identity is insufficient", async () => {
  for (
    const [expected, options] of [
      [
        "needsConsent",
        {
          token: () =>
            Response.json({
              ...tokens,
              scope: googleHealthActivityScope + ".other",
            }),
        },
      ],
      ["accountNotLinked", {
        identity: () =>
          Response.json({
            error: { details: [{ reason: "ACCOUNT_NOT_LINKED" }] },
          }, { status: 400 }),
      }],
    ] as const
  ) {
    const { localDatabase, connector, authorize } = prepare(options);
    try {
      await assert.rejects(authorize, error(expected));
      assert.equal(await connector.status(account), "notConnected");
    } finally {
      localDatabase.close();
    }
  }
});

Deno.test("step snapshots page through reconciliation, deduplicate overlap in pages and retain zero", async () => {
  const point = makePoint("01", "02", "32");
  const zero = makePoint("02", "03", "0");
  const { localDatabase, connector, authorize } = prepare({
    steps: (url, options) => {
      assert.equal(
        new Headers(options.headers).get("authorization"),
        "Bearer fixture-access-token",
      );
      assert.equal(
        url.searchParams.get("filter"),
        'steps.interval.start_time >= "2026-12-01T10:00:00.000Z"' +
          ' AND steps.interval.start_time < "2026-12-01T11:00:00.000Z"',
      );
      return url.searchParams.has("pageToken")
        ? Response.json({ dataPoints: [zero, point] })
        : Response.json({ dataPoints: [point], nextPageToken: "next-page" });
    },
  });
  try {
    await authorize();
    const first = await connector.syncSteps(account, dayStart, dayEnd);
    const repeated = await connector.syncSteps(account, dayStart, dayEnd);
    assert.equal(first.source, "google-health-wearables");
    assert.deepEqual(first, repeated);
    assert.deepEqual(first.intervals.map((p) => p.count), [32, 0]);
    assert.equal(await connector.status(account), "connected");
    assert.equal(await connector.status(alternateAccount), "notConnected");
  } finally {
    localDatabase.close();
  }
});

Deno.test("quota and unsafe pagination fail without marking the first sync complete", async () => {
  const { localDatabase, connector, authorize } = prepare({
    steps: () =>
      Response.json({
        dataPoints: [],
        nextPageToken: "same",
      }),
  });
  try {
    await authorize();
    await assert.rejects(
      () => connector.syncSteps(account, dayStart, dayEnd),
      error("invalidResponse"),
    );
    assert.equal(await connector.status(account), "awaitingFirstSync");
  } finally {
    localDatabase.close();
  }
  const throttled = prepare({
    steps: () =>
      new Response("provider throttled", {
        status: 429,
        headers: { "retry-after": "120" },
      }),
  });
  try {
    await throttled.authorize();
    await assert.rejects(
      () => throttled.connector.syncSteps(account, dayStart, dayEnd),
      error("rateLimited", 120),
    );
    assert.equal(throttled.observed.length, 3);
    assert.equal(
      await throttled.connector.status(account),
      "awaitingFirstSync",
    );
  } finally {
    throttled.localDatabase.close();
  }
});

Deno.test("expired tokens refresh on demand with no new scopes and retain rotated tokens", async () => {
  const { localDatabase, vault, connector, authorize, advance } = prepare(
    {
      token: (form) => {
        if (form.get("grant_type") === "authorization_code") {
          return Response.json(tokens);
        }
        assert.equal(form.get("refresh_token"), "fixture-refresh-token");
        return Response.json({
          ...tokens,
          scope: undefined,
          access_token: "fixture-new-access",
          refresh_token: "fixture-new-refresh",
        });
      },
      steps: (_, options) => {
        assert.equal(
          new Headers(options.headers).get("authorization"),
          "Bearer fixture-new-access",
        );
        return Response.json({});
      },
    },
  );
  try {
    await authorize();
    advance(3600_000);
    await connector.syncSteps(account, dayStart, dayEnd);
    assert.equal(
      (await vault.getBinding(account))?.grant?.refreshToken,
      "fixture-new-refresh",
    );
  } finally {
    localDatabase.close();
  }
});

Deno.test("scope withdrawal changes connected state and allows fresh consent", async () => {
  let readCount = 0;
  const { localDatabase, connector, authorize } = prepare({
    steps: () => {
      readCount++;
      return readCount === 1 ? Response.json({}) : Response.json({
        error: { details: [{ reason: "ACCESS_TOKEN_SCOPE_INSUFFICIENT" }] },
      }, { status: 403 });
    },
  });
  try {
    await authorize();
    await connector.syncSteps(account, dayStart, dayEnd);
    await assert.rejects(
      () => connector.syncSteps(account, dayStart, dayEnd),
      error("needsConsent"),
    );
    assert.equal(await connector.status(account), "needsConsent");
    assert.equal(await authorize(), "awaitingFirstSync");
  } finally {
    localDatabase.close();
  }
});

Deno.test("revocation blocks data even when Google needs a retry and then permits relinking", async () => {
  let revokeCount = 0;
  const { localDatabase, connector, authorize, start } = prepare({
    revoke: () => (++revokeCount === 1
      ? new Response("try later", { status: 503 })
      : new Response(null, { status: 200 })),
  });
  try {
    const stateBeforeDisconnect = await start();
    await connector.disconnect(account);
    await assert.rejects(
      () =>
        connector.completeAuthorization(account, {
          state: stateBeforeDisconnect,
          code: "code",
        }),
      error("staleConnection"),
    );
    await authorize();
    await assert.rejects(
      () => connector.disconnect(account),
      error("providerUnavailable"),
    );
    assert.equal(await connector.status(account), "disconnectPending");
    await assert.rejects(
      () => connector.syncSteps(account, dayStart, dayEnd),
      error("needsConsent"),
    );
    await connector.disconnect(account);
    assert.equal(await connector.status(account), "notConnected");
    assert.equal(await authorize(), "awaitingFirstSync");
  } finally {
    localDatabase.close();
  }
});

Deno.test("local atomic vault encrypts grants and prevents copied ciphertext or concurrent state reuse", async () => {
  const { localDatabase, store, vault, authorize } = prepare();
  try {
    await authorize();
    const key = ["bil-google-health-v1", clientId, account, "grant"];
    const sealed = await store.read(key);
    assert.ok(sealed);
    assert.equal(
      new TextDecoder().decode(sealed.bytes).includes("fixture-refresh-token"),
      false,
    );
    const binding = await vault.getBinding(account);
    assert.ok(binding);
    const next: GoogleHealthBinding = { ...binding, version: "race-a" };
    const casRace = await Promise.all([
      vault.compareAndSwapBinding(account, binding.version, next),
      vault.compareAndSwapBinding(account, binding.version, {
        ...next,
        version: "race-b",
      }),
    ]);
    assert.deepEqual(casRace.sort(), [false, true]);
    const otherKey = [
      "bil-google-health-v1",
      clientId,
      alternateAccount,
      "grant",
    ];
    assert.equal(
      await store.compareAndSwap(otherKey, null, sealed.bytes),
      true,
    );
    await assert.rejects(
      () => vault.getBinding(alternateAccount),
      /google_health_vault_invalid/,
    );
    await vault.storeAuthorization(account, "local-hash", {
      expiresAt: clockStart + 10000,
      verifier: "fixture-verifier",
      expectedVersion: "race-a",
    });
    const result = await Promise.all([
      vault.consumeAuthorization(account, "local-hash"),
      vault.consumeAuthorization(account, "local-hash"),
    ]);
    assert.equal(result.filter(Boolean).length, 1);
  } finally {
    localDatabase.close();
  }
});

Deno.test("access-token rejection refreshes at most once and never exposes provider error text", async () => {
  let reads = 0;
  let refreshes = 0;
  const { localDatabase, connector, authorize } = prepare({
    token: (form) => {
      if (form.get("grant_type") === "authorization_code") {
        return Response.json(tokens);
      }
      refreshes++;
      return Response.json({ ...tokens, access_token: "fixture-new-access" });
    },
    steps: () => {
      reads++;
      return new Response("provider may echo sensitive details", {
        status: 401,
      });
    },
  });
  try {
    await authorize();
    await assert.rejects(
      () => connector.syncSteps(account, dayStart, dayEnd),
      error("needsConsent"),
    );
    assert.equal(reads, 2);
    assert.equal(refreshes, 1);
    assert.equal(await connector.status(account), "needsConsent");
  } finally {
    localDatabase.close();
  }
});

Deno.test("ongoing health reads cannot restore a revoked connection", async () => {
  let provided: GoogleHealthActivityConnector | null = null;
  const { localDatabase, connector, authorize } = prepare({
    steps: async () => {
      await provided!.disconnect(account);
      return Response.json({ dataPoints: [makePoint("01", "02", "32")] });
    },
  });
  provided = connector;
  try {
    await authorize();
    await assert.rejects(
      () => connector.syncSteps(account, dayStart, dayEnd),
      error("staleConnection"),
    );
    assert.equal(await connector.status(account), "notConnected");
  } finally {
    localDatabase.close();
  }
});
