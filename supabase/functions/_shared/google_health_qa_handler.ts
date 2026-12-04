import {
  GoogleHealthActivityConnector,
  GoogleHealthError,
} from "./google_health_activity_connector.ts";

const functionName = "google-health-activity";
const publicPath = "/functions/v1/" + functionName;

type ReadEnv = (name: string) => string | undefined;
type Authenticate = (accessToken: string) => Promise<string | null>;
type Connector = Pick<
  GoogleHealthActivityConnector,
  | "status"
  | "beginAuthorization"
  | "completeAuthorization"
  | "syncSteps"
  | "disconnect"
>;

export type GoogleHealthQaConfiguration = {
  apiOrigin: string;
  callbackUrl: URL;
  relayUrl: URL;
  allowedOrigin: string;
  allowedOwners: ReadonlySet<string>;
  databaseUrl: string;
  publicApiKey: string;
  clientId: string;
  clientSecret: string;
  vaultKey: Uint8Array<ArrayBuffer>;
};

const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const statePattern = /^[a-zA-Z0-9_-]{43}$/;

export function loadGoogleHealthQaConfiguration(
  read: ReadEnv,
): GoogleHealthQaConfiguration | null {
  if (read("BIL_GOOGLE_HEALTH_MODE") !== "isolated-qa") return null;
  const api = httpsUrl(read("SUPABASE_URL"));
  const expectedApi = httpsUrl(read("BIL_GOOGLE_HEALTH_QA_SUPABASE_URL"));
  const web = httpsUrl(read("BIL_GOOGLE_HEALTH_QA_WEB_ORIGIN"));
  const relay = httpsUrl(read("BIL_GOOGLE_HEALTH_QA_RELAY_URL"));
  const callback = httpsUrl(read("BIL_GOOGLE_HEALTH_QA_REDIRECT_URI"));
  if (
    !api || !expectedApi || !web || !relay || !callback ||
    api.href !== expectedApi.href || api.pathname !== "/" ||
    api.hostname === "tgmanzhqulksykhslrzb.supabase.co" ||
    web.pathname !== "/" || relay.origin !== web.origin ||
    relay.pathname !== "/google-health/return" ||
    callback.origin !== api.origin ||
    callback.pathname !== publicPath + "/callback"
  ) return null;

  const publicApiKey = read("SUPABASE_ANON_KEY")?.trim();
  const clientId = read("BIL_GOOGLE_HEALTH_QA_CLIENT_ID")?.trim();
  const clientSecret = read("BIL_GOOGLE_HEALTH_QA_CLIENT_SECRET")?.trim();
  const vaultKey = decodeKey(read("BIL_GOOGLE_HEALTH_QA_VAULT_KEY"));
  const owners = read("BIL_GOOGLE_HEALTH_QA_OWNER_IDS")?.split(",").map(
    (value) => value.trim(),
  ) ?? [];
  const databaseUrl = qaDatabaseUrl(
    read("BIL_GOOGLE_HEALTH_QA_DATABASE_URL"),
    read("BIL_GOOGLE_HEALTH_QA_DATABASE_HOST"),
    api,
  );
  if (
    !publicApiKey || !clientId || clientId.length > 255 || !clientSecret ||
    !vaultKey || !owners.length ||
    !owners.every((owner) => uuidPattern.test(owner)) ||
    !databaseUrl
  ) return null;
  return {
    apiOrigin: api.origin,
    callbackUrl: callback,
    relayUrl: relay,
    allowedOrigin: web.origin,
    allowedOwners: new Set(owners),
    databaseUrl,
    publicApiKey,
    clientId,
    clientSecret,
    vaultKey,
  };
}

