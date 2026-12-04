const partnerHosts = {
  development: "https://connect.dev.instacart.tools",
  production: "https://connect.instacart.com",
} as const;
const accountId =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const supportedMarkets = new Set(["US", "CA"]);
const supportedUnits = new Set(["g", "kg", "ml", "l", "each"]);
const quarterHour = 15 * 60 * 1000;
const cacheLifetime = 12 * 60 * 60 * 1000;

type Configuration = {
  mode: string;
  markets: readonly string[];
  allowedOwners: readonly string[];
  apiKey: string;
};

type Runtime = {
  authenticate: (token: string) => Promise<string | null>;
  fetch: typeof fetch;
  now?: () => number;
};

type Measurement = { quantity: number; unit: string };
type Item = {
  name: string;
  display_text: string;
  line_item_measurements: [Measurement];
};

function object(value: unknown): Record<string, unknown> | null {
  return value !== null && typeof value === "object" && !Array.isArray(value)
    ? value as Record<string, unknown>
    : null;
}

function text(value: unknown, maximum: number): string | null {
  if (typeof value !== "string" || /[\u0000-\u001f\u007f]/.test(value)) {
    return null;
  }
  const trimmed = value.trim();
  return trimmed.length > 0 && trimmed.length <= maximum ? trimmed : null;
}

async function readJson(message: Request | Response, limit: number) {
  if (message.body === null) return null;
  if (Number(message.headers.get("content-length")) > limit) {
    await message.body.cancel().catch(() => undefined);
    return null;
  }
  const reader = message.body.getReader();
  const decoder = new TextDecoder("utf-8", { fatal: true });
  let length = 0;
  let data = "";
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) return object(JSON.parse(data + decoder.decode()));
      length += value.byteLength;
      if (length > limit) return null;
      data += decoder.decode(value, { stream: true });
    }
  } catch (_) {
    return null;
  } finally {
    await reader.cancel().catch(() => undefined);
  }
}

function reviewPayload(value: unknown) {
  const list = object(value);
  const title = text(list?.title, 160);
  const rows = list?.line_items;
  if (
    list === null || Object.keys(list).length !== 3 || title === null ||
    list.link_type !== "shopping_list" || !Array.isArray(rows) ||
    rows.length === 0 || rows.length > 80
  ) return null;

  const lineItems: Item[] = [];
  for (const value of rows) {
    const row = object(value);
    const name = text(row?.name, 160);
    const displayText = text(row?.display_text, 160);
    const values = row?.line_item_measurements;
    if (
      row === null || Object.keys(row).length !== 3 || name === null ||
      displayText === null || !Array.isArray(values) || values.length !== 1
    ) return null;
    const measure = object(values[0]);
    const quantity = measure?.quantity;
    const unit = measure?.unit;
    if (
      measure === null || Object.keys(measure).length !== 2 ||
      typeof quantity !== "number" || !Number.isFinite(quantity) ||
      quantity <= 0 || quantity > 100000 || typeof unit !== "string" ||
      !supportedUnits.has(unit)
    ) return null;
    lineItems.push({
      name,
      display_text: displayText,
      line_item_measurements: [{ quantity, unit }],
    });
  }
  return {
    title,
    link_type: "shopping_list",
    expires_in: 7,
    line_items: lineItems,
  };
}

function officialLink(value: unknown): string | null {
  if (typeof value !== "string" || value.length > 4096) return null;
  const url = URL.parse(value);
  if (
    url?.protocol !== "https:" || url.host !== "www.instacart.com" ||
    url.username || url.password || url.hash ||
    !/^\/store\/shopping_lists\/[a-zA-Z0-9_-]+$/.test(url.pathname)
  ) return null;
  return url.href;
}

function answer(payload: unknown, status = 200) {
  return Response.json(payload, {
    status,
    headers: {
      "cache-control": "no-store",
      "x-content-type-options": "nosniff",
    },
  });
}

