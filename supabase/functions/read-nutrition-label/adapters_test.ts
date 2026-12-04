import { integrityPayloadDigest } from "../_shared/mobile_integrity.ts";
import {
  createNutritionLabelServingHandler,
  type LabelServingDependencies,
} from "./adapters.ts";
import {
  createGeminiLabelExtractor,
  maxGeminiLabelResponseBytes,
} from "./gemini.ts";

const owner = "11111111-1111-4111-8111-111111111111";
const reservationId = "22222222-2222-4222-8222-222222222222";
const grant = "33333333-3333-4333-8333-333333333333";
const id = "label_example_0001";
const png = "iVBORw0KGgoB";
const row = {
  field: "fiber",
  raw_text: "١٫٥",
  raw_unit: "غ",
  column: "لكل حصة",
  image_index: 0,
};
const keys = {
  authorization: "Bearer test-only",
  "content-type": "application/json",
};
const endpoint = "https://example.invalid/read-nutrition-label";
const consentRpc = "bil_is_nutrition_label_consent_current_v1";
const integrityRpc = "bil_consume_mobile_integrity_grant";
const eligibleRpc = "bil_nutrition_label_eligible_v1";
const reserveRpc = "bil_reserve_nutrition_label_v1";
const settleRpc = "bil_settle_nutrition_label_v1";

function assert(ok: unknown, message = "assertion_failed"): asserts ok {
  if (!ok) throw new Error(message);
}

function equal(actual: unknown, expected: unknown) {
  assert(
    JSON.stringify(actual) === JSON.stringify(expected),
    `different values: ${JSON.stringify(actual)} / ${JSON.stringify(expected)}`,
  );
}

async function rejects(work: () => unknown | Promise<unknown>) {
  try {
    await work();
  } catch {
    return;
  }
  throw new Error("expected rejection");
}

async function requestBody() {
  const bytes = Uint8Array.from(
    atob(png),
    (character) => character.charCodeAt(0),
  );
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return {
    schema_version: 1,
    purpose: "nutrition_label_ocr",
    request_id: id,
    requested_locale: "ar-JO",
    images: [{
      mime_type: "image/png" as const,
      image_base64: png,
      image_sha256: Array.from(
        new Uint8Array(digest),
        (n) => n.toString(16).padStart(2, "0"),
      ).join(""),
    }],
  };
}

function capability(headers: HeadersInit = keys) {
  return new Request(endpoint, { headers });
}

async function postRequest(signal?: AbortSignal) {
  return new Request(endpoint, {
    method: "POST",
    headers: { ...keys, "x-idempotency-key": id },
    body: JSON.stringify({
      ...await requestBody(),
      _integrity: { grant_id: grant },
    }),
    signal,
  });
}

type DbResponse = Awaited<ReturnType<LabelServingDependencies["rpc"]>>;

function fake(overrides: {
  rpcResult?: (name: string, signal?: AbortSignal) => DbResponse;
  ownerId?: string | null;
} = {}) {
  const calls: {
    name: string;
    parameters: Record<string, unknown>;
    signal?: AbortSignal;
  }[] = [];
  const tokens: string[] = [];
  const providerInputs: unknown[] = [];
  const defaults: Record<string, unknown> = {
    [consentRpc]: true,
    [integrityRpc]: true,
    [eligibleRpc]: true,
    [reserveRpc]: { state: "reserved", reservation_id: reservationId },
    [settleRpc]: true,
  };
  const deps: LabelServingDependencies = {
    authenticateToken: (token) => {
      tokens.push(token);
      return Promise.resolve(
        overrides.ownerId === undefined ? owner : overrides.ownerId,
      );
    },
    rpc: (name, parameters, signal) => {
      calls.push({ name, parameters, signal });
      return Promise.resolve(
        overrides.rpcResult?.(name, signal) ??
          { data: defaults[name], error: null },
      );
    },
    extractWithGemini: (input) => {
      providerInputs.push(input);
      return Promise.resolve({
        fields: [row],
        usage: { inputTokens: 14, outputTokens: 8 },
      });
    },
  };
  return {
    deps,
    calls,
    tokens,
    providerInputs,
    handler: createNutritionLabelServingHandler(deps),
  };
}

Deno.test("GET returns the authenticated capability with only the eligibility RPC", async () => {
  const { handler, calls, tokens, providerInputs } = fake();
  const result = await handler(capability());
  equal(result.status, 200);
  equal(result.headers.get("cache-control"), "no-store");
  equal(await result.json(), {
    schema_version: 1,
    purpose: "nutrition_label_ocr",
    available: true,
    policy_version: "1",
    max_images: 2,
    max_image_bytes: 2097152,
  });
  equal(tokens, ["test-only"]);
  equal(calls.map(({ name, parameters }) => ({ name, parameters })), [{
    name: eligibleRpc,
    parameters: { p_owner_id: owner },
  }]);
  equal(providerInputs, []);
});