export function createGoogleHealthQaHandler(
  config: GoogleHealthQaConfiguration,
  connector: Connector,
  authenticate: Authenticate,
) {
  return async (request: Request): Promise<Response> => {
    const url = new URL(request.url);
    const action = readAction(url.pathname);
    const origin = request.headers.get("origin");
    if (action === "callback") {
      if (request.method !== "GET") {
        return json({ error: "method_not_allowed" }, 405);
      }
      return relayCallback(url, config);
    }
    if (!action) return json({ error: "not_found" }, 404);
    if (origin !== null && origin !== config.allowedOrigin) {
      return json({ error: "origin_not_allowed" }, 403);
    }
    const cors = origin ?? undefined;
    if (request.method === "OPTIONS") {
      if (!cors) return json({ error: "origin_not_allowed" }, 403);
      const accepted = request.headers.get("access-control-request-method") ===
        "POST";
      return new Response(null, {
        status: accepted ? 204 : 405,
        headers: responseHeaders(cors),
      });
    }
    if (request.method !== "POST" || url.search) {
      return json({ error: "invalid_request" }, 400, cors);
    }
    const token = /^Bearer ([A-Za-z0-9._-]{16,8192})$/i.exec(
      request.headers.get("authorization") ?? "",
    )?.[1];
    if (!token) return json({ error: "unauthorized" }, 401, cors);
    try {
      const owner = await authenticate(token);
      if (!owner || !uuidPattern.test(owner)) {
        return json({ error: "unauthorized" }, 401, cors);
      }
      if (!config.allowedOwners.has(owner)) {
        return json({ error: "forbidden" }, 403, cors);
      }
      const body = await smallJsonObject(request);
      if (!body || !allowedKeys(action, body)) {
        return json({ error: "invalid_request" }, 400, cors);
      }

      switch (action) {
        case "begin": {
          // Separate consent to the cloud connection, not app sign-in.
          if (body.userConsented !== true) {
            return json({ error: "consent_required" }, 400, cors);
          }
          const url = await connector.beginAuthorization(owner);
          return json({ url: url.href }, 200, cors);
        }
        case "complete": {
          const { state, code, error } = body;
          if (
            typeof state !== "string" || !statePattern.test(state) ||
            !(typeof code === "string" && code.length > 0 &&
                code.length <= 4096 && error === undefined ||
              code === undefined && error === "access_denied")
          ) return json({ error: "invalid_request" }, 400, cors);
          const status = await connector.completeAuthorization(owner, {
            state,
            code: typeof code === "string" ? code : undefined,
            error: error === "access_denied" ? error : undefined,
          });
          return json({ status }, 200, cors);
        }
        case "pull": {
          const start = explicitDate(body.startAt);
          const end = explicitDate(body.endAt);
          if (!start || !end) {
            return json({ error: "invalid_request" }, 400, cors);
          }
          const snapshot = await connector.syncSteps(owner, start, end);
          return json({ snapshot }, 200, cors);
        }
        case "status":
          return json({ status: await connector.status(owner) }, 200, cors);
        case "disconnect":
          await connector.disconnect(owner);
          return json({ status: "notConnected" }, 200, cors);
      }
    } catch (error) {
      if (!(error instanceof GoogleHealthError)) {
        return json({ error: "unavailable" }, 503, cors);
      }
      const status = error.code === "rateLimited"
        ? 429
        : error.code === "needsConsent" || error.code === "accountNotLinked"
        ? 403
        : error.code === "staleConnection"
        ? 409
        : error.code === "invalidCallback" || error.code === "invalidWindow"
        ? 400
        : 502;
      const response = json({ error: error.code }, status, cors);
      if (error.retryAfterSeconds !== undefined) {
        response.headers.set("retry-after", String(error.retryAfterSeconds));
      }
      return response;
    }
  };
}

function relayCallback(url: URL, config: GoogleHealthQaConfiguration) {
  // This route never validates or exchanges a grant. Exchange requires the
  // same authenticated BIL owner who began the request.
  const states = url.searchParams.getAll("state");
  const codes = url.searchParams.getAll("code");
  const errors = url.searchParams.getAll("error");
  if (
    states.length !== 1 || !statePattern.test(states[0]) ||
    !(codes.length === 1 && !!codes[0] && codes[0].length <= 4096 &&
        errors.length === 0 ||
      codes.length === 0 && errors.length === 1 &&
        errors[0] === "access_denied")
  ) return json({ error: "invalid_callback" }, 400);
  const fragment = new URLSearchParams({ state: states[0] });
  if (codes.length) fragment.set("code", codes[0]);
  else fragment.set("error", "access_denied");
  const relay = new URL(config.relayUrl.href);
  relay.hash = fragment.toString();
  const headers = responseHeaders();
  headers.set("location", relay.href);
  return new Response(null, { status: 303, headers });
}

