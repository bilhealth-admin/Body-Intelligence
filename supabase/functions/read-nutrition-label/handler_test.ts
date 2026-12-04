import {
  type LabelImage,
  maxLabelImageBytes,
  maxLabelRequestBytes,
} from "./contract.ts";
import {
  createReadNutritionLabelHandler,
  type LabelReservation,
  type ReadNutritionLabelPorts,
} from "./handler.ts";

const id = "label_request_0001";
const grant = "12345678-1234-4234-8234-123456789abc";
const owner = "authenticated-owner";
const sampleFields = [
  { field: "basis", raw_text: "لكل ١٠٠ غ", image_index: 0 },
  { field: "basis", raw_text: "لكل حصة", image_index: 0 },
  {
    field: "energy",
    raw_text: "١٢٫٥",
    raw_unit: "كيلوكالوري",
    column: "لكل ١٠٠ غ",
    image_index: 0,
    confidence: 0.99,
  },
  {
    field: "energy",
    raw_text: "6",
    raw_unit: "kcal",
    column: "لكل حصة",
    image_index: 1,
  },
  { field: "salt", raw_text: "0.3", raw_unit: "g", image_index: 1 },
  { field: "sodium", raw_text: "0", raw_unit: "mg", image_index: 1 },
  { field: "irrelevant", raw_text: "omit", image_index: 0 },
  { field: "energy", raw_text: "wrong image", image_index: 3 },
];

function assert(
  condition: unknown,
  message = "assertion failed",
): asserts condition {
  if (!condition) throw new Error(message);
}

function equal(actual: unknown, expected: unknown) {
  const got = JSON.stringify(actual);
  const want = JSON.stringify(expected);
  assert(got === want, `expected ${want}, received ${got}`);
}

async function image(seed: number): Promise<LabelImage> {
  const bytes = Uint8Array.of(137, 80, 78, 71, 13, 10, 26, 10, seed);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return {
    mime_type: "image/png",
    image_sha256: Array.from(
      new Uint8Array(digest),
      (n) => n.toString(16).padStart(2, "0"),
    )
      .join(""),
    image_base64: btoa(String.fromCharCode(...bytes)),
  };
}

async function labelRequest(options: {
  images?: LabelImage[];
  signal?: AbortSignal;
  headers?: Record<string, string>;
  body?: Record<string, unknown>;
} = {}): Promise<Request> {
  return new Request("https://example.invalid/read-nutrition-label", {
    method: "POST",
    headers: {
      "authorization": "Bearer synthetic_session",
      "content-type": "application/json",
      "x-idempotency-key": id,
      ...options.headers,
    },
    body: JSON.stringify({
      schema_version: 1,
      purpose: "nutrition_label_ocr",
      request_id: id,
      requested_locale: "ar-JO",
      images: options.images ?? [await image(1), await image(2)],
      _integrity: { grant_id: grant },
      ...options.body,
    }),
    signal: options.signal,
  });
}

function fake(overrides: Partial<ReadNutritionLabelPorts> = {}) {
  type ReserveInput = Parameters<ReadNutritionLabelPorts["reserve"]>[0];
  type Settlement = Parameters<ReadNutritionLabelPorts["settle"]>[0];
  const events: string[] = [];
  const requests: ReserveInput[] = [];
  const settlements: Settlement[] = [];
  const ports: ReadNutritionLabelPorts = {
    authenticate: (authorization) => {
      events.push("authenticate");
      equal(authorization, "Bearer synthetic_session");
      return Promise.resolve(owner);
    },
    hasConsent: (input) => {
      events.push("consent");
      equal(input.ownerId, owner);
      equal(input.purpose, "nutrition_label_ocr");
      equal(input.policyVersion, "1");
      return Promise.resolve(true);
    },
    consumeIntegrity: (input) => {
      events.push("integrity");
      equal(input.ownerId, owner);
      equal(input.action, "read-nutrition-label");
      equal(input.body._integrity, { grant_id: grant });
      equal(input.body.requested_locale, "ar-JO");
      return Promise.resolve(true);
    },
    reserve: (input) => {
      events.push("reserve");
      requests.push(input);
      return Promise.resolve({
        state: "reserved",
        reservationId: "known-transaction",
      });
    },
    settle: (input) => {
      events.push("settle");
      settlements.push(input);
      return Promise.resolve(true);
    },
    extractWithGemini: (input) => {
      events.push("Gemini");
      equal(input.locale, "ar");
      equal(input.images.map(({ mime_type }) => mime_type), [
        "image/png",
        "image/png",
      ]);
      return Promise.resolve({
        fields: sampleFields,
        usage: { inputTokens: 20, outputTokens: -1, costUsd: NaN },
      });
    },
    ...overrides,
  };
  return { events, requests, settlements, ports };
}