Deno.test("GET denies absent config, invalid session, false or malformed eligibility and RPC failure", async () => {
  equal(
    (await createNutritionLabelServingHandler(null)(capability())).status,
    503,
  );
  const unauth = fake({ ownerId: null });
  equal((await unauth.handler(capability({}))).status, 401);
  equal((await unauth.handler(capability())).status, 401);
  equal(unauth.calls, []);
  const cases: readonly [DbResponse, number][] = [
    [{ data: false, error: null }, 403],
    [{ data: { eligible: true }, error: null }, 503],
    [{ data: true, error: { message: "raw_db_detail" } }, 503],
  ];
  for (const [db, status] of cases) {
    const { handler, calls, providerInputs } = fake({ rpcResult: () => db });
    const result = await handler(capability());
    equal(result.status, status);
    const text = await result.text();
    assert(
      !text.includes('available":true') && !text.includes("raw_db_detail"),
    );
    equal(calls.map(({ name }) => name), [eligibleRpc]);
    equal(providerInputs, []);
  }
});

Deno.test("POST forwards exact owner, attested body and the distinct paid reservation through RPCs", async () => {
  const { handler, calls, providerInputs } = fake();
  const result = await handler(await postRequest());
  equal(result.status, 200);
  const response = await result.json();
  equal(response.fields, [{ ...row, needs_confirmation: true }]);
  equal(calls.map(({ name }) => name), [
    consentRpc,
    integrityRpc,
    reserveRpc,
    consentRpc,
    consentRpc,
    settleRpc,
  ]);
  equal(calls[0].parameters, { p_owner_id: owner, p_policy_version: "1" });
  equal(calls[1].parameters, {
    p_grant_id: grant,
    p_owner_id: owner,
    p_action: "read-nutrition-label",
    p_payload_digest: await integrityPayloadDigest(await requestBody()),
  });
  const protectedRequest = calls[2].parameters;
  equal(protectedRequest.p_request_id, `nutrition-label:${id}`);
  equal(protectedRequest.p_owner_id, owner);
  assert(
    protectedRequest.p_payload_digest !== calls[1].parameters.p_payload_digest,
  );
  equal(calls[5].parameters, {
    ...protectedRequest,
    p_reservation_id: reservationId,
    p_succeeded: true,
    p_response_body: response,
    p_input_tokens: 14,
    p_output_tokens: 8,
    p_cost_usd: null,
  });
  assert(
    calls[1].signal === undefined && calls[2].signal === undefined &&
      calls[5].signal === undefined,
  );
  equal(providerInputs.length, 1);
});

Deno.test("POST denies absent app integrity even when explicitly eligible or quota-positive", async () => {
  for (
    const [error, status] of [[null, 403], [
      { message: "raw_db_error" },
      503,
    ]] as const
  ) {
    const { handler, calls, providerInputs } = fake({
      rpcResult: (name) =>
        name === integrityRpc
          ? { data: false, error }
          : { data: true, error: null },
    });
    const response = await handler(await postRequest());
    equal(response.status, status);
    assert(!(await response.text()).includes("raw_db_error"));
    equal(calls.map(({ name }) => name), [consentRpc, integrityRpc]);
    equal(providerInputs, []);
  }
});

Deno.test("a disconnected POST after persisted reserve is settled as a refund via the exact RPC", async () => {
  const abort = new AbortController();
  const { handler, calls, providerInputs } = fake({
    rpcResult: (name) => {
      if (name !== reserveRpc) return { data: true, error: null };
      abort.abort();
      return {
        data: { state: "reserved", reservation_id: reservationId },
        error: null,
      };
    },
  });
  const result = await handler(await postRequest(abort.signal));
  equal(result.status, 499);
  equal(calls.map(({ name }) => name), [
    consentRpc,
    integrityRpc,
    reserveRpc,
    settleRpc,
  ]);
  equal(calls[3].parameters, {
    ...calls[2].parameters,
    p_reservation_id: reservationId,
    p_succeeded: false,
    p_response_body: null,
    p_input_tokens: null,
    p_output_tokens: null,
    p_cost_usd: null,
  });
  equal(providerInputs, []);
});

const testGeminiEnv: Record<string, string> = {
  BIL_GEMINI_API_KEY: "test-only-gemini-header",
  BIL_GEMINI_VISION_MODEL: "gemini-mock",
  BIL_GEMINI_VISION_ENDPOINT:
    "https://generativelanguage.googleapis.com/v1beta",
};

const geminiJson = (fields: unknown = [row], finishReason = "STOP") =>
  Response.json({
    candidates: [{
      finishReason,
      content: { parts: [{ text: JSON.stringify({ fields }) }] },
    }],
    usageMetadata: { promptTokenCount: 100, candidatesTokenCount: 10 },
  });

