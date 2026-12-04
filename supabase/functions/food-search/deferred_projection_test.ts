import { type FoodSearchRuntime, handleFoodSearchRequest } from "./index.ts";

function equal(actual: unknown, expected: unknown, description: string) {
  if (actual !== expected) {
    throw new Error(description + ": expected " + expected + ", got " + actual);
  }
}

function request(body: Record<string, unknown>) {
  return new Request("https://isolated.invalid/food-search", {
    method: "POST",
    headers: { authorization: "Bearer synthetic-member" },
    body: JSON.stringify(body),
  });
}

function testRuntime(
  fetcher: typeof fetch,
  overrides: Partial<FoodSearchRuntime> = {},
): FoodSearchRuntime {
  return {
    authorize: async () => ({
      ok: true,
      ownerId: "synthetic-member",
      consumeQuota: async () => "allowed",
    }),
    apiKey: () => "synthetic-fdc-key",
    fetch: fetcher,
    ...overrides,
  };
}

const foodSearchResult = {
  fdcId: 173944,
  dataType: "SR Legacy",
  description: "Bananas, raw",
  ingredients: "banana",
  servingSize: 118,
  servingSizeUnit: "g",
  foodNutrients: [{ nutrientName: "Energy", unitName: "KCAL", value: 89 }],
};

const fullDetails = {
  ...foodSearchResult,
  foodNutrients: [
    { nutrient: { name: "Energy", unitName: "KCAL" }, amount: 89 },
    { nutrient: { name: "Total lipid (fat)", unitName: "G" }, amount: 0 },
    { name: "Protein", unitName: "G", amount: 1.09 },
    { nutrient: { name: "Fiber, total dietary", unitName: "G" }, amount: -1 },
    { nutrient: { id: 1003 }, amount: 2 },
    { nutrient: { name: "Sodium, Na", unitName: "MG" }, amount: null },
  ],
  labelNutrients: { calories: { value: 210 } },
};

Deno.test("compact result is opt-in, localized and cache-separated from the legacy result", async () => {
  let calls = 0;
  const runtime = testRuntime((input, init) => {
    calls++;
    equal(
      new URL(String(input)).pathname,
      "/fdc/v1/foods/search",
      "USDA endpoint",
    );
    equal(init?.method, "POST", "USDA search method");
    return Promise.resolve(
      Response.json({ foods: [foodSearchResult] }),
    );
  }, {
    localizeFoodNames: async () => new Map([["Bananas, raw", "موز نيئ"]]),
  });
  const base = { query: "banana", locale: "ar", search_hint: "banana" };
  const full = await handleFoodSearchRequest(request(base), runtime);
  const legacy = await full.json();
  equal(full.status, 200, "legacy status");
  equal("mode" in legacy, false, "legacy envelope");
  equal(legacy.foods[0].fdc_id, 173944, "legacy identity representation");
  equal(legacy.foods[0].nutrients[0].amount, 89, "legacy nutrient");
  equal(legacy.foods[0].ingredients, "banana", "legacy ingredients");
  equal(legacy.foods[0].serving_size, 118, "legacy serving metadata");
  const previewRequest = { ...base, mode: "preview" };
  const compact = await handleFoodSearchRequest(
    request(previewRequest),
    runtime,
  );
  const preview = await compact.json();
  equal(compact.status, 200, "preview status");
  equal(preview.mode, "preview", "explicit response mode");
  equal(preview.status, "found", "found");
  equal(preview.source, "usda", "source");
  const [row] = preview.foods;
  equal(row.fdc_id, "173944", "stable preview identity");
  equal(row.provider, "usda", "preview provider");
  equal(row.name, "Bananas, raw", "canonical label");
  equal(row.localized_name, "موز نيئ", "localized display label");
  equal(row.localized_locale, "ar", "localized display locale");
  equal(
    Object.keys(row).sort().join(","),
    "brand,data_type,fdc_id,gtin,localized_locale,localized_name,name,provider",
    "complete compact projection",
  );
  const cached = await handleFoodSearchRequest(
    request(previewRequest),
    runtime,
  );
  equal(await cached.text(), JSON.stringify(preview), "warm preview body");
  equal(calls, 2, "legacy and preview use distinct caches");
});