/// Each running instance bounds reviewed link creation. Keep the account
/// allowlist in place for the private pilot; the key is never returned.
export function groceryReviewHandler(config: Configuration, runtime: Runtime) {
  const endpoint = config.mode === "development" || config.mode === "production"
    ? partnerHosts[config.mode] + "/idp/v1/products/products_link"
    : null;
  const markets = new Set(
    config.markets.filter((value) => supportedMarkets.has(value)),
  );
  const owners = new Set(
    config.allowedOwners.filter((id) => accountId.test(id)),
  );
  const ready = endpoint !== null && config.apiKey.trim().length > 0 &&
    markets.size > 0 && owners.size > 0;
  const cache = new Map<string, { link: string; until: number }>();
  const inFlight = new Map<string, Promise<string | null>>();
  const windows = new Map<string, { started: number; count: number }>();
  const now = runtime.now ?? Date.now;

  return async (request: Request): Promise<Response> => {
    if (request.method !== "POST") {
      return answer({ error: "invalid_request" }, 405);
    }
    if (!ready) return answer({ error: "unavailable" }, 503);
    const auth = request.headers.get("authorization") ?? "";
    if (auth.length > 8192 || !/^Bearer [\w-]+\.[\w-]+\.[\w-]+$/i.test(auth)) {
      return answer({ error: "invalid_session" }, 401);
    }
    const requestBody = await readJson(request, 65536);
    if (requestBody === null || typeof requestBody.market !== "string") {
      return answer({ error: "invalid_request" }, 400);
    }
    const market = requestBody.market;
    if (!markets.has(market)) {
      return answer({ error: "market_unavailable" }, 403);
    }
    let owner: string | null;
    try {
      owner = await runtime.authenticate(auth.substring(7));
    } catch (_) {
      return answer({ error: "unavailable" }, 503);
    }
    if (owner === null) return answer({ error: "invalid_session" }, 401);
    if (!owners.has(owner)) return answer({ error: "unavailable" }, 403);
    const keys = Object.keys(requestBody);
    if (requestBody.action === "availability" && keys.length === 2) {
      return answer({ available: true });
    }
    if (requestBody.action !== "create_review" || keys.length !== 3) {
      return answer({ error: "invalid_request" }, 400);
    }
    const payload = reviewPayload(requestBody.shopping_list);
    if (payload === null) return answer({ error: "invalid_list" }, 400);

    const body = JSON.stringify(payload);
    const bytes = await crypto.subtle.digest(
      "SHA-256",
      new TextEncoder().encode(owner + "\n" + market + "\n" + body),
    );
    const fingerprint = Array.from(
      new Uint8Array(bytes),
      (v) => v.toString(16).padStart(2, "0"),
    ).join("");
    const time = now();
    const saved = cache.get(fingerprint);
    if (saved !== undefined && saved.until > time) {
      return answer({ url: saved.link });
    }
    const existing = inFlight.get(fingerprint);
    if (existing !== undefined) {
      const link = await existing;
      return link === null
        ? answer({ error: "unavailable" }, 502)
        : answer({ url: link });
    }
    if (inFlight.size >= 8) return answer({ error: "unavailable" }, 503);
    const previous = windows.get(owner);
    const window =
      previous === undefined || time - previous.started >= quarterHour
        ? { started: time, count: 0 }
        : previous;
    if (window.count >= 12) return answer({ error: "rate_limited" }, 429);
    windows.set(owner, { started: window.started, count: window.count + 1 });

    const work = (async () => {
      try {
        const response = await runtime.fetch(endpoint, {
          method: "POST",
          headers: {
            authorization: "Bearer " + config.apiKey,
            "content-type": "application/json",
            accept: "application/json",
          },
          body,
          redirect: "error",
          signal: AbortSignal.timeout(9500),
        });
        if (!response.ok) {
          await response.body?.cancel().catch(() => undefined);
          return null;
        }
        const result = await readJson(response, 32768);
        const link = officialLink(result?.products_link_url);
        if (link !== null) {
          cache.delete(fingerprint);
          if (cache.size >= 256) cache.delete(cache.keys().next().value!);
          cache.set(fingerprint, { link, until: now() + cacheLifetime });
        }
        return link;
      } catch (_) {
        return null;
      }
    })();
    inFlight.set(fingerprint, work);
    try {
      const link = await work;
      return link === null
        ? answer({ error: "unavailable" }, 502)
        : answer({ url: link });
    } finally {
      inFlight.delete(fingerprint);
    }
  };
}

function supabaseOwnerAuthenticator(
  project: string,
  key: string,
): Runtime["authenticate"] {
  const url = URL.parse(project);
  if (url?.protocol !== "https:" || url.username || url.password || !key) {
    return () => Promise.resolve(null);
  }
  const endpoint = new URL("/auth/v1/user", url.origin);
  return async (token) => {
    const response = await fetch(endpoint, {
      headers: { authorization: "Bearer " + token, apikey: key },
      redirect: "error",
      signal: AbortSignal.timeout(4500),
    });
    if (!response.ok) {
      await response.body?.cancel().catch(() => undefined);
      return null;
    }
    const user = await readJson(response, 65536);
    return user?.role === "authenticated" && user.is_anonymous !== true &&
        typeof user.id === "string" && accountId.test(user.id)
      ? user.id
      : null;
  };
}

if (import.meta.main) {
  const env = (key: string) => Deno.env.get(key)?.trim() ?? "";
  const values = (key: string) =>
    env(key).split(",").map((entry) => entry.trim());
  Deno.serve(groceryReviewHandler({
    mode: env("BIL_INSTACART_REVIEW_MODE"),
    markets: values("BIL_INSTACART_REVIEW_MARKETS"),
    allowedOwners: values("BIL_INSTACART_REVIEW_OWNERS"),
    apiKey: env("BIL_INSTACART_API_KEY"),
  }, {
    authenticate: supabaseOwnerAuthenticator(
      env("SUPABASE_URL"),
      env("SUPABASE_ANON_KEY"),
    ),
    fetch,
  }));
}
