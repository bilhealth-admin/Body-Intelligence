const googleHealthHost = "https://health.googleapis.com/v4";
const googleTokenUrl = "https://oauth2.googleapis.com/token";
const googleRevokeUrl = "https://oauth2.googleapis.com/revoke";

export const googleHealthActivityScope =
  "https://www.googleapis.com/auth/googlehealth.activity_and_fitness.readonly";

type Json = Record<string, unknown>;
type Fetch = typeof fetch;
type GoogleToken = {
  access: string;
  expiresAt: number;
  refresh_token: unknown;
};

export type GoogleHealthConnection =
  | "notConnected"
  | "awaitingFirstSync"
  | "connected"
  | "needsConsent"
  | "accountNotLinked"
  | "rateLimited"
  | "disconnectPending";

type GoogleHealthErrorCode =
  | Exclude<
    GoogleHealthConnection,
    "connected" | "awaitingFirstSync" | "notConnected" | "disconnectPending"
  >
  | "staleConnection"
  | "invalidCallback"
  | "invalidResponse"
  | "providerUnavailable"
  | "invalidWindow";

export class GoogleHealthError extends Error {
  constructor(
    public readonly code: GoogleHealthErrorCode,
    public readonly retryAfterSeconds?: number,
  ) {
    super(code);
  }
}

export type GoogleHealthGrant = {
  readonly version: string;
  readonly healthUserId: string;
  readonly refreshToken: string;
  readonly accessToken: string;
  readonly expiresAt: number;
  readonly lastSyncAt?: number;
  readonly revoking?: true;
  readonly reconnectRequired?: "needsConsent" | "accountNotLinked";
};

export type GoogleHealthBinding = {
  readonly version: string;
  readonly grant: GoogleHealthGrant | null;
};

export type GoogleHealthAuthorization = {
  readonly verifier: string;
  readonly expiresAt: number;
  readonly expectedVersion: string | null;
};

/**
 * Server-only credential vault. Its implementation must encrypt tokens,
 * partition keys by verified BIL account, and implement consume and CAS
 * atomically across workers. Never use a client-exposed or shared device store.
 */
export interface GoogleHealthCredentialVault {
  storeAuthorization(
    accountId: string,
    stateHash: string,
    authorization: GoogleHealthAuthorization,
  ): Promise<void>;
  consumeAuthorization(
    accountId: string,
    stateHash: string,
  ): Promise<GoogleHealthAuthorization | null>;
  getBinding(accountId: string): Promise<GoogleHealthBinding | null>;
  compareAndSwapBinding(
    accountId: string,
    expectedVersion: string | null,
    binding: GoogleHealthBinding,
  ): Promise<boolean>;
}

type Credentials = {
  readonly clientId: string;
  readonly clientSecret: string;
  readonly redirectUri: string;
};

export type GoogleHealthStepInterval = {
  /** Deterministic within one snapshot. Replace prior results for the same window. */
  readonly startAt: string;
  readonly endAt: string;
  readonly count: number;
};

export type GoogleHealthStepSnapshot = {
  readonly source: "google-health-wearables";
  readonly startAt: string;
  readonly endAt: string;
  readonly intervals: readonly GoogleHealthStepInterval[];
  readonly syncedAt: string;
};

/**
 * Google Health account linking and bounded read-only step reconciliation.
 * Every account ID is supplied by the host's verified authenticated session,
 * never by request JSON. Health results remain a separate provider snapshot.
 */
export class GoogleHealthActivityConnector {
  readonly #redirectUri: string;

  constructor(
    private readonly credentials: Credentials,
    private readonly vault: GoogleHealthCredentialVault,
    private readonly send: Fetch = fetch,
    private readonly now: () => number = Date.now,
  ) {
    const redirect = new URL(credentials.redirectUri);
    if (
      !credentials.clientId || !credentials.clientSecret ||
      redirect.protocol !== "https:" || redirect.username ||
      redirect.password || redirect.search || redirect.hash
    ) throw new TypeError("Invalid Google Health OAuth configuration");
    this.#redirectUri = redirect.href;
  }

  async status(accountId: string): Promise<GoogleHealthConnection> {
    const grant = (await this.vault.getBinding(accountId))?.grant;
    if (!grant) return "notConnected";
    if (grant.revoking) return "disconnectPending";
    if (grant.reconnectRequired) return grant.reconnectRequired;
    return grant.lastSyncAt == null ? "awaitingFirstSync" : "connected";
  }