Deno.test("details use a single fixed GET, preserve the identity and normalize source nutrients without label values", async () => {
  let calls = 0;
  const runtime = testRuntime((input, init) => {
    calls++;
    const url = new URL(String(input));
    equal(url.origin, "https://api.nal.usda.gov", "fixed upstream origin");
    equal(url.pathname, "/fdc/v1/food/173944", "exact selected identity");
    equal(url.searchParams.get("format"), "full", "full USDA record");
    equal(
      url.searchParams.get("api_key"),
      "synthetic-fdc-key",
      "server-only key",
    );
    equal(init?.method, "GET", "details method");
    equal(init?.body, undefined, "no USDA search payload");
    equal(init?.redirect, "error", "do not redirect provider credentials");
    equal(init?.signal?.aborted, false, "bounded provider request");
    return Promise.resolve(Response.json(fullDetails));
  }, {
    translate: async () => {
      throw new Error("exact lookup must not translate a query");
    },
  });
  const response = await handleFoodSearchRequest(
    request({
      mode: "details",
      fdc_id: "173944",
      locale: "en",
      query: "different food",
    }),
    runtime,
  );
  equal(response.status, 200, "exact detail status");
  const body = await response.json();
  equal(body.mode, "details", "mode");
  equal(body.status, "found", "found");
  equal(body.source, "usda", "source");
  equal(body.locale, "en", "locale");
  equal("foods" in body, false, "one selected food");
  equal(body.food.fdc_id, "173944", "exact response ID");
  equal(body.food.serving_size, 118, "label serving metadata");
  equal(body.food.ingredients, "banana", "selected details ingredients");
  equal(
    body.food.nutrients.length,
    3,
    "only complete nonnegative nutrient records",
  );
  equal(
    JSON.stringify(body.food.nutrients[0]),
    '{"name":"Energy","unit":"KCAL","amount":89}',
    "per-100 g upstream energy",
  );
  equal(body.food.nutrients[1].amount, 0, "actual zero preserved");
  equal(
    body.food.nutrients[2].amount,
    1.09,
    "flat nutrient metadata preserved",
  );
  equal(
    "labelNutrients" in body.food,
    false,
    "label fields are not nutrient evidence",
  );
  equal(calls, 1, "exact detail reached only one upstream endpoint");
});

Deno.test("details deny authentication and quota failures before any cache or provider work", async () => {
  let auth = false, quota = false, calls = 0;
  const runtime = testRuntime(() => {
    calls++;
    return Promise.resolve(Response.json(fullDetails));
  }, {
    authorize: async () =>
      auth
        ? {
          ok: true,
          ownerId: "synthetic-member",
          consumeQuota: async () => quota ? "allowed" : "rate_limited",
        }
        : { ok: false, error: "invalid_session", status: 401 },
  });
  const detail = () => request({ mode: "details", fdc_id: "173944" });
  equal(
    (await handleFoodSearchRequest(detail(), runtime)).status,
    401,
    "unauthorized",
  );
  auth = true;
  equal(
    (await handleFoodSearchRequest(detail(), runtime)).status,
    429,
    "cold quota",
  );
  equal(calls, 0, "no cold denied provider request");
  quota = true;
  equal(
    (await handleFoodSearchRequest(detail(), runtime)).status,
    200,
    "allowed",
  );
  quota = false;
  equal(
    (await handleFoodSearchRequest(detail(), runtime)).status,
    429,
    "warm quota",
  );
  auth = false;
  equal(
    (await handleFoodSearchRequest(detail(), runtime)).status,
    401,
    "warm auth",
  );
  equal(calls, 1, "warm denied responses never reuse results");
});

