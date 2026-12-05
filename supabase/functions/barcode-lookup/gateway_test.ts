// Exercise the shipped handler with the same in-process isolation as pantry_photo_test.ts.
const milkGtin = "6251003111017";
const massGtin = "012345678905";
const owner = "00000000-0000-4000-8000-000000000043";
const session = "synthetic-barcode-session";
const service = "synthetic-barcode-service";
const backend = "https://barcode-gateway-test.invalid";

type Handler = (request: Request) => Response | Promise<Response>;
type Nutrient = { name: string; unit: string; amount: number | null };
type Payload = {
  gtin: string;
  name: string;
  provider: string;
  brand?: string;
  serving_unit?: string | null;
  nutrition_basis: string;
  nutrition_basis_contract?: string;
  nutrients: Nutrient[];
  volume_nutrients?: Nutrient[];
};
type CacheRow = { source: string; payload: Payload };

function equal(actual: unknown, expected: unknown) {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(
      `Expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`,
    );
  }
}

function amounts(nutrients: Nutrient[]) {
  return nutrients.slice(0, 4).map(({ unit, amount }) => [unit, amount]);
}

const baladna = {
  code: milkGtin,
  product_type: "food",
  product_name: "baladna milk",
  brands: "Baladna",
  nutrition_data_per: "100ml",
  serving_size: "1 Serving (100 ml)",
  nutriments: {
    "energy-kcal_100g": 60,
    proteins_100g: 2.9,
    carbohydrates_100g: 4,
    fat_100g: 3,
  },
};

const oats = {
  code: massGtin,
  product_type: "food",
  product_name: "Synthetic rolled oats",
  nutrition_data_per: "100g",
  serving_size: "40 g",
  nutriments: {
    "energy-kcal_100g": 380,
    proteins_100g: 13,
    carbohydrates_100g: 67,
    fat_100g: 7,
  },
};

function v76Milk(): CacheRow {
  return {
    source: "open_facts",
    payload: {
      provider: "open_facts",
      gtin: milkGtin,
      name: baladna.product_name,
      brand: baladna.brands,
      serving_unit: "g",
      nutrition_basis: "100g",
      nutrients: [{ name: "Energy", unit: "kcal", amount: 60 }],
    },
  };
}

