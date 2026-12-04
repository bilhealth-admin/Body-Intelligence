import {
  pantryPhotoCacheInput,
  pantryPhotoPurpose,
} from "./providers/pantry_photo.ts";

const equal = (actual: unknown, expected: unknown) => {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(`Unexpected fixture result: ${JSON.stringify(actual)}`);
  }
};

Deno.test("pantry path checks flag and privacy before a scoped Gemini dispatch", async () => {
  const originalServe = Deno.serve;
  const originalGet = Deno.env.get;
  const originalFetch = globalThis.fetch;
  let handler: ((request: Request) => Promise<Response>) | undefined;
  const env = new Map([
    ["SUPABASE_URL", "https://synthetic-project.invalid"],
    ["SUPABASE_ANON_KEY", "synthetic-anon-key"],
    ["SUPABASE_SERVICE_ROLE_KEY", "synthetic-service-key"],
    ["BIL_MEAL_VISION_PROVIDER", "gemini"],
    ["BIL_GEMINI_API_KEY", "synthetic-gemini-key"],
  ]);
  let photosAllowed = false;
  let providerCalls = 0;
  let reservations = 0;
  let authChecks = 0;
  let normalDigest = "";
  let pantryDigest = "";
  let currentPurpose = "";
  const id = "synthetic-photo-request-001";
  const ok = (data: unknown) => Response.json(data);
  try {
    Deno.serve = ((callback: (request: Request) => Promise<Response>) => {
      handler = callback;
      return undefined;
    }) as unknown as typeof Deno.serve;
    Deno.env.get = (name) => env.get(name);
    globalThis.fetch = (async (input, init) => {
      const url = new URL(input instanceof Request ? input.url : input);
      if (url.hostname === "generativelanguage.googleapis.com") {
        providerCalls++;
        const body = JSON.parse(String(init?.body));
        if (currentPurpose === pantryPhotoPurpose) {
          const prompt = body.contents[0].parts[0].text;
          if (
            !prompt.includes("fridge or pantry") ||
            !prompt.includes("Do not report exact quantities")
          ) {
            throw Error("Wrong prompt");
          }
        }
        return ok({
          candidates: [{
            finishReason: "STOP",
            content: {
              parts: [{
                text: JSON.stringify({
                  response_locale: "en",
                  candidates: [
                    {
                      name: "Onion",
                      confidence: .61,
                      evidence: "visible onion",
                      amount: 130,
                    },
                    {
                      name: "onion",
                      confidence: .95,
                      evidence: "visible onion",
                      expiry: "2030-01-01",
                    },
                  ],
                }),
              }],
            },
          }],
          usageMetadata: { costUsd: 0.01 },
        });
      }
      switch (url.pathname) {
        case "/auth/v1/user":
          authChecks++;
          return ok({
            id: "00000000-0000-0000-0000-000000000001",
            is_anonymous: false,
          });
        case "/rest/v1/bil_consent_receipts":
          equal(url.searchParams.get("purpose"), "eq.meal_vision_ai");
          return ok([{ granted: photosAllowed, policy_version: "1" }]);
        case "/rest/v1/rpc/bil_reserve_ai_vision": {
          reservations++;
          const request = JSON.parse(String(init?.body));
          if (currentPurpose === pantryPhotoPurpose) {
            pantryDigest = request.p_image_digest;
          } else {
            normalDigest = request.p_image_digest;
          }
          return ok({ duplicate: false });
        }
        case "/rest/v1/rpc/bil_check_vision_nonfood_throttle":
          return ok({ allowed: true });
        case "/rest/v1/rpc/bil_mark_ai_vision_food":
        case "/rest/v1/rpc/bil_settle_ai_vision":
          return ok(true);
        default:
          throw Error("Unexpected synthetic backend path");
      }
    }) as typeof fetch;
    await import("./index.ts");
    if (!handler) throw new Error("No local handler registered");
    const call = (
      method: string,
      body?: unknown,
      purpose = pantryPhotoPurpose,
    ) => {
      currentPurpose = purpose;
      return handler!(
        new Request(
          "http://local.invalid/analyze-meal" +
            (purpose ? "?purpose=" + purpose : ""),
          {
            method,
            headers: {
              authorization: "Bearer synthetic-user-token",
              "x-idempotency-key": id,
            },
            body: body == null ? undefined : JSON.stringify(body),
          },
        ),
      );
    };
    equal((await call("GET")).status, 503);
    equal(authChecks, 0);
    env.set("BIL_PANTRY_IMAGE_RECOGNITION_ENABLED", "true");
    equal((await call("GET")).status, 403);
    equal([reservations, providerCalls], [0, 0]);
    photosAllowed = true;
    const capability = await call("GET");
    equal(capability.status, 200);
    equal((await capability.json()).purpose, pantryPhotoPurpose);
    equal([reservations, providerCalls], [0, 0]);
    const meal = {
      schema_version: 1,
      requested_locale: "en",
      mime_type: "image/jpeg",
      image_base64: "/9j/AAAA",
    };
    const pantry = {
      ...meal,
      purpose: pantryPhotoPurpose,
      policy_version: "1",
      consent: true,
    };
    equal((await call("POST", { ...pantry, consent: false })).status, 400);
    equal((await call("POST", pantry, "")).status, 400);
    equal([reservations, providerCalls], [0, 0]);
    const response = await call("POST", pantry);
    equal(response.status, 200);
    const data = await response.json();
    equal(data.purpose, pantryPhotoPurpose);
    equal(data.request_id, id);
    equal(data.candidates, [{ name: "onion", confidence: .95 }]);
    equal([reservations, providerCalls], [1, 1]);
    const legacy = await call("POST", meal, "");
    equal(legacy.status, 200);
    equal((await legacy.json()).purpose, undefined);
    if (
      !normalDigest || !pantryDigest || normalDigest === pantryDigest ||
      pantryPhotoCacheInput("same") === "same"
    ) {
      throw Error("Pantry and meal cache inputs must be separate.");
    }
  } finally {
    Deno.serve = originalServe;
    Deno.env.get = originalGet;
    globalThis.fetch = originalFetch;
  }
});