Deno.test("validated positive decimal identity cannot change the upstream path", async () => {
  let queries = 0, quotas = 0;
  const runtime = testRuntime(() => {
    queries++;
    return Promise.resolve(Response.json(fullDetails));
  }, {
    authorize: async () => ({
      ok: true,
      ownerId: "synthetic-member",
      consumeQuota: async () => {
        quotas++;
        return "allowed";
      },
    }),
  });
  for (
    const invalid of [
      null,
      {},
      0,
      -7,
      1.5,
      true,
      "001",
      "1e4",
      "../foods/search",
      "173944?format=full",
      "9007199254740993",
    ]
  ) {
    const response = await handleFoodSearchRequest(
      request({ mode: "details", fdc_id: invalid }),
      runtime,
    );
    equal(response.status, 400, "invalid detail ID");
    equal((await response.json()).error, "invalid_fdc_id", "stable invalid ID");
  }
  equal(queries, 0, "no provider calls on invalid details");
  equal(quotas, 0, "invalid detail requests do not consume quota");
  equal(
    (await handleFoodSearchRequest(
      request({ mode: "details", fdc_id: 173944 }),
      runtime,
    )).status,
    200,
    "safe integer input remains accepted",
  );
});

Deno.test("details memo partitions owner, FDC identity and language and preserves negative result shape", async () => {
  let owner = "member-a", providerCalls = 0, quotaCalls = 0;
  const runtime = testRuntime((input) => {
    providerCalls++;
    const id = new URL(String(input)).pathname.split("/").pop();
    return Promise.resolve(
      id === "9999999"
        ? new Response("not found", { status: 404 })
        : Response.json({ ...fullDetails, fdcId: Number(id) }),
    );
  }, {
    authorize: async () => ({
      ok: true,
      ownerId: owner,
      consumeQuota: async () => {
        quotaCalls++;
        return "allowed";
      },
    }),
  });
  const get = (id: string, locale = "en") =>
    handleFoodSearchRequest(
      request({ mode: "details", fdc_id: id, locale }),
      runtime,
    );
  const first = await get("173944");
  const again = await get("173944");
  equal(first.status, 200, "cold response");
  equal(await first.text(), await again.text(), "warm response");
  equal(
    providerCalls,
    1,
    "one provider lookup for the same member and identity",
  );
  const adapted = await get("173944", "ar");
  equal((await adapted.json()).locale, "ar", "locale cache key");
  const otherIdentity = await get("2");
  equal((await otherIdentity.json()).food.fdc_id, "2", "identity cache key");
  owner = "member-b";
  await get("173944");
  equal(providerCalls, 4, "second owner does not reuse first owner's result");
  const missing = await get("9999999");
  equal(missing.status, 404, "unresolved lookup");
  equal(
    await missing.text(),
    '{"mode":"details","source":"usda","locale":"en","status":"unresolved","food":null}',
    "unresolved detail envelope",
  );
  equal((await get("9999999")).status, 404, "warm negative status");
  equal(providerCalls, 5, "negative lookup cached");
  equal(quotaCalls, 7, "each warm and cold valid request consumes quota");
});

Deno.test("misidentified or malformed provider details fail closed and are not memoized", async () => {
  const responses = [
    { ...fullDetails, fdcId: 2 },
    { ...fullDetails, description: [] },
    {
      ...fullDetails,
      foodNutrients: [{ nutrient: { id: 1008 }, amount: 100 }],
    },
    fullDetails,
  ];
  let calls = 0;
  const runtime = testRuntime(() =>
    Promise.resolve(Response.json(responses[calls++]))
  );
  const get = () =>
    handleFoodSearchRequest(
      request({ mode: "details", fdc_id: "173944" }),
      runtime,
    );
  for (let i = 0; i < 3; i++) {
    const response = await get();
    equal(response.status, 503, "malformed provider selection");
    equal(
      (await response.json()).error,
      "food_provider_unavailable",
      "redacted details failure",
    );
  }
  equal((await get()).status, 200, "corrected provider response");
  equal(calls, 4, "provider failures were not reused");
});
