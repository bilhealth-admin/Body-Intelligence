import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  detailsMemoKey,
  FoodSearchMemo,
  searchMemoKey,
} from "./search_memo.ts";
import { decodeTranslatedText } from "./translation_text.ts";

const maxRequestBytes = 4096;
const minuteQuota = 10;
const hourlyQuota = 60;

const json = (body: unknown, status = 200) =>
  new Response(
    JSON.stringify(body),
    { status, headers: { "content-type": "application/json" } },
  );
const env = (name: string) => Deno.env.get(name)?.trim() ?? "";
const firstEnv = (...names: string[]) => {
  for (const name of names) {
    const value = env(name);
    if (value) return value;
  }
  return "";
};
const text = (value: unknown) => String(value ?? "").trim();
const finite = (value: unknown) => {
  if (typeof value === "boolean" || value == null) return null;
  if (typeof value !== "number" && typeof value !== "string") return null;
  if (typeof value === "string" && value.trim().length === 0) return null;
  const parsed = typeof value === "number" ? value : Number(value.trim());
  return Number.isFinite(parsed) ? parsed : null;
};
const isSafeSearchHint = (value: string) =>
  /^[A-Za-z0-9][A-Za-z0-9 ,.'"&()\/-]{1,119}$/.test(value);
const reviewedSearchHints = new Map<string, string>([
  ["بطيخ", "watermelon"],
]);

const reviewedHintForQuery = (value: string) => {
  const words = value.toLowerCase().split(/\s+/).filter(Boolean);
  for (const word of words) {
    const hint = reviewedSearchHints.get(word);
    if (hint) return hint;
  }
  return "";
};

type QuotaResult = "allowed" | "rate_limited" | "unavailable";

type AccessResult =
  | { ok: true; consumeQuota: () => Promise<QuotaResult>; ownerId?: string }
  | {
    ok: false;
    error: "invalid_session" | "server_not_configured";
    status: 401 | 503;
  };

type TranslationFunction = (
  value: string,
  sourceLocale: string,
  targetLocale: string,
) => Promise<string | null>;

type FoodNameLocalizationFunction = (
  values: string[],
  targetLocale: string,
) => Promise<Map<string, string>>;

export interface FoodSearchRuntime {
  authorize(request: Request): Promise<AccessResult>;
  apiKey(): string;
  fetch: typeof fetch;
  translate?: TranslationFunction;
  localizeFoodNames?: FoodNameLocalizationFunction;
  observe?: (stage: string, milliseconds: number) => void;
}

const searchMemos = new WeakMap<FoodSearchRuntime, FoodSearchMemo>();

type BoundedJsonResult =
  | { status: "ok"; value: Record<string, unknown> }
  | { status: "invalid" }
  | { status: "too_large" };

async function readBoundedJsonObject(
  request: Request,
): Promise<BoundedJsonResult> {
  if (request.body == null) return { status: "invalid" };
  const reader = request.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.byteLength;
    if (total > maxRequestBytes) {
      await reader.cancel("request_too_large").catch(() => undefined);
      return { status: "too_large" };
    }
    chunks.push(value);
  }

  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  try {
    const decoded = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
    const value = JSON.parse(decoded) as unknown;
    if (value == null || typeof value !== "object" || Array.isArray(value)) {
      return { status: "invalid" };
    }
    return { status: "ok", value: value as Record<string, unknown> };
  } catch {
    return { status: "invalid" };
  }
}