async function expectError(response: Response, status: number, error: string) {
  equal(response.status, status);
  equal(response.headers.get("cache-control"), "no-store");
  equal(await response.json(), { error });
}

Deno.test("label extraction preserves the printed evidence and charges a purpose-specific receipt", async () => {
  const { ports, events, requests, settlements } = fake();
  const response = await createReadNutritionLabelHandler(ports)(
    await labelRequest(),
  );
  equal(response.status, 200);
  equal(response.headers.get("cache-control"), "no-store");
  const result = await response.json();
  equal(result.schema_version, 1);
  equal(result.purpose, "nutrition_label_ocr");
  equal(result.request_id, id);
  equal(result.response_locale, "ar");
  equal(
    result.fields.map((value: Record<string, unknown>) => value.field),
    ["basis", "basis", "energy", "energy", "salt", "sodium"],
  );
  equal(result.fields[2], {
    field: "energy",
    raw_text: "١٢٫٥",
    raw_unit: "كيلوكالوري",
    column: "لكل ١٠٠ غ",
    image_index: 0,
    needs_confirmation: true,
  });
  equal(result.fields[3].column, "لكل حصة");
  equal(result.fields[5].raw_text, "0");
  assert(!Object.hasOwn(result, "images"));
  assert(
    result.fields.every((value: Record<string, unknown>) =>
      value.needs_confirmation === true
    ),
  );
  equal(events, [
    "authenticate",
    "consent",
    "integrity",
    "reserve",
    "consent",
    "Gemini",
    "consent",
    "settle",
  ]);
  equal(requests[0].requestId, `nutrition-label:${id}`);
  assert(/^[a-f0-9]{64}$/.test(requests[0].payloadDigest));
  equal(settlements[0], {
    ownerId: owner,
    requestId: requests[0].requestId,
    payloadDigest: requests[0].payloadDigest,
    reservationId: "known-transaction",
    outcome: "succeeded",
    response: result,
    usage: { inputTokens: 20 },
  });
});

Deno.test("missing configuration, authentication, consent or attestation never reserves quota", async () => {
  const { ports, events } = fake();
  await expectError(
    await createReadNutritionLabelHandler(null)(await labelRequest()),
    503,
    "label_service_not_configured",
  );
  await expectError(
    await createReadNutritionLabelHandler(ports)(
      await labelRequest({
        headers: { authorization: "" },
      }),
    ),
    401,
    "authentication_required",
  );
  equal(events, []);
  await expectError(
    await createReadNutritionLabelHandler({
      ...ports,
      authenticate: () => Promise.resolve(null),
    })(
      await labelRequest(),
    ),
    401,
    "invalid_session",
  );
  equal(events, []);
  await expectError(
    await createReadNutritionLabelHandler({
      ...ports,
      hasConsent: () => Promise.resolve(false),
    })(
      await labelRequest(),
    ),
    403,
    "label_consent_required",
  );
  equal(events, ["authenticate"]);
  await expectError(
    await createReadNutritionLabelHandler({
      ...ports,
      consumeIntegrity: () => Promise.resolve(false),
    })(
      await labelRequest(),
    ),
    403,
    "label_integrity_required",
  );
  equal(events, ["authenticate", "authenticate", "consent"]);
});

