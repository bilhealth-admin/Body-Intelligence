type ObjectMap = Record<string, unknown>;
type Result<T> = { data: T | null; error: { code?: string } | null };

export interface RecipeSharePort {
  authenticatedOwner(jwt: string): Promise<string | null>;
  create(
    owner: string,
    request: string,
    token: string,
    recipe: ObjectMap,
  ): Promise<Result<string>>;
  resolve(token: string): Promise<Result<unknown>>;
  list(owner: string, after: string | null): Promise<Result<unknown>>;
  revoke(owner: string, id: string): Promise<Result<boolean>>;
}

const tokenPattern = /^[A-Za-z0-9_-]{43}$/;
const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const maxRequestBytes = 68 * 1024;
const maxRecipeBytes = 64 * 1024;
const productionHosts = new Set([
  "bilhealth.com",
  "www.bilhealth.com",
  "tgmanzhqulksykhslrzb.supabase.co",
]);

/** The Edge resolver must fail closed independently of web/app checks. */
export function isIsolatedRecipeShareOrigin(
  url: string | undefined,
  expected: string | undefined,
): url is string {
  if (!url || url !== expected || url.includes("@")) return false;
  try {
    const address = new URL(url);
    const hostname = address.hostname.toLowerCase();
    return address.protocol === "https:" && !!hostname &&
      !hostname.endsWith(".") && !productionHosts.has(hostname) &&
      (url === address.origin || url === address.origin + "/");
  } catch {
    return false;
  }
}

function isObject(value: unknown): value is ObjectMap {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

export function recipeShareResponse(
  status: number,
  body: ObjectMap,
): Response {
  return Response.json(body, {
    status,
    headers: {
      "Cache-Control": "no-store",
      "Referrer-Policy": "no-referrer",
      "X-Content-Type-Options": "nosniff",
      "X-Robots-Tag": "noindex, nofollow, noarchive",
      ...(status === 405 ? { Allow: "POST" } : {}),
    },
  });
}

async function readJson(request: Request): Promise<unknown> {
  const contentType = request.headers.get("Content-Type")?.split(";")[0].trim();
  if (contentType !== "application/json" || request.body === null) {
    throw new TypeError("expected JSON request");
  }
  const declaredLength = request.headers.get("Content-Length");
  if (declaredLength !== null && Number(declaredLength) > maxRequestBytes) {
    throw new RangeError("request exceeds limit");
  }
  const stream = request.body.getReader();
  const decoder = new TextDecoder("utf-8", { fatal: true });
  let size = 0;
  let text = "";
  try {
    while (true) {
      const { value, done } = await stream.read();
      if (done) break;
      size += value.byteLength;
      if (size > maxRequestBytes) {
        void stream.cancel().catch(() => {});
        throw new RangeError("request exceeds limit");
      }
      text += decoder.decode(value, { stream: true });
    }
    return JSON.parse(text + decoder.decode());
  } finally {
    stream.releaseLock();
  }
}

function hasFields(data: ObjectMap, keys: string[]): boolean {
  return Object.keys(data).length === keys.length &&
    keys.every((key) => Object.hasOwn(data, key));
}

function isUuid(value: unknown): value is string {
  return typeof value === "string" && uuidPattern.test(value);
}

function isToken(value: unknown): value is string {
  return typeof value === "string" && tokenPattern.test(value);
}

export function createRecipeShareHandler(port: RecipeSharePort) {
  const badRequest = () =>
    recipeShareResponse(400, { error: "invalid_request" });
  const unavailable = () =>
    recipeShareResponse(503, { error: "recipe_share_unavailable" });
  const notFound = () =>
    recipeShareResponse(404, { error: "recipe_share_not_found" });

  return async (request: Request): Promise<Response> => {
    if (request.method !== "POST") {
      return recipeShareResponse(405, { error: "method_not_allowed" });
    }
    let data: unknown;
    try {
      data = await readJson(request);
    } catch (error) {
      return error instanceof RangeError
        ? recipeShareResponse(413, { error: "request_too_large" })
        : badRequest();
    }
    if (!isObject(data)) return badRequest();

    try {
      if (data.action === "resolve") {
        if (!hasFields(data, ["action", "token"]) || !isToken(data.token)) {
          return notFound();
        }
        const result = await port.resolve(data.token);
        if (result.error) return unavailable();
        return isObject(result.data)
          ? recipeShareResponse(200, { recipe: result.data })
          : notFound();
      }
      if (
        data.action !== "create" && data.action !== "revoke" &&
        data.action !== "list"
      ) {
        return badRequest();
      }
      const jwt = /^Bearer ([^\s]+)$/i.exec(
        request.headers.get("Authorization") ?? "",
      )?.[1];
      const owner = jwt === undefined
        ? null
        : await port.authenticatedOwner(jwt);
      if (!isUuid(owner)) {
        return recipeShareResponse(401, { error: "sign_in_required" });
      }
      if (data.action === "list") {
        const after = data.after;
        if (
          !(hasFields(data, ["action"]) ||
            (isUuid(after) && hasFields(data, ["action", "after"])))
        ) {
          return badRequest();
        }
        const result = await port.list(owner, isUuid(after) ? after : null);
        if (result.error?.code === "22023") return badRequest();
        return !result.error && isObject(result.data)
          ? recipeShareResponse(200, result.data)
          : unavailable();
      }
      if (data.action === "revoke") {
        if (!hasFields(data, ["action", "id"]) || !isUuid(data.id)) {
          return badRequest();
        }
        const result = await port.revoke(owner, data.id);
        if (result.error) return unavailable();
        return result.data === true
          ? recipeShareResponse(200, { revoked: true })
          : notFound();
      }
      if (
        !hasFields(data, ["action", "requestId", "token", "recipe"]) ||
        !isUuid(data.requestId) || !isToken(data.token) ||
        !isObject(data.recipe)
      ) return badRequest();
      if (
        new TextEncoder().encode(JSON.stringify(data.recipe)).byteLength >
          maxRecipeBytes
      ) {
        return recipeShareResponse(413, { error: "request_too_large" });
      }

      const result = await port.create(
        owner,
        data.requestId,
        data.token,
        data.recipe,
      );
      if (result.error?.code === "PT410") {
        return recipeShareResponse(410, {
          error: "recipe_share_request_retired",
        });
      }
      if (result.error?.code === "22023") return badRequest();
      if (result.error?.code === "23505") {
        return recipeShareResponse(409, { error: "recipe_share_conflict" });
      }
      return !result.error && isUuid(result.data)
        ? recipeShareResponse(200, { id: result.data })
        : unavailable();
    } catch {
      // Never log the capability, auth header, request body or SDK error.
      return unavailable();
    }
  };
}