async function productionAuthorize(request: Request): Promise<AccessResult> {
  const url = env("SUPABASE_URL");
  const anon = env("SUPABASE_ANON_KEY");
  if (!url || !anon) {
    return { ok: false, error: "server_not_configured", status: 503 };
  }
  const authorization = request.headers.get("authorization") ?? "";
  const token = authorization.replace(/^Bearer\s+/i, "").trim();
  if (!token) return { ok: false, error: "invalid_session", status: 401 };

  // Pass the token explicitly to GoTrue as well as keeping it on the client
  // headers. This removes any dependency on header propagation inside the
  // Edge runtime and keeps the same member identity for auth and RPC calls.
  const auth = createClient(url, anon, {
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data, error } = await auth.auth.getUser(token);
  if (error || !data.user) {
    return { ok: false, error: "invalid_session", status: 401 };
  }

  const consume = async (
    action: string,
    limit: number,
    windowSeconds: number,
  ): Promise<QuotaResult> => {
    const { error: quotaError } = await auth.rpc("bil_consume_rate_limit", {
      p_action: action,
      p_limit: limit,
      p_window_seconds: windowSeconds,
    });
    if (quotaError == null) return "allowed";
    return quotaError.message?.toLowerCase().includes("rate limit exceeded")
      ? "rate_limited"
      : "unavailable";
  };

  return {
    ok: true,
    ownerId: data.user.id,
    consumeQuota: async () => {
      const perMinute = await consume("food_search_minute", minuteQuota, 60);
      if (perMinute !== "allowed") return perMinute;
      return consume("food_search_hour", hourlyQuota, 3600);
    },
  };
}

const productionRuntime: FoodSearchRuntime = {
  authorize: productionAuthorize,
  // Keep the canonical BIL names while accepting the shorter names already
  // used by the deployed project. Secret values never leave the Edge
  // Function, and this prevents a naming-only configuration outage.
  apiKey: () => firstEnv("BIL_USDA_API_KEY", "USDA"),
  fetch,
  translate: (value, sourceLocale, targetLocale) =>
    translateWithGoogle(
      value,
      sourceLocale,
      targetLocale,
      fetch,
    ),
  localizeFoodNames: (values, targetLocale) =>
    localizeFoodNamesWithCache(values, targetLocale, fetch),
  observe: (stage, milliseconds) =>
    console.info(JSON.stringify({
      stage,
      milliseconds: Math.round(milliseconds),
    })),
};

const supportedLocales = new Set([
  "ar",
  "en",
  "fr",
  "es",
  "tr",
  "de",
  "it",
  "pt-BR",
  "pt-PT",
  "ur",
  "fa",
  "hi",
  "id",
  "ms",
  "ja",
  "ko",
  "zh-Hans",
  "zh-Hant",
  "ru",
  "bn",
  "vi",
  "th",
  "pl",
  "nl",
  "uk",
]);

const canonicalLocale = (raw: string) => {
  const normalized = raw.trim().replaceAll("_", "-").toLowerCase();
  if (normalized === "pt-br") return "pt-BR";
  if (normalized === "pt-pt") return "pt-PT";
  if (normalized === "zh-hans" || normalized === "zh-cn") return "zh-Hans";
  if (
    normalized === "zh-hant" || normalized === "zh-tw" || normalized === "zh-hk"
  ) {
    return "zh-Hant";
  }
  const base = normalized.split("-")[0];
  return supportedLocales.has(base) ? base : "en";
};

const providerLocale = (locale: string) => {
  if (locale === "pt-BR" || locale === "pt-PT") return "pt";
  if (locale === "zh-Hans") return "zh-CN";
  if (locale === "zh-Hant") return "zh-TW";
  return locale;
};

const cacheLocale = (locale: string) =>
  locale === "pt-BR" || locale === "pt-PT" ? "pt" : locale;

function object(value: unknown): Record<string, unknown> | null {
  return value != null && typeof value === "object" && !Array.isArray(value)
    ? value as Record<string, unknown>
    : null;
}

function canonicalFdcId(value: unknown): string | null {
  if (typeof value === "number") {
    return Number.isSafeInteger(value) && value > 0 ? String(value) : null;
  }
  if (typeof value !== "string" || !/^[1-9][0-9]{0,15}$/.test(value)) {
    return null;
  }
  return Number.isSafeInteger(Number(value)) ? value : null;
}

function usdaIdentity(food: Record<string, unknown>) {
  return {
    provider: "usda",
    fdc_id: food.fdcId ?? null,
    data_type: text(food.dataType),
    name: text(food.description),
    brand: text(food.brandOwner ?? food.brandName),
    gtin: text(food.gtinUpc).replace(/\D/g, "") || null,
  };
}

function normalizedUsdaPreview(value: unknown) {
  const food = object(value);
  if (food == null || typeof food.description !== "string") return null;
  const fdcId = canonicalFdcId(food.fdcId);
  if (fdcId == null || food.description.trim().length === 0) return null;
  return { ...usdaIdentity(food), fdc_id: fdcId };
}

function normalizedUsda(food: Record<string, unknown>) {
  const nutrients = Array.isArray(food.foodNutrients) ? food.foodNutrients : [];
  const { gtin, ...identity } = usdaIdentity(food);
  return {
    ...identity,
    ingredients: text(food.ingredients),
    gtin,
    serving_size: finite(food.servingSize),
    serving_unit: text(food.servingSizeUnit) || null,
    nutrients: nutrients.slice(0, 60).map((raw) => {
      const row = raw as Record<string, unknown>;
      return {
        name: text(row.nutrientName),
        unit: text(row.unitName),
        amount: finite(row.value),
      };
    }),
  };
}

/// Translates only the user's search phrase. USDA remains the nutrition
/// authority and its stored food name is never replaced by an unreviewed
/// translation. This keeps the search multilingual without pretending that a
/// machine translation is a canonical food identity.
export async function translateWithGoogle(
  value: string,
  sourceLocale: string,
  targetLocale: string,
  fetcher: typeof fetch,
): Promise<string | null> {
  const key = firstEnv("BIL_TRANSLATION_API_KEY", "Translation");
  if (!key || !value.trim() || sourceLocale === targetLocale) return null;

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 2500);
  try {
    const response = await fetcher(
      "https://translation.googleapis.com/language/translate/v2",
      {
        method: "POST",
        signal: controller.signal,
        redirect: "error",
        headers: { "content-type": "application/json", "x-goog-api-key": key },
        body: JSON.stringify({
          q: [value],
          source: sourceLocale,
          target: targetLocale,
          format: "text",
        }),
      },
    );
    if (!response.ok) return null;
    const root = await response.json() as Record<string, unknown>;
    const data = root.data;
    if (data == null || typeof data !== "object" || Array.isArray(data)) {
      return null;
    }
    const translations = (data as Record<string, unknown>).translations;
    if (!Array.isArray(translations) || translations.length === 0) return null;
    const first = translations[0];
    if (first == null || typeof first !== "object" || Array.isArray(first)) {
      return null;
    }
    const translated = text(
      (first as Record<string, unknown>).translatedText,
    );
    return translated.length >= 2 && translated.length <= 120
      ? translated
      : null;
  } catch {
    // Search must still be able to use the reviewed offline aliases or the
    // original query when the optional translation provider is unavailable.
    return null;
  } finally {
    clearTimeout(timer);
  }
}