Deno.test("exact barcode gateway separates mass and volume across legacy cache rows", async (t) => {
  const registration: { handler?: Handler } = {};
  const realServe = Deno.serve;
  const realGet = Deno.env.get;
  const realFetch = globalThis.fetch;
  const testEnv = new Map([
    ["SUPABASE_URL", backend],
    ["SUPABASE_SERVICE_ROLE_KEY", service],
  ]);
  const seen: string[] = [];
  const unexpected: string[] = [];
  const cache = new Map<string, CacheRow>();
  let entitled = true;
  let offStatus = 200;
  let basis = "100ml";
  let usdaEnabled = false;

  function rejectUnexpected(route: string): never {
    unexpected.push(route);
    throw new Error(`Unexpected outbound fixture route: ${route}`);
  }

  try {
    Deno.serve = ((callback: Handler) => {
      registration.handler = callback;
      return undefined;
    }) as unknown as typeof Deno.serve;
    Deno.env.get = (name) => testEnv.get(name);
    globalThis.fetch = async (input, init) => {
      const request = new Request(input, init);
      const url = new URL(request.url);
      if (url.origin === "https://world.openfoodfacts.org") {
        seen.push("OFF");
        equal(request.method, "GET");
        equal(request.headers.get("authorization"), null);
        equal(request.headers.get("apikey"), null);
        equal([...url.searchParams.keys()].sort(), [
          "fields",
          "lc",
          "product_type",
          "tags_lc",
        ]);
        equal(url.searchParams.get("lc"), "ar");
        equal(url.searchParams.get("tags_lc"), "ar");
        equal(
          url.searchParams.get("fields")?.split(",").includes("nutrition_data_per"),
          true,
        );
        const gtin = url.pathname.split("/").at(-1);
        const product = gtin === milkGtin
          ? { ...baladna, nutrition_data_per: basis }
          : gtin === massGtin
          ? oats
          : rejectUnexpected(url.pathname);
        return offStatus === 200
          ? Response.json({ status: 1, product })
          : new Response(null, { status: offStatus });
      }

      if (url.origin === "https://api.nal.usda.gov" && usdaEnabled) {
        seen.push("USDA");
        equal(url.pathname, "/fdc/v1/foods/search");
        equal(request.headers.get("authorization"), null);
        equal(await request.json(), {
          query: massGtin,
          dataType: ["Branded"],
          pageSize: 10,
        });
        return Response.json({
          foods: [
            { gtinUpc: milkGtin, description: "Nonmatching result" },
            {
              gtinUpc: massGtin,
              description: "Synthetic USDA exact match",
              fdcId: 123,
              servingSize: 40,
              servingSizeUnit: "g",
              foodNutrients: [
                { nutrientName: "Energy", unitName: "KCAL", value: 380 },
              ],
            },
          ],
        });
      }

      if (url.origin !== backend) rejectUnexpected(url.origin);
      if (url.pathname === "/auth/v1/user") {
        seen.push("auth");
        return request.headers.get("authorization") === `Bearer ${session}`
          ? Response.json({ id: owner, aud: "authenticated" })
          : Response.json({ message: "synthetic invalid session" }, { status: 401 });
      }
      if (request.method !== "POST") rejectUnexpected(url.pathname);
      const params = await request.json();
      switch (url.pathname) {
        case "/rest/v1/rpc/bil_has_premium_barcode_access":
          seen.push("entitlement");
          equal(params, { p_owner_id: owner });
          return Response.json(entitled);
        case "/rest/v1/rpc/bil_get_cached_barcode":
          seen.push("cache-read");
          equal(Object.keys(params), ["p_gtin"]);
          return Response.json(cache.get(params.p_gtin) ?? null);
        case "/rest/v1/rpc/bil_put_cached_barcode":
          seen.push("cache-write");
          equal(Object.keys(params).sort(), [
            "p_gtin",
            "p_payload",
            "p_source",
            "p_ttl_days",
          ]);
          equal(params.p_ttl_days, 30);
          equal(params.p_payload.gtin, params.p_gtin);
          equal(params.p_payload.provider, params.p_source);
          cache.set(params.p_gtin, {
            source: params.p_source,
            payload: params.p_payload,
          });
          return Response.json(null);
        default:
          rejectUnexpected(url.pathname);
      }
    };

    await import("./index.ts");
    const registeredHandler = registration.handler;
    if (!registeredHandler) throw new Error("Expected the exact handler to register");
    const call = async (gtin = milkGtin, token = session) => {
      seen.length = 0;
      const response = await registeredHandler(
        new Request(`${backend}/functions/v1/barcode-lookup`, {
          method: "POST",
          headers: { authorization: `Bearer ${token}` },
          body: JSON.stringify({ gtin, locale: "ar-JO" }),
        }),
      );
      return { status: response.status, body: await response.json() };
    };
    const miss = ["auth", "entitlement", "cache-read", "OFF", "cache-write"];
    const hit = ["auth", "entitlement", "cache-read"];

    function assertMilkVolume(payload: Payload) {
      equal([payload.gtin, payload.brand], [milkGtin, "Baladna"]);
      equal(payload.nutrition_basis_contract, "bil-off-basis-v1");
      equal(payload.nutrition_basis, "100ml");
      equal(amounts(payload.volume_nutrients ?? []), [
        ["kcal", 60],
        ["g", 2.9],
        ["g", 4],
        ["g", 3],
      ]);
      // Android 43 materializes mass only when legacy nutrients supplies energy.
      // It can identify this product; iOS 50 and 856e have the separate volume vector.
      equal(payload.nutrients, []);
    }

    await t.step("auth and entitlement precede shared cache or providers", async () => {
      equal((await call(milkGtin, "synthetic-invalid")).status, 401);
      equal(seen, ["auth"]);
      equal((await call("6251003111018")).status, 400);
      equal(seen, ["auth"]);
      entitled = false;
      try {
        equal((await call()).status, 403);
        equal(seen, ["auth", "entitlement"]);
      } finally {
        entitled = true;
      }
    });

    await t.step("cold Baladna response preserves exact 100 mL and 43-safe fallback", async () => {
      const result = await call();
      equal([result.status, result.body.cache_hit], [200, false]);
      equal(seen, miss);
      assertMilkVolume(result.body.payload);
      equal(cache.get(milkGtin)?.payload, result.body.payload);
    });

    await t.step("warm v76 row refreshes once and corrected warm cache is safe", async () => {
      cache.set(milkGtin, v76Milk());
      const refreshed = await call();
      equal([refreshed.status, refreshed.body.cache_hit], [200, false]);
      equal(seen, miss);
      assertMilkVolume(refreshed.body.payload);
      const warm = await call();
      equal([warm.status, warm.body.cache_hit], [200, true]);
      equal(seen, hit);
      assertMilkVolume(warm.body.payload);
    });

    await t.step("stale v76 row stays unserved when provider is unavailable", async () => {
      cache.set(milkGtin, v76Milk());
      offStatus = 503;
      try {
        const failed = await call();
        equal([failed.status, failed.body.error], [503, "barcode_providers_unavailable"]);
        equal(seen, ["auth", "entitlement", "cache-read", "OFF"]);
        equal(cache.get(milkGtin), v76Milk());
      } finally {
        offStatus = 200;
        cache.delete(milkGtin);
      }
    });

    await t.step("genuine mass still feeds Android 43 and modern clients", async () => {
      const mass = await call(massGtin);
      equal(mass.status, 200);
      equal(seen, miss);
      const payload: Payload = mass.body.payload;
      equal([payload.nutrition_basis, payload.serving_unit], ["100g", "g"]);
      equal(payload.nutrition_basis_contract, "bil-off-basis-v1");
      equal(payload.volume_nutrients, []);
      equal(amounts(payload.nutrients), [
        ["kcal", 380],
        ["g", 13],
        ["g", 67],
        ["g", 7],
      ]);
    });

    await t.step("ambiguous basis keeps identification and no invented nutrients", async () => {
      basis = "serving";
      const unknown = await call();
      equal(unknown.status, 200);
      equal(seen, miss);
      const payload: Payload = unknown.body.payload;
      equal(payload.brand, "Baladna");
      equal(payload.nutrition_basis, "unknown");
      equal(payload.nutrition_basis_contract, "bil-off-basis-v1");
      equal(payload.nutrients, []);
      equal(payload.volume_nutrients, []);
    });

    await t.step("provider miss retains existing exact-GTIN USDA fallback", async () => {
      cache.delete(massGtin);
      offStatus = 404;
      usdaEnabled = true;
      testEnv.set("BIL_USDA_API_KEY", "synthetic-usda-key");
      const usda = await call(massGtin);
      equal(usda.status, 200);
      equal(seen, ["auth", "entitlement", "cache-read", "OFF", "USDA", "cache-write"]);
      equal(usda.body.source, "usda");
      equal(usda.body.payload.name, "Synthetic USDA exact match");
      equal(usda.body.payload.nutrition_basis, "provider");
      equal(usda.body.payload.nutrients[0].amount, 380);
      equal(usda.body.payload.volume_nutrients, undefined);
    });
    equal(unexpected, []);
  } finally {
    Deno.serve = realServe;
    Deno.env.get = realGet;
    globalThis.fetch = realFetch;
  }
});