export function googleHealthQaAuthenticator(
  config: GoogleHealthQaConfiguration,
  send: typeof fetch = fetch,
): Authenticate {
  return async (accessToken) => {
    const res = await send(config.apiOrigin + "/auth/v1/user", {
      headers: {
        authorization: "Bearer " + accessToken,
        apikey: config.publicApiKey,
      },
      redirect: "error",
      signal: AbortSignal.timeout(5000),
    });
    if (res.status === 401 || res.status === 403) return null;
    if (!res.ok) throw new Error("google_health_qa_auth_unavailable");
    const body = await res.json();
    return typeof body?.id === "string" && body.is_anonymous !== true
      ? body.id
      : null;
  };
}

function readAction(path: string) {
  for (const prefix of [publicPath + "/", "/" + functionName + "/"]) {
    if (!path.startsWith(prefix)) continue;
    const action = path.slice(prefix.length);
    switch (action) {
      case "begin":
      case "complete":
      case "status":
      case "pull":
      case "disconnect":
      case "callback":
        return action;
    }
  }
  return null;
}

const actionKeys = {
  begin: ["userConsented"],
  complete: ["state", "code", "error"],
  pull: ["startAt", "endAt"],
  status: [],
  disconnect: [],
};

function allowedKeys(
  action: keyof typeof actionKeys,
  body: Record<string, unknown>,
) {
  return Object.keys(body).every((key) =>
    (actionKeys[action] as readonly string[]).includes(key)
  );
}

async function smallJsonObject(request: Request) {
  const type = request.headers.get("content-type") ?? "";
  if (!/^application\/json(?:;|$)/i.test(type) || !request.body) return null;
  const reader = request.body.getReader();
  const decoder = new TextDecoder("utf-8", { fatal: true });
  let size = 0;
  let body = "";
  try {
    for (;;) {
      const { value, done } = await reader.read();
      if (done) break;
      size += value.length;
      if (size > 6144) {
        await reader.cancel();
        return null;
      }
      body += decoder.decode(value, { stream: true });
    }
    const data = JSON.parse(body + decoder.decode());
    return data && typeof data === "object" && !Array.isArray(data)
      ? data as Record<string, unknown>
      : null;
  } catch {
    return null;
  } finally {
    reader.releaseLock();
  }
}

function explicitDate(value: unknown): Date | null {
  if (
    typeof value !== "string" ||
    !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z$/.test(value)
  ) return null;
  const date = new Date(value);
  if (!Number.isFinite(date.getTime())) return null;
  return date.toISOString() === value.replace(/(?<!\.\d{3})Z$/, ".000Z")
    ? date
    : null;
}

function httpsUrl(input: string | undefined) {
  if (!input) return null;
  try {
    const value = new URL(input);
    return value.protocol === "https:" && !value.username &&
        !value.password && !value.search && !value.hash
      ? value
      : null;
  } catch {
    return null;
  }
}

function qaDatabaseUrl(
  input: string | undefined,
  host: string | undefined,
  api: URL,
) {
  if (!input || !host) return null;
  try {
    const value = new URL(input);
    const project = /^([a-z0-9]+)\.supabase\.co$/.exec(api.hostname)?.[1];
    if (!project || host !== value.hostname || value.port !== "6543") {
      return null;
    }
    return value.protocol === "postgresql:" && value.pathname === "/postgres" &&
        value.username === "bil_google_health_edge." + project &&
        !!value.password && !value.hash && !value.search
      ? value.href
      : null;
  } catch {
    return null;
  }
}

function decodeKey(raw: string | undefined) {
  if (!raw || !/^[A-Za-z0-9+/]{43}=$/.test(raw)) return null;
  const bytes = Uint8Array.from(atob(raw), (entry) => entry.charCodeAt(0));
  return bytes.byteLength === 32 ? bytes : null;
}

function responseHeaders(origin?: string) {
  const headers = new Headers({
    "cache-control": "no-store",
    "referrer-policy": "no-referrer",
    "x-content-type-options": "nosniff",
    "content-security-policy": "default-src 'none'; frame-ancestors 'none'",
  });
  if (origin) {
    headers.set("access-control-allow-origin", origin);
    headers.set("access-control-allow-methods", "POST, OPTIONS");
    headers.set(
      "access-control-allow-headers",
      "apikey, authorization, content-type, x-client-info",
    );
    headers.set("access-control-expose-headers", "retry-after");
    headers.set("vary", "origin");
  }
  return headers;
}

function json(body: Record<string, unknown>, status: number, origin?: string) {
  return Response.json(body, { status, headers: responseHeaders(origin) });
}