const secretApiKey = () => {
  const modern = env("SUPABASE_SECRET_KEYS");
  if (modern) {
    try {
      const parsed = JSON.parse(modern) as Record<string, unknown>;
      const selected = text(parsed.default);
      if (selected) return selected;
    } catch {
      // Fall through to the legacy key while the project completes the 2026
      // key migration. This value never leaves the Edge Function.
    }
  }
  return env("SUPABASE_SERVICE_ROLE_KEY");
};

export async function translateManyWithGoogle(
  values: string[],
  targetLocale: string,
  fetcher: typeof fetch,
): Promise<Map<string, string>> {
  const unique = [
    ...new Set(values.map((value) => value.trim()).filter(Boolean)),
  ];
  const result = new Map<string, string>();
  if (unique.length === 0 || targetLocale === "en") return result;
  const key = firstEnv("BIL_TRANSLATION_API_KEY", "Translation");
  if (!key) return result;

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 3500);
  try {
    const response = await fetcher(
      "https://translation.googleapis.com/language/translate/v2",
      {
        method: "POST",
        signal: controller.signal,
        redirect: "error",
        headers: { "content-type": "application/json", "x-goog-api-key": key },
        body: JSON.stringify({
          q: unique,
          source: "en",
          target: providerLocale(targetLocale),
          format: "text",
        }),
      },
    );
    if (!response.ok) return result;
    const root = await response.json() as Record<string, unknown>;
    const data = root.data;
    if (data == null || typeof data !== "object" || Array.isArray(data)) {
      return result;
    }
    const translations = (data as Record<string, unknown>).translations;
    if (!Array.isArray(translations) || translations.length !== unique.length) {
      return result;
    }
    translations.forEach((raw, index) => {
      if (raw == null || typeof raw !== "object" || Array.isArray(raw)) return;
      const translated = decodeTranslatedText(
        text((raw as Record<string, unknown>).translatedText),
      ).trim();
      if (translated.length < 2 || translated.length > 240) return;
      result.set(unique[index], translated);
    });
    return result;
  } catch {
    return result;
  } finally {
    clearTimeout(timer);
  }
}