Deno.test("Gemini sends only locale and indexed images to the disclosed endpoint and parses completed JSON", async () => {
  const { signal } = new AbortController();
  const input = await requestBody();
  const extractor = createGeminiLabelExtractor(
    (name) => testGeminiEnv[name],
    (url, init) => {
      equal(
        url,
        "https://generativelanguage.googleapis.com/v1beta/models/gemini-mock:generateContent",
      );
      equal(init?.redirect, "error");
      equal(init?.method, "POST");
      assert(init?.signal === signal);
      const headers = new Headers(init?.headers);
      equal(headers.get("x-goog-api-key"), "test-only-gemini-header");
      assert(!headers.has("authorization"));
      const body = JSON.parse(String(init?.body));
      equal(Object.keys(body), ["store", "contents", "generationConfig"]);
      equal(body.store, false);
      const parts = body.contents[0].parts;
      assert(parts[0].text.includes("The app locale is ar."));
      assert(parts[0].text.includes("Never estimate"));
      equal(parts[1], { text: "Label photo image_index: 0" });
      equal(parts[2], { inline_data: { mime_type: "image/png", data: png } });
      equal(parts[3], { text: "Label photo image_index: 1" });
      equal(parts[4], parts[2]);
      const properties =
        body.generationConfig.responseSchema.properties.fields.items.properties;
      equal(Object.keys(properties), [
        "field",
        "raw_text",
        "raw_unit",
        "column",
        "image_index",
      ]);
      equal(body.generationConfig.responseMimeType, "application/json");
      const serialized = JSON.stringify(body);
      for (
        const privateValue of [owner, id, grant, input.images[0].image_sha256]
      ) {
        assert(!serialized.includes(privateValue));
      }
      return Promise.resolve(geminiJson());
    },
  );
  equal(
    await extractor({
      locale: "ar",
      images: [...input.images, ...input.images],
      signal,
    }),
    {
      fields: [row],
      usage: { inputTokens: 100, outputTokens: 10 },
    },
  );
});

Deno.test("missing key, undisclosed recipient and invalid model fail before a Gemini call", async () => {
  const fetcher: typeof fetch = () => {
    throw new Error("unexpected_fetch");
  };
  for (
    const override of [
      { BIL_GEMINI_API_KEY: "" },
      { BIL_GEMINI_VISION_ENDPOINT: "https://example.invalid/v1beta" },
      {
        BIL_GEMINI_VISION_ENDPOINT:
          "https://generativelanguage.googleapis.com/path",
      },
      { BIL_GEMINI_VISION_MODEL: "incorrect/path" },
    ]
  ) {
    const env: Record<string, string | undefined> = {
      ...testGeminiEnv,
      ...override,
    };
    await rejects(() =>
      createGeminiLabelExtractor((name) => env[name], fetcher)
    );
  }
});

Deno.test("Gemini rejects oversize, incomplete, malformed or unsuccessful responses", async () => {
  const request = {
    locale: "ar" as const,
    images: (await requestBody()).images,
    signal: new AbortController().signal,
  };
  let cancelled = false;
  const tooLarge = new Response(
    new ReadableStream<Uint8Array>({
      start(controller) {
        controller.enqueue(new Uint8Array(maxGeminiLabelResponseBytes + 1));
      },
      cancel() {
        cancelled = true;
      },
    }),
    { headers: { "content-type": "application/json" } },
  );
  for (
    const response of [
      tooLarge,
      geminiJson([row], "MAX_TOKENS"),
      geminiJson({ field: row }),
      new Response("internal data", { status: 503 }),
      new Response("invalid json", {
        headers: { "content-type": "application/json" },
      }),
    ]
  ) {
    const extractor = createGeminiLabelExtractor(
      (name) => testGeminiEnv[name],
      () => Promise.resolve(response),
    );
    await rejects(() => extractor(request));
  }
  assert(cancelled);
});

Deno.test("abort while consuming the Gemini stream rejects and cancels the response body", async () => {
  const abort = new AbortController();
  const { promise: started, resolve } = Promise.withResolvers<void>();
  let cancelled = false;
  const response = new Response(
    new ReadableStream<Uint8Array>({
      pull() {
        resolve();
      },
      cancel() {
        cancelled = true;
      },
    }),
    { headers: { "content-type": "application/json" } },
  );
  const extractor = createGeminiLabelExtractor(
    (name) => testGeminiEnv[name],
    () => Promise.resolve(response),
  );
  const images = (await requestBody()).images;
  const read = extractor({ locale: "ar", images, signal: abort.signal });
  const verify = rejects(() => read);
  await started;
  abort.abort();
  await verify;
  assert(cancelled);
});
