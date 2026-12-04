const ownerId =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

type Configuration = {
  project: string;
  publishableKey: string;
  relay: string;
  relayKey: string;
  webOrigin: string;
};

function httpsUrl(value: string, path: string): URL | null {
  const url = URL.parse(value);
  return url?.protocol === "https:" && !url.username && !url.password &&
      !url.port && !url.search && !url.hash && url.pathname === path
    ? url
    : null;
}

async function boundedBody(
  message: Request | Response,
  limit: number,
): Promise<string | null> {
  const length = message.headers.get("content-length");
  if (message.body === null || (length !== null && Number(length) > limit)) {
    await message.body?.cancel().catch(() => undefined);
    return null;
  }
  const reader = message.body.getReader();
  const decoder = new TextDecoder("utf-8", { fatal: true });
  let bytes = 0;
  let text = "";
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) return text + decoder.decode();
      bytes += value.byteLength;
      if (bytes > limit) return null;
      text += decoder.decode(value, { stream: true });
    }
  } finally {
    await reader.cancel().catch(() => undefined);
  }
}

export function recipeLinkGateway(configuration: Configuration, send = fetch) {
  const project = httpsUrl(configuration.project, "/");
  const relay = httpsUrl(configuration.relay, "/read-recipe");
  const allowedWebOrigin = httpsUrl(configuration.webOrigin, "/")?.origin;
  const ready = project !== null && relay !== null &&
    configuration.publishableKey.length > 0 &&
    /^[A-Za-z0-9_-]{32,128}$/.test(configuration.relayKey);

  return async (request: Request): Promise<Response> => {
    const origin = request.headers.get("origin");
    const headers = new Headers({
      "cache-control": "no-store",
      "vary": "Origin",
      "x-content-type-options": "nosniff",
    });
    if (origin !== null && origin === allowedWebOrigin) {
      headers.set("access-control-allow-origin", origin);
    }
    const fail = (status: number, error: string) =>
      Response.json({ error }, { status, headers });
    if (origin !== null && origin !== allowedWebOrigin) {
      return fail(403, "unavailable");
    }
    if (request.method === "OPTIONS") {
      headers.set("access-control-allow-methods", "POST, OPTIONS");
      headers.set(
        "access-control-allow-headers",
        "authorization, apikey, content-type, x-client-info",
      );
      return new Response(null, { status: 204, headers });
    }
    if (request.method !== "POST") return fail(405, "invalid_request");
    if (!ready) return fail(503, "unavailable");
    const authorization = request.headers.get("authorization") ?? "";
    if (
      authorization.length > 8192 ||
      !/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/i.test(
        authorization,
      )
    ) return fail(401, "invalid_session");
    const type = request.headers.get("content-type")?.split(";", 1)[0];
    if (type !== "application/json") return fail(415, "invalid_request");
    let url: URL | null;
    try {
      const raw = await boundedBody(request, 8192);
      if (raw === null) return fail(413, "invalid_request");
      const payload = JSON.parse(raw);
      if (
        payload === null || typeof payload !== "object" ||
        Object.keys(payload).length !== 1 || typeof payload.url !== "string" ||
        payload.url.length > 4096
      ) return fail(400, "invalid_url");
      url = URL.parse(payload.url);
      if (
        url === null || !["http:", "https:"].includes(url.protocol) ||
        url.username || url.password || url.port || !url.hostname.includes(".")
      ) return fail(400, "invalid_url");
      url.hash = "";
    } catch (_) {
      return fail(400, "invalid_url");
    }
    try {
      const userResponse = await send(new URL("/auth/v1/user", project), {
        headers: { authorization, apikey: configuration.publishableKey },
        redirect: "error",
        signal: AbortSignal.timeout(4500),
      });
      if (!userResponse.ok) {
        await userResponse.body?.cancel().catch(() => undefined);
        return userResponse.status >= 500
          ? fail(503, "unavailable")
          : fail(401, "invalid_session");
      }
      const rawUser = await boundedBody(userResponse, 64 * 1024);
      const user = rawUser === null ? null : JSON.parse(rawUser);
      if (
        user?.role !== "authenticated" || user.is_anonymous === true ||
        typeof user.id !== "string" || !ownerId.test(user.id)
      ) return fail(401, "invalid_session");

      const upstream = await send(relay, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "x-bil-recipe-relay-key": configuration.relayKey,
          "x-bil-recipe-relay-owner": user.id,
        },
        body: JSON.stringify({ url: url.href }),
        redirect: "error",
        signal: AbortSignal.timeout(14500),
      });
      const upstreamType = upstream.headers.get("content-type")?.split(
        ";",
        1,
      )[0];
      if (upstreamType !== "application/json") {
        await upstream.body?.cancel().catch(() => undefined);
        return fail(502, "unavailable");
      }
      const raw = await boundedBody(upstream, 2 * 1024 * 1024);
      if (raw === null) return fail(502, "unavailable");
      const payload = JSON.parse(raw);
      if (!upstream.ok) {
        if (upstream.status === 429) return fail(429, "rate_limited");
        if (upstream.status === 400) return fail(400, "invalid_url");
        if (upstream.status === 403) return fail(403, "blocked_destination");
        if (upstream.status === 504) return fail(504, "timeout");
        return fail(502, "unavailable");
      }
      if (
        typeof payload?.source !== "string" || !Array.isArray(payload.recipes)
      ) return fail(502, "unavailable");
      return Response.json(
        { source: payload.source, recipes: payload.recipes },
        { headers },
      );
    } catch (_) {
      return fail(503, "unavailable");
    }
  };
}

if (import.meta.main) {
  Deno.serve(recipeLinkGateway({
    project: Deno.env.get("SUPABASE_URL") ?? "",
    publishableKey: Deno.env.get("SUPABASE_ANON_KEY") ?? "",
    relay: Deno.env.get("BIL_RECIPE_RELAY_URL") ?? "",
    relayKey: Deno.env.get("BIL_RECIPE_RELAY_KEY") ?? "",
    webOrigin: Deno.env.get("BIL_RECIPE_RELAY_WEB_ORIGIN") ?? "",
  }));
}