async function localizeFoodNamesWithCache(
  values: string[],
  targetLocale: string,
  fetcher: typeof fetch,
): Promise<Map<string, string>> {
  const unique = [
    ...new Set(values.map((value) => value.trim()).filter(Boolean)),
  ];
  const result = new Map<string, string>();
  if (unique.length === 0 || targetLocale === "en") return result;

  const url = env("SUPABASE_URL");
  const secret = secretApiKey();
  const locale = cacheLocale(targetLocale);
  const admin = url && secret
    ? createClient(url, secret, {
      auth: { persistSession: false, autoRefreshToken: false },
    })
    : null;

  if (admin != null) {
    try {
      const { data } = await admin
        .from("bil_food_translation_cache")
        .select("source_text,translated_text")
        .eq("source_locale", "en")
        .eq("target_locale", locale)
        .in("source_text", unique);
      for (const row of data ?? []) {
        const source = text(row.source_text);
        const translated = text(row.translated_text);
        if (source && translated) result.set(source, translated);
      }
    } catch {
      // Cache failure must never turn a valid nutrition search into an outage.
    }
  }

  const missing = unique.filter((value) => !result.has(value));
  if (missing.length === 0) return result;
  const translated = await translateManyWithGoogle(
    missing,
    targetLocale,
    fetcher,
  );
  for (const [source, localized] of translated) result.set(source, localized);

  if (admin != null && translated.size > 0) {
    try {
      await admin.from("bil_food_translation_cache").upsert(
        [...translated].map(([source, localized]) => ({
          source_locale: "en",
          target_locale: locale,
          source_text: source,
          translated_text: localized,
          provider: "google-translate-v2-display-only",
          updated_at: new Date().toISOString(),
        })),
        { onConflict: "source_locale,target_locale,source_text" },
      );
    } catch {
      // The display label is still safe for this response; only persistence
      // failed. The canonical USDA identity remains unchanged.
    }
  }
  return result;
}

async function localizeFoods<T extends { name: string }>(
  foods: T[],
  locale: string,
  runtime: FoodSearchRuntime,
) {
  const started = performance.now();
  const names = locale === "en" || foods.length === 0
    ? new Map<string, string>()
    : await runtime.localizeFoodNames?.(
      foods.map((food) => food.name),
      locale,
    ) ?? new Map<string, string>();
  runtime.observe?.("localize", performance.now() - started);
  return foods.map((food) => ({
    ...food,
    localized_name: names.get(food.name) ?? null,
    localized_locale: names.has(food.name) ? locale : null,
  }));
}