  async beginAuthorization(accountId: string): Promise<URL> {
    const binding = await this.vault.getBinding(accountId);
    const grant = binding?.grant;
    if (grant && (grant.revoking || !grant.reconnectRequired)) {
      throw new GoogleHealthError("staleConnection");
    }

    const state = randomToken();
    const verifier = randomToken();
    await this.vault.storeAuthorization(accountId, await sha256(state), {
      verifier,
      expiresAt: this.now() + 10 * 60_000,
      expectedVersion: binding?.version ?? null,
    });
    const url = new URL("https://accounts.google.com/o/oauth2/v2/auth");
    url.search = new URLSearchParams({
      client_id: this.credentials.clientId,
      redirect_uri: this.#redirectUri,
      response_type: "code",
      scope: googleHealthActivityScope,
      access_type: "offline",
      // This endpoint handles explicit linking/relinking only.
      prompt: "consent",
      state,
      code_challenge_method: "S256",
      code_challenge: await sha256(verifier),
    }).toString();
    return url;
  }

  async completeAuthorization(
    accountId: string,
    callback: { state: string; code?: string; error?: string },
  ): Promise<GoogleHealthConnection> {
    if (!/^[A-Za-z0-9_-]{43}$/.test(callback.state)) {
      throw new GoogleHealthError("invalidCallback");
    }
    const pending = await this.vault.consumeAuthorization(
      accountId,
      await sha256(callback.state),
    );
    if (!pending || pending.expiresAt <= this.now()) {
      throw new GoogleHealthError("invalidCallback");
    }
    if (callback.error === "access_denied") return "needsConsent";
    if (callback.error || !callback.code || callback.code.length > 4096) {
      throw new GoogleHealthError("invalidCallback");
    }

    const current = await this.vault.getBinding(accountId);
    if ((current?.version ?? null) !== pending.expectedVersion) {
      throw new GoogleHealthError("staleConnection");
    }
    const token = await this.#token({
      grant_type: "authorization_code",
      code: callback.code,
      redirect_uri: this.#redirectUri,
      code_verifier: pending.verifier,
    });
    const refreshToken = token.refresh_token;
    if (typeof refreshToken !== "string" || !refreshToken) {
      throw new GoogleHealthError("needsConsent");
    }
    const identity = await this.#health("/users/me/identity", token.access);
    const healthUserId = identity.healthUserId;
    if (
      typeof healthUserId !== "string" || !/^[0-9]{1,32}$/.test(healthUserId)
    ) throw new GoogleHealthError("invalidResponse");
    await this.#save(accountId, pending.expectedVersion, {
      version: randomToken(),
      healthUserId,
      refreshToken,
      accessToken: token.access,
      expiresAt: token.expiresAt,
    });
    return "awaitingFirstSync";
  }

  async syncSteps(
    accountId: string,
    start: Date,
    end: Date,
  ): Promise<GoogleHealthStepSnapshot> {
    const startMs = start.getTime();
    const endMs = end.getTime();
    if (
      !Number.isFinite(startMs) || !Number.isFinite(endMs) ||
      endMs <= startMs || endMs - startMs > 7 * 86_400_000 ||
      endMs > this.now()
    ) throw new GoogleHealthError("invalidWindow");

    const stored = (await this.vault.getBinding(accountId))?.grant;
    if (!stored || stored.revoking) throw new GoogleHealthError("needsConsent");
    if (stored.reconnectRequired) {
      throw new GoogleHealthError(stored.reconnectRequired);
    }
    let grant = stored;
    const refreshedBeforeRead = grant.expiresAt <= this.now() + 60_000;
    if (refreshedBeforeRead) grant = await this.#refresh(accountId, grant);

    const startAt = start.toISOString();
    const endAt = end.toISOString();
    let intervals: GoogleHealthStepInterval[];
    try {
      intervals = await this.#steps(grant, startAt, endAt);
    } catch (error) {
      if (!(error instanceof AccessTokenRejected) || refreshedBeforeRead) {
        throw await this.#recordConsentFailure(accountId, grant, error);
      }
      grant = await this.#refresh(accountId, grant);
      try {
        intervals = await this.#steps(grant, startAt, endAt);
      } catch (retryError) {
        throw await this.#recordConsentFailure(accountId, grant, retryError);
      }
    }
    const syncedAt = this.now();
    await this.#save(accountId, grant.version, {
      ...grant,
      version: randomToken(),
      lastSyncAt: syncedAt,
    });
    return {
      source: "google-health-wearables",
      startAt,
      endAt,
      intervals,
      syncedAt: new Date(syncedAt).toISOString(),
    };
  }

  async disconnect(accountId: string): Promise<void> {
    const binding = await this.vault.getBinding(accountId);
    const stored = binding?.grant;
    if (!stored) {
      // Advance the binding version to fence callbacks already being exchanged.
      await this.#save(accountId, binding?.version ?? null, null);
      return;
    }
    let grant = stored;
    if (!grant.revoking) {
      grant = { ...grant, version: randomToken(), revoking: true };
      await this.#save(accountId, stored.version, grant);
    }
    const response = await this.#send(googleRevokeUrl, {
      method: "POST",
      body: new URLSearchParams({ token: grant.refreshToken }),
    });
    if (!response.ok) {
      const body = await readObject(response);
      // Only an explicitly invalid token confirms there is no grant left.
      if (response.status !== 400 || body.error !== "invalid_token") {
        throw providerError(response, body, this.now());
      }
    }
    await this.#save(accountId, grant.version, null);
  }

  async #refresh(accountId: string, grant: GoogleHealthGrant) {
    let token: GoogleToken;
    try {
      token = await this.#token({
        grant_type: "refresh_token",
        refresh_token: grant.refreshToken,
      }, true);
    } catch (error) {
      throw await this.#recordConsentFailure(accountId, grant, error);
    }
    const next = {
      ...grant,
      version: randomToken(),
      accessToken: token.access,
      expiresAt: token.expiresAt,
      refreshToken: typeof token.refresh_token === "string" &&
          token.refresh_token
        ? token.refresh_token
        : grant.refreshToken,
    };
    await this.#save(accountId, grant.version, next);
    return next;
  }

  async #recordConsentFailure(
    accountId: string,
    grant: GoogleHealthGrant,
    error: unknown,
  ): Promise<unknown> {
    const outcome = error instanceof AccessTokenRejected
      ? new GoogleHealthError("needsConsent")
      : error;
    if (
      outcome instanceof GoogleHealthError &&
      (outcome.code === "needsConsent" || outcome.code === "accountNotLinked")
    ) {
      await this.#save(accountId, grant.version, {
        ...grant,
        version: randomToken(),
        reconnectRequired: outcome.code,
      });
    }
    return outcome;
  }

  async #token(
    parameters: Record<string, string>,
    refresh = false,
  ): Promise<GoogleToken> {
    const response = await this.#send(googleTokenUrl, {
      method: "POST",
      body: new URLSearchParams({
        ...parameters,
        client_id: this.credentials.clientId,
        client_secret: this.credentials.clientSecret,
      }),
    });
    const body = await readObject(response);
    if (!response.ok) throw providerError(response, body, this.now());
    if (
      !(refresh && body.scope == null) &&
      (typeof body.scope !== "string" ||
        !body.scope.split(/\s+/).includes(googleHealthActivityScope))
    ) throw new GoogleHealthError("needsConsent");
    if (
      typeof body.access_token !== "string" || !body.access_token ||
      typeof body.expires_in !== "number" ||
      !Number.isFinite(body.expires_in) || body.expires_in <= 0 ||
      typeof body.token_type !== "string" ||
      body.token_type.toLowerCase() !== "bearer"
    ) throw new GoogleHealthError("invalidResponse");
    return {
      refresh_token: body.refresh_token,
      access: body.access_token,
      expiresAt: this.now() + body.expires_in * 1000,
    };
  }

  async #steps(grant: GoogleHealthGrant, startAt: string, endAt: string) {
    const points = new Map<string, GoogleHealthStepInterval>();
    const visited = new Set<string>();
    let pageToken: string | undefined;
    for (let page = 0; page < 8; page++) {
      const params = new URLSearchParams({
        pageSize: "1440",
        dataSourceFamily: "users/" + grant.healthUserId +
          "/dataSourceFamilies/google-wearables",
        filter: 'steps.interval.start_time >= "' + startAt +
          '" AND steps.interval.start_time < "' + endAt + '"',
      });
      if (pageToken) params.set("pageToken", pageToken);
      const body = await this.#health(
        "/users/" + grant.healthUserId +
          "/dataTypes/steps/dataPoints:reconcile?" + params,
        grant.accessToken,
      );
      if (body.dataPoints != null && !Array.isArray(body.dataPoints)) {
        throw new GoogleHealthError("invalidResponse");
      }
      for (const raw of body.dataPoints ?? []) {
        const point = readStep(raw, startAt, endAt);
        const key = point.startAt + "/" + point.endAt;
        const previous = points.get(key);
        if (previous != null && previous.count !== point.count) {
          throw new GoogleHealthError("invalidResponse");
        }
        points.set(key, point);
      }
      pageToken = readPageToken(body.nextPageToken);
      if (!pageToken) {
        const sorted = [...points.values()].sort((a, b) =>
          a.startAt.localeCompare(b.startAt)
        );
        for (let i = 1; i < sorted.length; i++) {
          if (sorted[i].startAt < sorted[i - 1].endAt) {
            throw new GoogleHealthError("invalidResponse");
          }
        }
        return sorted;
      }
      if (visited.has(pageToken)) {
        throw new GoogleHealthError("invalidResponse");
      }
      visited.add(pageToken);
    }
    throw new GoogleHealthError("invalidResponse");
  }

  async #health(path: string, accessToken: string) {
    const response = await this.#send(googleHealthHost + path, {
      headers: {
        authorization: "Bearer " + accessToken,
        accept: "application/json",
      },
    });
    const body = await readObject(response);
    if (response.status === 401) {
      if (path === "/users/me/identity") {
        throw new GoogleHealthError("needsConsent");
      }
      throw new AccessTokenRejected();
    }
    if (!response.ok) throw providerError(response, body, this.now());
    return body;
  }

  async #send(url: string, options: RequestInit) {
    try {
      return await this.send(url, {
        ...options,
        redirect: "error",
        signal: AbortSignal.timeout(12_000),
      });
    } catch {
      // Avoid propagating URLs, response bodies, or credentials into logs.
      throw new GoogleHealthError("providerUnavailable");
    }
  }

  async #save(
    accountId: string,
    expectedVersion: string | null,
    next: GoogleHealthGrant | null,
  ) {
    if (
      !await this.vault.compareAndSwapBinding(accountId, expectedVersion, {
        version: next?.version ?? randomToken(),
        grant: next,
      })
    ) throw new GoogleHealthError("staleConnection");
  }
}

