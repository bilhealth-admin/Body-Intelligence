import {
  assertEquals,
  assertStringIncludes,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import { integrityPayloadDigest } from "../_shared/mobile_integrity.ts";
import {
  labelIntegrityFixtureAction,
  labelIntegrityFixtureBody,
  labelIntegrityFixtureDigest,
} from "../read-nutrition-label/integrity_fixture.ts";
import { evaluatePlayIntegrityVerdict, handler } from "./index.ts";

const packageName = "com.bilhealth.bodyintelligencelog";
const requestHash = "request-bound-hash";
const now = Date.parse("2026-09-05T12:00:00Z");
const ownerId = "00000000-0000-4000-8000-000000000001";
const duplicateRequestId = "pi-00000000-0000-4000-8000-000000000001";
const protectedAction = "ai_coach.request";
const payloadDigest = "a".repeat(64);

function validPayload() {
  return {
    requestDetails: {
      requestPackageName: packageName,
      requestHash,
      timestampMillis: String(now - 1_000),
    },
    accountDetails: { appLicensingVerdict: "LICENSED" },
    appIntegrity: {
      appRecognitionVerdict: "PLAY_RECOGNIZED",
      packageName,
      certificateSha256Digest: ["A".repeat(43)],
      versionCode: "42",
    },
    deviceIntegrity: {
      deviceRecognitionVerdict: ["MEETS_DEVICE_INTEGRITY"],
    },
  };
}

type DuplicateEvent = {
  request_package_name?: string;
  action: string;
  payload_digest: string;
  request_hash: string;
  mode: string;
  decision: string;
  reason: string;
  app_licensing_verdict: string;
  app_recognition_verdict: string;
  device_recognition_verdict: string[];
};

type GrantCandidate = {
  id: string;
  owner_id: string;
  platform: string;
  source_id: string;
  action: string;
  payload_digest: string;
  expires_at: string;
  consumed_at: string | null;
};

function duplicateEvent(
  overrides: Partial<DuplicateEvent> = {},
): DuplicateEvent {
  return {
    action: protectedAction,
    payload_digest: payloadDigest,
    request_hash: requestHash,
    mode: "enforce",
    decision: "enforce_allow",
    reason: "all_core_verdicts_pass",
    app_licensing_verdict: "LICENSED",
    app_recognition_verdict: "PLAY_RECOGNIZED",
    device_recognition_verdict: ["MEETS_DEVICE_INTEGRITY"],
    ...overrides,
  };
}

function grantCandidate(
  overrides: Partial<GrantCandidate> = {},
): GrantCandidate {
  return {
    id: "10000000-0000-4000-8000-000000000001",
    owner_id: ownerId,
    platform: "android",
    source_id: duplicateRequestId,
    action: protectedAction,
    payload_digest: payloadDigest,
    expires_at: "2999-01-01T00:00:00.000Z",
    consumed_at: null,
    ...overrides,
  };
}

function duplicateRequest(overrides: Record<string, unknown> = {}) {
  return new Request("https://example.test/play-integrity", {
    method: "POST",
    headers: {
      authorization: "Bearer test-session",
      "content-type": "application/json",
    },
    body: JSON.stringify({
      request_id: duplicateRequestId,
      action: protectedAction,
      payload_digest: payloadDigest,
      request_hash: requestHash,
      integrity_token: "opaque-token",
      ...overrides,
    }),
  });
}

function duplicateHarness({
  event,
  grant,
}: {
  event: DuplicateEvent;
  grant: GrantCandidate | null;
}) {
  const observations = {
    verifierCalls: 0,
    grantWrites: 0,
    grantFilters: [] as Array<{
      operator: "eq" | "is" | "gt";
      column: string;
      value: unknown;
    }>,
  };

  function query(table: string) {
    const filters: typeof observations.grantFilters = [];
    const builder = {
      select: (_columns: string) => builder,
      eq: (column: string, value: unknown) => {
        filters.push({ operator: "eq" as const, column, value });
        return builder;
      },
      is: (column: string, value: unknown) => {
        filters.push({ operator: "is" as const, column, value });
        return builder;
      },
      gt: (column: string, value: unknown) => {
        filters.push({ operator: "gt" as const, column, value });
        return builder;
      },
      maybeSingle: () => {
        if (table === "bil_play_integrity_events") {
          return Promise.resolve({ data: event, error: null });
        }
        observations.grantFilters.push(...filters);
        const matches = grant != null && filters.every((filter) => {
          const actual = grant[filter.column as keyof GrantCandidate];
          if (filter.operator === "gt") {
            return String(actual) > String(filter.value);
          }
          return actual === filter.value;
        });
        return Promise.resolve({ data: matches ? grant : null, error: null });
      },
      upsert: () => {
        observations.grantWrites += 1;
        throw new Error("duplicate path must never issue a grant");
      },
    };
    return builder;
  }

  return {
    observations,
    dependencies: {
      serverSetting: (name: string) =>
        name === "SUPABASE_URL"
          ? "https://tgmanzhqulksykhslrzb.supabase.co"
          : "",
      clients: (() => ({
        auth: {
          auth: {
            getUser: () =>
              Promise.resolve({
                data: { user: { id: ownerId } },
                error: null,
              }),
          },
          rpc: () => Promise.resolve({ data: null, error: null }),
        },
        admin: { from: (table: string) => query(table) },
      })) as never,
      decodeIntegrityToken: (() => {
        observations.verifierCalls += 1;
        return Promise.reject(new Error("duplicate path must not reverify"));
      }) as never,
    },
  };
}

Deno.test("Play Integrity accepts a fresh, request-bound core verdict", () => {
  const result = evaluatePlayIntegrityVerdict({
    payload: validPayload(),
    packageName,
    requestHash,
    expectedRequestHash: requestHash,
    now,
  });

  assertEquals(result.failures, []);
});

Deno.test("Play Integrity denies request binding and app identity mismatches", () => {
  const payload = validPayload();
  payload.requestDetails.requestHash = "other-hash";
  payload.appIntegrity.packageName = "com.example.imposter";
  payload.appIntegrity.certificateSha256Digest = [];

  const result = evaluatePlayIntegrityVerdict({
    payload,
    packageName,
    requestHash,
    expectedRequestHash: "server-computed-other-hash",
    now,
  });

  assertStringIncludes(result.failures.join(","), "server_hash_mismatch");
  assertStringIncludes(result.failures.join(","), "google_hash_mismatch");
  assertStringIncludes(result.failures.join(","), "app_package_mismatch");
  assertStringIncludes(
    result.failures.join(","),
    "app_certificate_digest_invalid",
  );
});

Deno.test("Play Integrity denies stale or incomplete verdicts", () => {
  const payload = validPayload();
  payload.requestDetails.timestampMillis = String(now - 5 * 60_000 - 1);
  payload.accountDetails.appLicensingVerdict = "UNEVALUATED";
  payload.deviceIntegrity.deviceRecognitionVerdict = [];

  const result = evaluatePlayIntegrityVerdict({
    payload,
    packageName,
    requestHash,
    expectedRequestHash: requestHash,
    now,
  });

  assertStringIncludes(result.failures.join(","), "stale_or_invalid_timestamp");
  assertStringIncludes(result.failures.join(","), "license_unevaluated");
  assertStringIncludes(result.failures.join(","), "device_integrity_not_met");
});

Deno.test("Play Integrity never upgrades a legacy observe event to a grant", async () => {
  const harness = duplicateHarness({
    event: duplicateEvent({
      mode: "observe",
      decision: "observe_allow",
    }),
    grant: null,
  });

  const response = await handler(duplicateRequest(), harness.dependencies);
  const body = await response.json();

  assertEquals(response.status, 403);
  assertEquals(body.allowed, false);
  assertEquals(body.reason, "cached_verdict_not_grantable");
  assertEquals(harness.observations.grantFilters, []);
  assertEquals(harness.observations.grantWrites, 0);
  assertEquals(harness.observations.verifierCalls, 0);
});

Deno.test("Play Integrity rejects duplicate event field mismatch", async () => {
  const harness = duplicateHarness({
    event: duplicateEvent({ action: "store.verify_purchase" }),
    grant: grantCandidate(),
  });

  const response = await handler(duplicateRequest(), harness.dependencies);

  assertEquals(response.status, 409);
  assertEquals(await response.json(), { error: "request_id_reuse_mismatch" });
  assertEquals(harness.observations.grantFilters, []);
  assertEquals(harness.observations.grantWrites, 0);
  assertEquals(harness.observations.verifierCalls, 0);
});

Deno.test("Play Integrity rejects expired, consumed, or mismatched duplicate grants", async () => {
  for (
    const scenario of [
      {
        name: "expired",
        grant: grantCandidate({ expires_at: "2000-01-01T00:00:00.000Z" }),
      },
      {
        name: "consumed",
        grant: grantCandidate({
          consumed_at: "2026-09-05T12:00:00.000Z",
        }),
      },
      {
        name: "mismatched",
        grant: grantCandidate({ payload_digest: "b".repeat(64) }),
      },
    ]
  ) {
    const harness = duplicateHarness({
      event: duplicateEvent(),
      grant: scenario.grant,
    });

    const response = await handler(duplicateRequest(), harness.dependencies);
    const body = await response.json();

    assertEquals(response.status, 409, scenario.name);
    assertEquals(body.allowed, false, scenario.name);
    assertEquals(body.reason, "integrity_grant_not_available", scenario.name);
    assertEquals(
      harness.observations.grantFilters.slice(0, 6),
      [
        { operator: "eq", column: "owner_id", value: ownerId },
        { operator: "eq", column: "platform", value: "android" },
        {
          operator: "eq",
          column: "source_id",
          value: duplicateRequestId,
        },
        { operator: "eq", column: "action", value: protectedAction },
        {
          operator: "eq",
          column: "payload_digest",
          value: payloadDigest,
        },
        { operator: "is", column: "consumed_at", value: null },
      ],
      scenario.name,
    );
    assertEquals(
      harness.observations.grantFilters[6]?.operator,
      "gt",
      scenario.name,
    );
    assertEquals(
      harness.observations.grantFilters[6]?.column,
      "expires_at",
      scenario.name,
    );
    assertEquals(harness.observations.grantWrites, 0, scenario.name);
    assertEquals(harness.observations.verifierCalls, 0, scenario.name);
  }
});

Deno.test("Play Integrity returns only an exact outstanding duplicate grant", async () => {
  const grant = grantCandidate();
  const harness = duplicateHarness({ event: duplicateEvent(), grant });

  const response = await handler(duplicateRequest(), harness.dependencies);
  const body = await response.json();

  assertEquals(response.status, 200);
  assertEquals(body.allowed, true);
  assertEquals(body.duplicate, true);
  assertEquals(body.grant, { id: grant.id, expires_at: grant.expires_at });
  assertEquals(harness.observations.grantWrites, 0);
  assertEquals(harness.observations.verifierCalls, 0);
});

Deno.test("Play Integrity issues a grant for the exact printed-label Android fingerprint", async () => {
  const fingerprint = "i0udkT9D0ktdal3utIQsMxI4b3VOhwWfbICqXq7HpTY";
  assertEquals(
    await integrityPayloadDigest(labelIntegrityFixtureBody),
    labelIntegrityFixtureDigest,
  );
  const decoderFixture = await localSigner("bil-health");
  const writes: { table: string; row: Record<string, unknown> }[] = [];
  function tableOperations(table: string) {
    const query = {
      select: () => query,
      eq: () => query,
      maybeSingle: () => Promise.resolve({ data: null, error: null }),
      insert: (row: Record<string, unknown>) => {
        writes.push({ table, row });
        return Promise.resolve({ error: null });
      },
      upsert: (row: Record<string, unknown>) => {
        writes.push({ table, row });
        return query;
      },
      single: () => Promise.resolve({ data: grantCandidate(), error: null }),
    };
    return query;
  }
  const response = await handler(
    duplicateRequest({
      action: labelIntegrityFixtureAction,
      payload_digest: labelIntegrityFixtureDigest,
      request_hash: fingerprint,
    }),
    {
      serverSetting: (name) => {
        if (name === "SUPABASE_URL") return productionOrigin;
        if (
          name === "BIL_PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON"
        ) return decoderFixture;
        return "";
      },
      clients: (() => ({
        auth: {
          auth: {
            getUser: () =>
              Promise.resolve({ data: { user: { id: ownerId } }, error: null }),
          },
          rpc: () => Promise.resolve({ error: null }),
        },
        admin: { from: tableOperations },
      })) as never,
      decodeIntegrityToken: () => {
        const payload = validPayload();
        payload.requestDetails.requestHash = fingerprint;
        payload.requestDetails.timestampMillis = String(Date.now());
        return Promise.resolve({ packageName, payload });
      },
    },
  );
  const result = await response.json();
  assertEquals(response.status, 200, JSON.stringify(result));
  assertEquals(result.allowed, true);
  assertEquals(result.trustworthy, true);
  assertEquals(writes.map(({ table }) => table), [
    "bil_play_integrity_events",
    "bil_mobile_integrity_grants",
  ]);
  assertEquals(writes[0].row.request_hash, fingerprint);
  assertEquals(writes[1].row, {
    owner_id: ownerId,
    platform: "android",
    source_id: duplicateRequestId,
    action: labelIntegrityFixtureAction,
    payload_digest: labelIntegrityFixtureDigest,
  });
});

Deno.test("Play Integrity issue limiting rejects before verifier or persistence", async () => {
  for (
    const scenario of [
      {
        message: "rate limit exceeded",
        status: 429,
        reason: "rate_limited",
      },
      {
        message: "database unavailable",
        status: 503,
        reason: "rate_limit_unavailable",
      },
    ]
  ) {
    const rateCalls: Array<Record<string, unknown>> = [];
    let verifierCalls = 0;
    let persistenceCalls = 0;
    const response = await handler(
      new Request("https://example.test/play-integrity", {
        method: "POST",
        headers: {
          authorization: "Bearer test-session",
          "content-type": "application/json",
        },
        body: JSON.stringify({
          request_id: "pi-00000000-0000-4000-8000-000000000001",
          action: "ai_coach.request",
          payload_digest: "a".repeat(64),
          request_hash: "request-bound-hash",
          integrity_token: "opaque-token",
        }),
      }),
      {
        serverSetting: (name) =>
          name === "SUPABASE_URL"
            ? "https://tgmanzhqulksykhslrzb.supabase.co"
            : "",
        clients: (() => ({
          auth: {
            auth: {
              getUser: () =>
                Promise.resolve({
                  data: {
                    user: { id: "00000000-0000-4000-8000-000000000001" },
                  },
                  error: null,
                }),
            },
            rpc: (name: string, params: Record<string, unknown>) => {
              rateCalls.push({ name, ...params });
              return Promise.resolve({
                data: null,
                error: { message: scenario.message },
              });
            },
          },
          admin: {
            from: () => {
              persistenceCalls += 1;
              throw new Error("persistence must not run");
            },
          },
        })) as never,
        decodeIntegrityToken: (() => {
          verifierCalls += 1;
          return Promise.reject(new Error("verifier must not run"));
        }) as never,
      },
    );

    assertEquals(response.status, scenario.status);
    assertEquals(await response.json(), {
      allowed: false,
      mode: "enforce",
      trustworthy: false,
      reason: scenario.reason,
    });
    assertEquals(rateCalls, [{
      name: "bil_consume_rate_limit",
      p_action: "play_integrity_issue",
      p_limit: 60,
      p_window_seconds: 3600,
    }]);
    assertEquals(verifierCalls, 0);
    assertEquals(persistenceCalls, 0);
  }
});

const qaOrigin = "https://tkwtnoycdelthnxwtpdo.supabase.co";
const productionOrigin = "https://tgmanzhqulksykhslrzb.supabase.co";
const qaPackage = packageName + ".adqa";
const isolatedProject = "bil-qa-fixture";

function qaServerSettings(overrides: Partial<Record<string, string>> = {}) {
  const settings: Partial<Record<string, string>> = {
    SUPABASE_URL: qaOrigin,
    BIL_PLAY_INTEGRITY_PACKAGE_NAME: qaPackage,
    BIL_PLAY_INTEGRITY_QA_GCP_PROJECT_ID: isolatedProject,
    ...overrides,
  };
  return (key: string) => settings[key] ?? "";
}

async function localSigner(projectId: string) {
  const pair = await crypto.subtle.generateKey(
    {
      name: "RSASSA-PKCS1-v1_5",
      modulusLength: 2048,
      publicExponent: new Uint8Array([1, 0, 1]),
      hash: "SHA-256",
    },
    true,
    ["sign", "verify"],
  );
  const bytes = new Uint8Array(
    await crypto.subtle.exportKey("pkcs8", pair.privateKey),
  );
  return JSON.stringify({
    project_id: projectId,
    client_email: "fixture@" + projectId + ".iam.gserviceaccount.com",
    private_key: "-----BEGIN PRIVATE KEY-----\n" +
      btoa(String.fromCharCode(...bytes)) + "\n-----END PRIVATE KEY-----",
  });
}

Deno.test("isolated verifier rejects wrong origins, packages and pins before auth, Google or grants", async () => {
  for (
    const settings of [
      { SUPABASE_URL: qaOrigin + ".example" },
      { SUPABASE_URL: qaOrigin + "/other" },
      { SUPABASE_URL: "http://tkwtnoycdelthnxwtpdo.supabase.co" },
      {
        SUPABASE_URL: productionOrigin,
        BIL_PLAY_INTEGRITY_PACKAGE_NAME: qaPackage,
      },
      { BIL_PLAY_INTEGRITY_PACKAGE_NAME: packageName },
      { BIL_PLAY_INTEGRITY_PACKAGE_NAME: "" },
      { BIL_PLAY_INTEGRITY_QA_GCP_PROJECT_ID: "bil-health" },
      { BIL_PLAY_INTEGRITY_QA_GCP_PROJECT_ID: "" },
      { BIL_PLAY_INTEGRITY_QA_GCP_PROJECT_ID: "invalid/fixture" },
    ]
  ) {
    let clients = 0;
    const result = await handler(
      duplicateRequest({
        project_id: isolatedProject,
        package_name: qaPackage,
      }),
      {
        serverSetting: qaServerSettings(settings),
        clients: () => {
          clients++;
          throw new Error("unexpected client");
        },
      },
    );
    assertEquals([result.status, (await result.json()).reason, clients], [
      503,
      "play_integrity_environment_mismatch",
      0,
    ]);
  }
});

Deno.test("isolated replay requires an isolated usable signer and a matching recorded package", async () => {
  const valid = JSON.parse(await localSigner(isolatedProject));
  for (
    const [credential, recordedPackage, allowed] of [
      ["", qaPackage, false],
      ["null", qaPackage, false],
      [
        JSON.stringify({ ...valid, project_id: "bil-health" }),
        qaPackage,
        false,
      ],
      [
        JSON.stringify({
          ...valid,
          client_email: "fixture@bil-health.iam.gserviceaccount.com",
        }),
        qaPackage,
        false,
      ],
      [
        JSON.stringify({ ...valid, private_key: "invalid-local-fixture" }),
        qaPackage,
        false,
      ],
      [JSON.stringify(valid), packageName, false],
      [JSON.stringify(valid), undefined, false],
      [JSON.stringify(valid), qaPackage, true],
    ] as const
  ) {
    const h = duplicateHarness({
      event: duplicateEvent({ request_package_name: recordedPackage }),
      grant: grantCandidate(),
    });
    const result = await handler(
      duplicateRequest({ project_id: "bil-health", package_name: packageName }),
      {
        ...h.dependencies,
        serverSetting: qaServerSettings({
          BIL_PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON: credential,
        }),
      },
    );
    assertEquals((await result.json()).allowed, allowed);
    assertEquals(h.observations.verifierCalls, 0);
    assertEquals(h.observations.grantWrites, 0);
    if (!allowed) assertEquals(h.observations.grantFilters.length, 0);
  }
});

const [classical, postQuantum, previous] = [
  "Hjwa_jALpnh6omJAO6LHpYjS6XQJmbwmX2UUAmkOYxE",
  "AdhWzBjtEsoXDvY0V57D0zKbAOWT8b9XfNNgUo_ny2U",
  "3srSfDZkDi4HVGMqvu-p7e3tnvbXk9lQCuu0ST1DCPQ",
];
const linkedStoreProject = "bil-health";
const uploadCertificate = "PyuYLOqHZ6kjbjZuVNvYU1hlMh6aQznQRxEJY96uemU";

function storeCertificateFailures(digests: unknown) {
  const payload = validPayload();
  Object.assign(payload.appIntegrity, {
    versionCode: "44",
    certificateSha256Digest: digests,
  });
  return evaluatePlayIntegrityVerdict({
    payload,
    packageName,
    now,
    requestHash,
    expectedRequestHash: requestHash,
    storeBuild: { versionCode: "44" },
  }).failures;
}

Deno.test("store QA checks each reported signer without a platform-specific count or order", () => {
  for (
    const reported of [
      [classical],
      [previous],
      [postQuantum],
      [postQuantum, classical],
      [classical, postQuantum],
      [classical, previous],
      [previous, postQuantum, classical],
      [postQuantum + "=", classical],
    ]
  ) {
    assertEquals(storeCertificateFailures(reported), []);
  }
});

Deno.test("store QA rejects unknown, upload and malformed entries anywhere in the array", () => {
  const unknown = "A".repeat(43);
  for (
    const reported of [
      undefined,
      null,
      [],
      classical,
      [unknown],
      [uploadCertificate],
      [classical, unknown],
      [unknown, postQuantum],
      [previous, uploadCertificate],
      [postQuantum, null],
      [false, previous],
      [classical + "=="],
      [" " + previous],
      [...Array(10).fill(classical), unknown],
    ]
  ) {
    assertEquals(storeCertificateFailures(reported), [
      "qa_signing_certificate_mismatch",
    ]);
  }
});
function storeSettings(project: string) {
  return {
    BIL_PLAY_INTEGRITY_QA_PROFILE: "existing-store-44",
    BIL_PLAY_INTEGRITY_QA_LINKED_PROJECT_ID: project,
    BIL_PLAY_INTEGRITY_QA_VERSION_CODE: "44",
    BIL_PLAY_INTEGRITY_QA_DECODER_EMAIL: "fixture@" + project +
      ".iam.gserviceaccount.com",
    BIL_PLAY_INTEGRITY_PACKAGE_NAME: packageName,
  };
}

Deno.test("store QA requires reviewed configuration before any verifier or database call", async () => {
  for (
    const override of [
      { SUPABASE_URL: productionOrigin },
      { SUPABASE_URL: qaOrigin + ".example" },
      { BIL_PLAY_INTEGRITY_QA_PROFILE: "unknown" },
      { BIL_PLAY_INTEGRITY_PACKAGE_NAME: qaPackage },
      { BIL_PLAY_INTEGRITY_QA_LINKED_PROJECT_ID: "" },
      { BIL_PLAY_INTEGRITY_QA_VERSION_CODE: "43" },
      storeSettings("another-valid-project"),
      { BIL_PLAY_INTEGRITY_QA_DECODER_EMAIL: "other@foreign.invalid" },
    ]
  ) {
    const response = await handler(duplicateRequest(), {
      serverSetting: qaServerSettings({
        ...storeSettings(linkedStoreProject),
        ...override,
      }),
      clients: () => {
        throw new Error("unexpected client");
      },
    });
    assertEquals([response.status, (await response.json()).reason], [
      503,
      "play_integrity_environment_mismatch",
    ]);
  }
});

Deno.test("store QA only recovers an unspent grant with the reviewed version and signer policy", async () => {
  const validSigner = await localSigner(linkedStoreProject);
  const marker = "store_qa_set:" + linkedStoreProject + ":44:" +
    [classical, postQuantum, previous].sort().join(",");
  for (
    const [reason, key, allowed] of [
      ["all_core_verdicts_pass", validSigner, false],
      ["store_qa:bil-health:44:" + previous, validSigner, false],
      [marker + "x", validSigner, false],
      [marker, "", false],
      [
        marker,
        JSON.stringify({
          ...JSON.parse(validSigner),
          client_email: "otherqa@" + linkedStoreProject +
            ".iam.gserviceaccount.com",
        }),
        false,
      ],
      [marker, validSigner, true],
    ] as const
  ) {
    const harness = duplicateHarness({
      event: Object.assign(duplicateEvent({ reason }), {
        request_package_name: packageName,
      }),
      grant: grantCandidate(),
    });
    const response = await handler(duplicateRequest(), {
      ...harness.dependencies,
      serverSetting: qaServerSettings({
        ...storeSettings(linkedStoreProject),
        BIL_PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON: validSigner,
        BIL_PLAY_INTEGRITY_QA_STORE_DECODER_JSON: key,
      }),
    });
    assertEquals((await response.json()).allowed, allowed);
    assertEquals(harness.observations.grantWrites, 0);
  }
});

Deno.test("fresh verification binds the server package; production and QA grant only on a matching decoded verdict", async () => {
  const bytes = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(
      "bil-integrity-v2\n" + protectedAction + "\n" + duplicateRequestId +
        "\n" + payloadDigest,
    ),
  );
  const hash = btoa(String.fromCharCode(...new Uint8Array(bytes))).replaceAll(
    "+",
    "-",
  ).replaceAll("/", "_").replace(/=+$/, "");
  for (
    const [
      origin,
      expectedPackage,
      project,
      reportedPackage,
      allowed,
      storeCase,
    ] of [
      [qaOrigin, qaPackage, isolatedProject, qaPackage, true, ""],
      [qaOrigin, qaPackage, isolatedProject, packageName, false, ""],
      [productionOrigin, packageName, "bil-health", packageName, true, ""],
      [qaOrigin, packageName, linkedStoreProject, packageName, true, "valid"],
      [
        qaOrigin,
        packageName,
        linkedStoreProject,
        packageName,
        false,
        "wrong version",
      ],
      [
        qaOrigin,
        packageName,
        linkedStoreProject,
        packageName,
        false,
        "wrong certificate",
      ],
      [
        qaOrigin,
        packageName,
        linkedStoreProject,
        qaPackage,
        false,
        "wrong package",
      ],
    ] as const
  ) {
    let decoded = 0, granted = 0;
    const dependencies = {
      serverSetting: qaServerSettings({
        SUPABASE_URL: origin,
        BIL_PLAY_INTEGRITY_PACKAGE_NAME: origin === productionOrigin
          ? ""
          : expectedPackage,
        BIL_PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON: storeCase
          ? ""
          : await localSigner(project),
        ...(storeCase
          ? {
            ...storeSettings(project),
            BIL_PLAY_INTEGRITY_QA_STORE_DECODER_JSON: await localSigner(
              project,
            ),
          }
          : {}),
      }),
      clients: (() => ({
        auth: {
          auth: {
            getUser: () => ({ data: { user: { id: ownerId } }, error: null }),
          },
          rpc: () => ({ error: null }),
        },
        admin: {
          from: (table: string) => {
            const chain = {
              select: () => chain,
              eq: () => chain,
              maybeSingle: () => ({ data: null, error: null }),
              insert: () => ({ error: null }),
              upsert: () => {
                if (table === "bil_mobile_integrity_grants") granted++;
                return chain;
              },
              single: () => ({
                data: {
                  id: "local-grant",
                  expires_at: "future",
                  consumed_at: null,
                },
                error: null,
              }),
            };
            return chain;
          },
        },
      })) as never,
      decodeIntegrityToken: async (_token: string, pkg: string) => {
        decoded++;
        assertEquals(pkg, expectedPackage);
        const payload = validPayload();
        Object.assign(payload.requestDetails, {
          requestHash: hash,
          timestampMillis: String(Date.now()),
          requestPackageName: reportedPackage,
        });
        payload.appIntegrity.packageName = reportedPackage;
        if (storeCase) {
          payload.appIntegrity.versionCode = storeCase === "wrong version"
            ? "43"
            : "44";
          payload.appIntegrity.certificateSha256Digest = [
            storeCase === "wrong certificate"
              ? "B".repeat(42) + "A"
              : postQuantum,
            classical,
          ];
        }
        return { packageName: reportedPackage, payload };
      },
    };
    const result = await handler(
      duplicateRequest({
        request_hash: hash,
        package_name: "client-chosen",
        project_id: "client-chosen",
      }),
      dependencies as never,
    );
    assertEquals([(await result.json()).allowed, decoded, granted], [
      allowed,
      1,
      allowed ? 1 : 0,
    ]);
  }
});