function normalizedUsdaDetails(value: unknown, fdcId: string) {
  const identity = normalizedUsdaPreview(value);
  const food = object(value);
  if (
    identity == null || identity.fdc_id !== fdcId ||
    food == null || !Array.isArray(food.foodNutrients)
  ) {
    return null;
  }

  const nutrients = [];
  for (const value of food.foodNutrients) {
    const row = object(value);
    if (row == null) continue;
    const nutrient = object(row.nutrient);
    const name = nutrient?.name ?? row.name ?? row.nutrientName;
    const unit = nutrient?.unitName ?? row.unitName ?? row.unit;
    const amount = finite(row.amount ?? row.value);
    if (
      typeof name !== "string" || name.trim().length === 0 ||
      typeof unit !== "string" || unit.trim().length === 0 ||
      amount == null || amount < 0
    ) continue;
    nutrients.push({ name: name.trim(), unit: unit.trim(), amount });
  }
  if (nutrients.length === 0) return null;

  return {
    ...identity,
    data_type: text(food.dataType ?? food.datatype),
    ingredients: text(food.ingredients),
    serving_size: finite(food.servingSize),
    serving_unit: text(food.servingSizeUnit) || null,
    // FDC foodNutrients use a 100 g basis. Label serving metadata is separate.
    nutrients,
  };
}

export async function handleFoodSearchRequest(
  request: Request,
  runtime: FoodSearchRuntime = productionRuntime,
) {
  const started = performance.now();
  if (request.method !== "POST") {
    return json({ error: "method_not_allowed" }, 405);
  }
  const declaredLength = Number(request.headers.get("content-length") ?? 0);
  if (declaredLength > maxRequestBytes) {
    return json({ error: "request_too_large" }, 413);
  }

  const access = await runtime.authorize(request);
  runtime.observe?.("authorize", performance.now() - started);
  if (!access.ok) return json({ error: access.error }, access.status);
  const usdaKey = runtime.apiKey().trim();
  if (!usdaKey) return json({ error: "server_not_configured" }, 503);

  const boundedBody = await readBoundedJsonObject(request);
  if (boundedBody.status === "too_large") {
    return json({ error: "request_too_large" }, 413);
  }
  if (boundedBody.status !== "ok") {
    return json({ error: "invalid_request" }, 400);
  }
  const body = boundedBody.value;
  const details = body.mode === "details";
  const preview = body.mode === "preview";
  const fdcId = details ? canonicalFdcId(body.fdc_id) : null;
  const query = details ? "" : text(body.query).replace(/\s+/g, " ");
  if (details && fdcId == null) return json({ error: "invalid_fdc_id" }, 400);
  if (!details && (query.length < 2 || query.length > 120)) {
    return json({ error: "invalid_query" }, 400);
  }
  const locale = canonicalLocale(text(body.locale));

  const quotaStarted = performance.now();
  const quota = await access.consumeQuota();
  runtime.observe?.("quota", performance.now() - quotaStarted);
  if (quota === "rate_limited") return json({ error: "rate_limited" }, 429);
  if (quota !== "allowed") return json({ error: "quota_unavailable" }, 503);

  let memo = searchMemos.get(runtime);
  if (!memo) {
    memo = new FoodSearchMemo();
    searchMemos.set(runtime, memo);
  }
  // Cache hits still require live authentication and both quota checks.
  if (fdcId != null) {
    const load = () => loadUsdaDetails(fdcId, locale, usdaKey, runtime);
    const response = access.ownerId
      ? await memo.run(
        await detailsMemoKey(access.ownerId, fdcId, locale),
        load,
      )
      : await load();
    runtime.observe?.("total", performance.now() - started);
    return response;
  }

  const requestedLimit = Math.trunc(finite(body.limit) ?? 10);
  const limit = Math.max(1, Math.min(requestedLimit, 20));
  const load = async () => {
    // The mobile app already expands the reviewed offline lexicon. This server
    // step closes the remaining gap for arbitrary food phrases in any supported
    // language before USDA's English-centric catalog is queried. If the optional
    // provider is not configured, keep the old deterministic USDA request.
    const searchHint = text(body.search_hint);
    // The mobile app may provide a reviewed English concept for a known
    // multilingual food term (for example Arabic "بطيخ" -> "watermelon").
    // It is bounded and syntax-checked here, then used as the authoritative
    // USDA query so a compound phrase cannot make a known food disappear when
    // the optional translation provider is unavailable.
    const serverReviewedHint = reviewedHintForQuery(query);
    const translateStarted = performance.now();
    const translatedQuery = locale === "en"
      ? isSafeSearchHint(searchHint)
        ? searchHint
        : isSafeSearchHint(serverReviewedHint)
        ? serverReviewedHint
        : query
      : isSafeSearchHint(searchHint)
      ? searchHint
      : isSafeSearchHint(serverReviewedHint)
      ? serverReviewedHint
      : ((await runtime.translate?.(
        query,
        providerLocale(locale),
        "en",
      ))?.trim() || query);
    runtime.observe?.("translate", performance.now() - translateStarted);

    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 8000);
    try {
      const usdaStarted = performance.now();
      const response = await runtime.fetch(
        `https://api.nal.usda.gov/fdc/v1/foods/search?api_key=${
          encodeURIComponent(usdaKey)
        }`,
        {
          method: "POST",
          signal: controller.signal,
          headers: {
            "content-type": "application/json",
            "accept-language": locale,
          },
          body: JSON.stringify({
            query: translatedQuery,
            pageSize: limit,
            pageNumber: 1,
            requireAllWords: true,
          }),
        },
      );
      if (!response.ok) {
        return json({ error: `usda_${response.status}` }, 503);
      }
      const root = await response.json() as Record<string, unknown>;
      runtime.observe?.("usda", performance.now() - usdaStarted);
      const rows = Array.isArray(root.foods) ? root.foods : [];
      const foods: ReturnType<typeof usdaIdentity>[] = preview
        ? rows.map(normalizedUsdaPreview).filter((food) => food != null)
        : rows.map(normalizedUsda)
          .filter((food) => food.fdc_id !== null && food.name.length > 0);
      const localizedFoods = await localizeFoods(foods, locale, runtime);
      return json({
        ...(preview ? { mode: "preview" } : {}),
        status: foods.length === 0 ? "unresolved" : "found",
        source: "usda",
        query,
        search_query: translatedQuery,
        locale,
        foods: localizedFoods,
      }, foods.length === 0 ? 404 : 200);
    } catch {
      return json({ error: "food_provider_unavailable" }, 503);
    } finally {
      clearTimeout(timer);
    }
  };
  const country = /^[A-Za-z]{2}$/.test(text(body.country))
    ? text(body.country).toUpperCase()
    : "";
  const response = access.ownerId
    ? await memo.run(
      await searchMemoKey(
        access.ownerId,
        query,
        locale,
        country,
        limit,
        text(body.search_hint),
        preview,
      ),
      load,
    )
    : await load();
  runtime.observe?.("total", performance.now() - started);
  return response;
}