class AccessTokenRejected extends Error {}

function readStep(
  raw: unknown,
  windowStart: string,
  windowEnd: string,
): GoogleHealthStepInterval {
  const step = object(object(raw).steps);
  const interval = object(step.interval);
  const startAt = dateString(interval.startTime);
  const endAt = dateString(interval.endTime);
  const countText = step.count;
  const count = typeof countText === "string" && /^\d+$/.test(countText)
    ? Number(countText)
    : NaN;
  // Match Google's interval-start window filter. Keep factual end timestamps
  // for points crossing its upper boundary. A consumer must not prorate them.
  if (
    startAt < windowStart || startAt >= windowEnd || endAt <= startAt ||
    !Number.isSafeInteger(count)
  ) throw new GoogleHealthError("invalidResponse");
  return { startAt, endAt, count };
}

function dateString(raw: unknown): string {
  if (typeof raw !== "string" || !/(?:Z|[+-]\d{2}:\d{2})$/.test(raw)) {
    throw new GoogleHealthError("invalidResponse");
  }
  const value = new Date(raw);
  if (!Number.isFinite(value.getTime())) {
    throw new GoogleHealthError("invalidResponse");
  }
  return value.toISOString();
}

function readPageToken(raw: unknown): string | undefined {
  if (raw == null || raw === "") return;
  if (typeof raw !== "string" || raw.length > 8192) {
    throw new GoogleHealthError("invalidResponse");
  }
  return raw;
}