Deno.test("invalid image payloads, replay headers and unsupported bodies never reach integrity or quota", async () => {
  const { ports, events } = fake();
  const invoke = createReadNutritionLabelHandler(ports);
  const valid = await image(1);
  const invalidInputs = [
    { images: [] },
    { images: [valid, valid, valid] },
    { images: [{ ...valid, mime_type: "image/jpeg" as const }] },
    { images: [{ ...valid, image_sha256: "0".repeat(64) }] },
    { images: [{ ...valid, image_base64: "!".repeat(12) }] },
    { body: { purpose: "meal_photo" } },
    { body: { unexpected: "not part of the attested contract" } },
    { headers: { "x-idempotency-key": "some_other_request" } },
  ];
  for (const input of invalidInputs) {
    await expectError(
      await invoke(await labelRequest(input)),
      400,
      "invalid_label_request",
    );
  }
  await expectError(
    await invoke(
      await labelRequest({ headers: { "content-type": "text/plain" } }),
    ),
    415,
    "unsupported_label_media_type",
  );
  await expectError(
    await invoke(
      await labelRequest({
        headers: { "content-length": String(maxLabelRequestBytes + 1) },
      }),
    ),
    413,
    "label_image_too_large",
  );
  const maxEncodedLength = Math.ceil(maxLabelImageBytes / 3) * 4;
  await expectError(
    await invoke(
      await labelRequest({
        images: [{ ...valid, image_base64: "A".repeat(maxEncodedLength) }],
      }),
    ),
    413,
    "label_image_too_large",
  );
  equal([...new Set(events)], ["authenticate", "consent"]);
});

Deno.test("payload digest binds ordered photos and resolved locale independently of grant", async () => {
  const { ports, requests } = fake({
    consumeIntegrity: () => Promise.resolve(true),
    extractWithGemini: () =>
      Promise.resolve({
        fields: [{ field: "fat", raw_text: "1", image_index: 0 }],
      }),
  });
  const invoke = createReadNutritionLabelHandler(ports);
  const [first, second] = await Promise.all([image(1), image(2)]);
  const requestsToSend = [
    { images: [first, second] },
    {
      images: [first, second],
      body: { _integrity: { grant_id: grant.replace("abc", "a00") } },
    },
    { images: [second, first] },
    { images: [first, second], body: { requested_locale: "en-US" } },
  ];
  for (const input of requestsToSend) {
    equal((await invoke(await labelRequest(input))).status, 200);
  }
  equal(requests[0].payloadDigest, requests[1].payloadDigest);
  assert(requests[0].payloadDigest !== requests[2].payloadDigest);
  assert(requests[0].payloadDigest !== requests[3].payloadDigest);
});

Deno.test("a single photo can produce a draft only for its own image index", async () => {
  const { ports } = fake({
    extractWithGemini: ({ images }) => {
      equal(images.length, 1);
      return Promise.resolve({ fields: sampleFields });
    },
  });
  const result = await createReadNutritionLabelHandler(ports)(
    await labelRequest({ images: [await image(1)] }),
  );
  equal(result.status, 200);
  const { fields } = await result.json();
  equal(
    fields.map((
      { field, image_index }: { field: string; image_index: number },
    ) => [field, image_index]),
    [["basis", 0], ["basis", 0], ["energy", 0]],
  );
});

Deno.test("quota and in-flight idempotency states return typed errors without provider work", async () => {
  const cases: readonly [LabelReservation, number, string][] = [
    [{ state: "payload_mismatch" }, 409, "idempotency_payload_mismatch"],
    [{ state: "in_progress" }, 409, "label_request_in_progress"],
    [{ state: "request_expired" }, 409, "label_request_expired"],
    [{ state: "consent_required" }, 403, "label_consent_required"],
    [{ state: "quota_exhausted" }, 429, "label_quota_exhausted"],
    [{ state: "boost_required" }, 402, "label_boost_required"],
  ];
  for (const [reservation, status, code] of cases) {
    const { ports, events } = fake({
      reserve: () => Promise.resolve(reservation),
    });
    await expectError(
      await createReadNutritionLabelHandler(ports)(await labelRequest()),
      status,
      code,
    );
    equal(events, ["authenticate", "consent", "integrity"]);
  }
});