async function loadUsdaDetails(
  fdcId: string,
  locale: string,
  key: string,
  runtime: FoodSearchRuntime,
) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 8000);
  const envelope = { mode: "details", source: "usda", locale };
  try {
    const url = new URL(`https://api.nal.usda.gov/fdc/v1/food/${fdcId}`);
    url.searchParams.set("api_key", key);
    url.searchParams.set("format", "full");
    const usdaStarted = performance.now();
    const response = await runtime.fetch(url, {
      method: "GET",
      signal: controller.signal,
      redirect: "error",
      headers: { "accept-language": locale },
    });
    runtime.observe?.("usda", performance.now() - usdaStarted);
    if (response.status === 404) {
      return json({ ...envelope, status: "unresolved", food: null }, 404);
    }
    if (!response.ok) return json({ error: `usda_${response.status}` }, 503);

    const detail = normalizedUsdaDetails(await response.json(), fdcId);
    if (detail == null) {
      return json({ error: "food_provider_unavailable" }, 503);
    }
    const [food] = await localizeFoods([detail], locale, runtime);
    return json({ ...envelope, status: "found", food });
  } catch {
    return json({ error: "food_provider_unavailable" }, 503);
  } finally {
    clearTimeout(timer);
  }
}

if (import.meta.main) {
  Deno.serve((request) => handleFoodSearchRequest(request));
}