function object(raw: unknown): Json {
  if (raw === null || typeof raw !== "object" || Array.isArray(raw)) {
    throw new GoogleHealthError("invalidResponse");
  }
  return raw as Json;
}

async function readObject(response: Response): Promise<Json> {
  try {
    return object(await response.json());
  } catch {
    if (!response.ok) return {};
    throw new GoogleHealthError("invalidResponse");
  }
}

function providerError(response: Response, body: Json, now: number) {
  const nested = body.error && typeof body.error === "object"
    ? body.error as Json
    : {};
  const details = Array.isArray(nested.details) ? nested.details : [];
  const hasReason = (reasons: string[]) =>
    details.some((entry) =>
      entry && typeof entry === "object" && reasons.includes(entry.reason)
    );
  if (response.status === 429) {
    const raw = response.headers.get("retry-after");
    const seconds = raw && /^\d+$/.test(raw)
      ? Number(raw)
      : raw
      ? Math.max(0, Math.ceil((Date.parse(raw) - now) / 1000))
      : NaN;
    return new GoogleHealthError(
      "rateLimited",
      Number.isSafeInteger(seconds) ? seconds : undefined,
    );
  }
  if (
    response.status === 403 &&
    hasReason(["MISSING_OAUTH_SCOPE", "ACCESS_TOKEN_SCOPE_INSUFFICIENT"])
  ) return new GoogleHealthError("needsConsent");
  if (response.status === 400 && hasReason(["ACCOUNT_NOT_LINKED"])) {
    return new GoogleHealthError("accountNotLinked");
  }
  if (response.status === 400 && body.error === "invalid_grant") {
    return new GoogleHealthError("needsConsent");
  }
  return new GoogleHealthError("providerUnavailable");
}

function base64url(bytes: Uint8Array) {
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-")
    .replace(/\//g, "_").replace(/=+$/, "");
}

function randomToken() {
  return base64url(crypto.getRandomValues(new Uint8Array(32)));
}

async function sha256(value: string) {
  return base64url(
    new Uint8Array(
      await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value)),
    ),
  );
}