Deno.test("an exact cached result still requires consent and integrity and never calls Gemini", async () => {
  const initial = fake();
  const accepted = await createReadNutritionLabelHandler(initial.ports)(
    await labelRequest(),
  );
  equal(accepted.status, 200);
  const cached = await accepted.json();
  const { ports, events } = fake({
    reserve: () => Promise.resolve({ state: "cached", response: cached }),
  });
  const repeated = await createReadNutritionLabelHandler(ports)(
    await labelRequest(),
  );
  equal(repeated.status, 200);
  equal(await repeated.json(), cached);
  equal(events, ["authenticate", "consent", "integrity", "consent"]);
  const wrongReceipt = {
    ...ports,
    reserve: () =>
      Promise.resolve({
        state: "cached" as const,
        response: { ...cached, request_id: "unrelated_receipt" },
      }),
  };
  await expectError(
    await createReadNutritionLabelHandler(wrongReceipt)(await labelRequest()),
    503,
    "label_receipt_invalid",
  );
});

Deno.test("empty or structurally ambiguous provider output refunds exactly once", async () => {
  const samples: readonly [unknown, number, string][] = [
    [[], 422, "label_unreadable"],
    [{}, 502, "invalid_label_response"],
    [
      [{
        field: "protein",
        raw_text: "1",
        image_index: 0,
        column: { malformed: true },
      }],
      502,
      "invalid_label_response",
    ],
  ];
  for (const [fields, status, code] of samples) {
    const { ports, settlements } = fake({
      extractWithGemini: () => Promise.resolve({ fields }),
    });
    await expectError(
      await createReadNutritionLabelHandler(ports)(await labelRequest()),
      status,
      code,
    );
    equal(settlements.map(({ outcome, response }) => [outcome, response]), [[
      "refunded",
      null,
    ]]);
  }
});

Deno.test("revoked consent after reserve prevents image transfer and after OCR prevents receipt", async () => {
  for (const allowedChecks of [1, 2]) {
    let checks = 0;
    const { ports, settlements, events } = fake({
      hasConsent: () => Promise.resolve(++checks <= allowedChecks),
    });
    await expectError(
      await createReadNutritionLabelHandler(ports)(await labelRequest()),
      403,
      "label_consent_required",
    );
    equal(
      events.filter((event) => event === "Gemini").length,
      allowedChecks - 1,
    );
    equal(settlements.map(({ outcome, response }) => [outcome, response]), [[
      "refunded",
      null,
    ]]);
  }
});

Deno.test("cancellation during reservation refunds the returned reservation", async () => {
  const controller = new AbortController();
  const { ports, settlements, events } = fake({
    reserve: () => {
      controller.abort();
      return Promise.resolve({
        state: "reserved",
        reservationId: "signed-off-before-cancel",
      });
    },
  });
  await expectError(
    await createReadNutritionLabelHandler(ports)(
      await labelRequest({ signal: controller.signal }),
    ),
    499,
    "label_request_cancelled",
  );
  assert(!events.includes("Gemini"));
  equal(
    settlements.map((
      { outcome, reservationId, response },
    ) => [outcome, reservationId, response]),
    [["refunded", "signed-off-before-cancel", null]],
  );
});

Deno.test("client abort and provider timeout cancel in-flight OCR and refund once", async () => {
  for (const disconnect of [true, false]) {
    const controller = new AbortController();
    const { promise: started, resolve } = Promise.withResolvers<AbortSignal>();
    const { ports, settlements } = fake({
      extractWithGemini: ({ signal }) => {
        resolve(signal);
        return new Promise<never>(() => {});
      },
    });
    const invoke = createReadNutritionLabelHandler(ports, {
      providerTimeoutMs: disconnect ? 1000 : 5,
    });
    const pending = invoke(await labelRequest({ signal: controller.signal }));
    const providerSignal = await started;
    if (disconnect) controller.abort();
    await expectError(
      await pending,
      disconnect ? 499 : 504,
      disconnect ? "label_request_cancelled" : "label_provider_timeout",
    );
    assert(providerSignal.aborted);
    equal(settlements.map(({ outcome, response }) => [outcome, response]), [[
      "refunded",
      null,
    ]]);
  }
});

Deno.test("an ambiguous successful settlement hides the draft and never attempts an opposite settlement", async () => {
  const attempts: string[] = [];
  const { ports } = fake({
    settle: ({ outcome }) => {
      attempts.push(outcome);
      return Promise.reject(new Error("synthetic private transport text"));
    },
  });
  await expectError(
    await createReadNutritionLabelHandler(ports)(await labelRequest()),
    503,
    "label_receipt_unavailable",
  );
  equal(attempts, ["succeeded"]);
});
