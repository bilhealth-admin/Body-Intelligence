import { createClient } from "npm:@supabase/supabase-js@2.112.3";
import { importPKCS8, SignJWT } from "npm:jose@6.1.0";
import { isBilIsolatedQaOrigin } from "../_shared/managed_qa_origin.ts";

type JsonObject = Record<string, unknown>;

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: {
      "content-type": "application/json",
      "cache-control": "no-store",
    },
  });
const env = (name: string) => Deno.env.get(name)?.trim() ?? "";

class PlayIntegrityFailure extends Error {
  constructor(readonly code: string, readonly status = 403) {
    super(code);
  }
}

function clients(authorization: string) {
  const url = env("SUPABASE_URL");
  const anon = env("SUPABASE_ANON_KEY");
  const service = env("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anon || !service) throw new Error("server_not_configured");
  return {
    auth: createClient(url, anon, {
      global: { headers: { Authorization: authorization } },
    }),
    admin: createClient(url, service),
  };
}

const PLAY_INTEGRITY_ISSUE_LIMIT = 60;
const INTEGRITY_ISSUE_WINDOW_SECONDS = 3600;

async function consumePlayIntegrityIssueRateLimit(
  auth: ReturnType<typeof clients>["auth"],
) {
  const { error } = await auth.rpc("bil_consume_rate_limit", {
    p_action: "play_integrity_issue",
    p_limit: PLAY_INTEGRITY_ISSUE_LIMIT,
    p_window_seconds: INTEGRITY_ISSUE_WINDOW_SECONDS,
  });
  if (!error) return;
  const limited = String(error.message ?? "").toLowerCase().includes(
    "rate limit exceeded",
  );
  throw new PlayIntegrityFailure(
    limited ? "rate_limited" : "rate_limit_unavailable",
    limited ? 429 : 503,
  );
}

function base64Url(bytes: Uint8Array) {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replace(
    /=+$/g,
    "",
  );
}

async function expectedHash(
  action: string,
  requestId: string,
  payloadDigest: string,
) {
  const material =
    `bil-integrity-v2\n${action}\n${requestId}\n${payloadDigest}`;
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(material),
  );
  return base64Url(new Uint8Array(digest));
}

const productionPackage = "com.bilhealth.bodyintelligencelog";
const qaPackage = productionPackage + ".adqa";

const store44SigningDigests = [
  "Hjwa_jALpnh6omJAO6LHpYjS6XQJmbwmX2UUAmkOYxE", // current_classical_sha256
  "AdhWzBjtEsoXDvY0V57D0zKbAOWT8b9XfNNgUo_ny2U", // current_post_quantum_sha256
  "3srSfDZkDi4HVGMqvu-p7e3tnvbXk9lQCuu0ST1DCPQ", // previous_cert_sha256
] as const;

type StoreBuild = {
  versionCode: string;
  decoderEmail: string;
};
type PlayTarget = {
  packageName: string;
  projectId: string;
  qa: boolean;
  storeBuild?: StoreBuild;
};

function playIntegrityTarget(setting: typeof env): PlayTarget {
  const origin = setting("SUPABASE_URL").replace(/\/$/, "");
  const configuredPackage = setting("BIL_PLAY_INTEGRITY_PACKAGE_NAME");
  const profile = setting("BIL_PLAY_INTEGRITY_QA_PROFILE");
  if (profile) {
    const projectId = setting("BIL_PLAY_INTEGRITY_QA_LINKED_PROJECT_ID");
    const versionCode = setting("BIL_PLAY_INTEGRITY_QA_VERSION_CODE");
    const decoderEmail = setting("BIL_PLAY_INTEGRITY_QA_DECODER_EMAIL");
    if (
      profile !== "existing-store-44" || !isBilIsolatedQaOrigin(origin) ||
      configuredPackage !== productionPackage || versionCode !== "44" ||
      projectId !== "bil-health" ||
      !/^[a-z][a-z0-9-]{4,28}[a-z0-9]@/.test(decoderEmail) ||
      decoderEmail.split("@").length !== 2 ||
      !decoderEmail.endsWith("@" + projectId + ".iam.gserviceaccount.com")
    ) {
      throw new PlayIntegrityFailure(
        "play_integrity_environment_mismatch",
        503,
      );
    }
    return {
      packageName: productionPackage,
      projectId,
      qa: true,
      storeBuild: { versionCode, decoderEmail },
    };
  }
  if (
    origin === "https://tgmanzhqulksykhslrzb.supabase.co" &&
    (!configuredPackage || configuredPackage === productionPackage)
  ) {
    return {
      packageName: productionPackage,
      projectId: "bil-health",
      qa: false,
    };
  }
  const projectId = setting("BIL_PLAY_INTEGRITY_QA_GCP_PROJECT_ID");
  if (
    isBilIsolatedQaOrigin(setting("SUPABASE_URL")) &&
    configuredPackage === qaPackage &&
    /^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(projectId) &&
    projectId !== "bil-health"
  ) {
    return { packageName: qaPackage, projectId, qa: true };
  }
  throw new PlayIntegrityFailure("play_integrity_environment_mismatch", 503);
}

async function serviceAccount(
  target: ReturnType<typeof playIntegrityTarget>,
  setting: typeof env,
) {
  const raw = setting(
    target.storeBuild
      ? "BIL_PLAY_INTEGRITY_QA_STORE_DECODER_JSON"
      : "BIL_PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON",
  );
  if (!raw) throw new Error("play_integrity_credentials_missing");
  let account: JsonObject;
  try {
    account = JSON.parse(raw);
  } catch {
    throw new Error("play_integrity_credentials_invalid");
  }
  if (!account || typeof account !== "object" || Array.isArray(account)) {
    throw new Error("play_integrity_credentials_invalid");
  }
  const clientEmail = String(account.client_email ?? "");
  const privateKey = String(account.private_key ?? "").replaceAll("\\n", "\n");
  const projectId = String(account.project_id ?? "");
  if (
    !clientEmail || !privateKey || projectId !== target.projectId ||
    (target.storeBuild && clientEmail !== target.storeBuild.decoderEmail) ||
    (target.qa &&
      !clientEmail.endsWith(
        "@" + target.projectId + ".iam.gserviceaccount.com",
      ))
  ) {
    throw new Error("play_integrity_credentials_invalid");
  }
  try {
    return { clientEmail, key: await importPKCS8(privateKey, "RS256") };
  } catch {
    throw new Error("play_integrity_credentials_invalid");
  }
}

async function googleAccessToken(
  { clientEmail, key }: Awaited<ReturnType<typeof serviceAccount>>,
) {
  const assertion = await new SignJWT({
    scope: "https://www.googleapis.com/auth/playintegrity",
  })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(clientEmail)
    .setAudience("https://oauth2.googleapis.com/token")
    .setIssuedAt()
    .setExpirationTime("5m")
    .sign(key);
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!response.ok) throw new Error("play_integrity_oauth_failed");
  const body = await response.json() as JsonObject;
  const accessToken = String(body.access_token ?? "");
  if (!accessToken) throw new Error("play_integrity_oauth_failed");
  return accessToken;
}

async function decodeIntegrityToken(
  integrityToken: string,
  packageName: string,
  account: Awaited<ReturnType<typeof serviceAccount>>,
) {
  const accessToken = await googleAccessToken(account);
  const response = await fetch(
    `https://playintegrity.googleapis.com/v1/${
      encodeURIComponent(packageName)
    }:decodeIntegrityToken`,
    {
      method: "POST",
      headers: {
        authorization: `Bearer ${accessToken}`,
        "content-type": "application/json",
      },
      body: JSON.stringify({ integrity_token: integrityToken }),
    },
  );
  if (!response.ok) {
    throw new Error(`play_integrity_decode_failed_${response.status}`);
  }
  const decoded = await response.json() as JsonObject;
  const payload = decoded.tokenPayloadExternal &&
      typeof decoded.tokenPayloadExternal === "object"
    ? decoded.tokenPayloadExternal as JsonObject
    : decoded;
  return { packageName, payload };
}

const text = (value: unknown) => typeof value === "string" ? value : "";
const stringArray = (value: unknown): string[] =>
  Array.isArray(value)
    ? value.filter((item): item is string => typeof item === "string").slice(
      0,
      10,
    )
    : [];

export function evaluatePlayIntegrityVerdict({
  payload,
  packageName,
  requestHash,
  expectedRequestHash,
  storeBuild,
  now = Date.now(),
}: {
  payload: JsonObject;
  packageName: string;
  requestHash: string;
  expectedRequestHash: string;
  storeBuild?: Pick<StoreBuild, "versionCode">;
  now?: number;
}) {
  const requestDetails = (payload.requestDetails ?? {}) as JsonObject;
  const accountDetails = (payload.accountDetails ?? {}) as JsonObject;
  const appIntegrity = (payload.appIntegrity ?? {}) as JsonObject;
  const deviceIntegrity = (payload.deviceIntegrity ?? {}) as JsonObject;
  const verdictPackage = text(requestDetails.requestPackageName);
  const verdictHash = text(requestDetails.requestHash);
  const timestampMillis = Number(requestDetails.timestampMillis ?? NaN);
  const licensing = text(accountDetails.appLicensingVerdict) || "UNEVALUATED";
  const appVerdict = text(appIntegrity.appRecognitionVerdict) || "UNEVALUATED";
  const appPackage = text(appIntegrity.packageName);
  const appVersionCode = text(appIntegrity.versionCode);
  const deviceVerdicts = stringArray(deviceIntegrity.deviceRecognitionVerdict);
  const fresh = Number.isFinite(timestampMillis) &&
    timestampMillis <= now + 60_000 && now - timestampMillis <= 5 * 60_000;
  const failures: string[] = [];
  if (expectedRequestHash !== requestHash) {
    failures.push("server_hash_mismatch");
  }
  if (verdictPackage !== packageName) failures.push("package_mismatch");
  if (verdictHash !== requestHash) failures.push("google_hash_mismatch");
  if (!fresh) failures.push("stale_or_invalid_timestamp");
  if (appVerdict !== "PLAY_RECOGNIZED") {
    failures.push(`app_${appVerdict.toLowerCase()}`);
  }
  if (appPackage !== packageName) failures.push("app_package_mismatch");
  if (!/^[1-9][0-9]*$/.test(appVersionCode)) {
    failures.push("app_version_code_invalid");
  }
  if (storeBuild) {
    if (appVersionCode !== storeBuild.versionCode) {
      failures.push("qa_build_mismatch");
    }
    const reported = appIntegrity.certificateSha256Digest;
    if (
      !Array.isArray(reported) || reported.length === 0 ||
      !reported.every((value) =>
        store44SigningDigests.some((pin) =>
          value === pin || value === pin + "="
        )
      )
    ) {
      failures.push("qa_signing_certificate_mismatch");
    }
  } else {
    const appCertificates = stringArray(appIntegrity.certificateSha256Digest);
    if (
      appCertificates.length === 0 ||
      appCertificates.some((digest) => !/^[A-Za-z0-9_-]{43}$/.test(digest))
    ) {
      failures.push("app_certificate_digest_invalid");
    }
  }
  if (licensing !== "LICENSED") {
    failures.push(`license_${licensing.toLowerCase()}`);
  }
  if (!deviceVerdicts.includes("MEETS_DEVICE_INTEGRITY")) {
    failures.push("device_integrity_not_met");
  }
  return {
    failures,
    verdictPackage,
    timestampMillis,
    licensing,
    appVerdict,
    deviceVerdicts,
  };
}

async function issueGrant(
  admin: ReturnType<typeof clients>["admin"],
  ownerId: string,
  requestId: string,
  action: string,
  payloadDigest: string,
) {
  const { data, error } = await admin.from("bil_mobile_integrity_grants")
    .upsert({
      owner_id: ownerId,
      platform: "android",
      source_id: requestId,
      action,
      payload_digest: payloadDigest,
    }, { onConflict: "owner_id,platform,source_id" }).select(
      "id,expires_at,consumed_at",
    ).single();
  if (error || !data || data.consumed_at != null) {
    throw new Error("integrity_grant_issue_failed");
  }
  return { id: data.id, expires_at: data.expires_at };
}

async function findOutstandingGrant(
  admin: ReturnType<typeof clients>["admin"],
  ownerId: string,
  requestId: string,
  action: string,
  payloadDigest: string,
) {
  const { data, error } = await admin.from("bil_mobile_integrity_grants")
    .select("id,expires_at")
    .eq("owner_id", ownerId)
    .eq("platform", "android")
    .eq("source_id", requestId)
    .eq("action", action)
    .eq("payload_digest", payloadDigest)
    .is("consumed_at", null)
    .gt("expires_at", new Date().toISOString())
    .maybeSingle();
  if (error) {
    throw new PlayIntegrityFailure("integrity_grant_lookup_failed", 503);
  }
  return data ? { id: data.id, expires_at: data.expires_at } : null;
}

export type PlayIntegrityHandlerDependencies = {
  serverSetting?: typeof env;
  clients?: typeof clients;
  decodeIntegrityToken?: typeof decodeIntegrityToken;
};

export async function handler(
  request: Request,
  dependencies: PlayIntegrityHandlerDependencies = {},
): Promise<Response> {
  if (request.method !== "POST") {
    return json({ error: "method_not_allowed" }, 405);
  }
  const authorization = request.headers.get("authorization") ?? "";
  if (!authorization) return json({ error: "authentication_required" }, 401);

  let ownerId = "";
  let requestId = "";
  let action = "";
  let payloadDigest = "";
  let requestHash = "";
  let admin: ReturnType<typeof clients>["admin"] | null = null;
  // This endpoint is now called only immediately before protected actions.
  // Observation without a consumable grant would be a client-only signal, so
  // the authorization boundary is deliberately fail-closed.
  const mode = "enforce";

  try {
    const setting = dependencies.serverSetting ?? env;
    const target = playIntegrityTarget(setting);
    const auditPass = target.storeBuild
      ? "store_qa_set:" + target.projectId + ":" +
        target.storeBuild.versionCode +
        ":" + [...store44SigningDigests].sort().join(",")
      : "all_core_verdicts_pass";
    const c = (dependencies.clients ?? clients)(authorization);
    const adminClient = c.admin;
    admin = adminClient;
    const { data, error } = await c.auth.auth.getUser();
    if (error || !data.user) return json({ error: "invalid_session" }, 401);
    ownerId = data.user.id;

    // Reject abusive authenticated callers before Google OAuth/decode or any
    // event/grant write. A limiter outage must fail closed.
    await consumePlayIntegrityIssueRateLimit(c.auth);
    // QA must have an isolated server identity even when recovering an existing grant.
    const qaAccount = target.qa ? await serviceAccount(target, setting) : null;

    const body = await request.json() as JsonObject;
    requestId = text(body.request_id).trim();
    action = text(body.action).trim();
    payloadDigest = text(body.payload_digest).trim().toLowerCase();
    requestHash = text(body.request_hash).trim();
    const integrityToken = text(body.integrity_token).trim();

    if (!/^[A-Za-z0-9][A-Za-z0-9._:-]{7,127}$/.test(requestId)) {
      return json({ error: "invalid_request_id" }, 400);
    }
    if (!/^[a-z][a-z0-9_.:-]{1,79}$/.test(action)) {
      return json({ error: "invalid_action" }, 400);
    }
    if (!/^[0-9a-f]{64}$/.test(payloadDigest)) {
      return json({ error: "invalid_payload_digest" }, 400);
    }
    if (
      !requestHash || new TextEncoder().encode(requestHash).byteLength >= 500
    ) return json({ error: "invalid_request_hash" }, 400);
    if (!integrityToken || integrityToken.length > 32768) {
      return json({ error: "invalid_integrity_token" }, 400);
    }

    const { data: existing, error: existingError } = await adminClient.from(
      "bil_play_integrity_events",
    )
      .select(
        "action,payload_digest,request_hash,mode,decision,reason,request_package_name,app_licensing_verdict,app_recognition_verdict,device_recognition_verdict",
      )
      .eq("owner_id", ownerId).eq("request_id", requestId).maybeSingle();
    if (existingError) {
      throw new PlayIntegrityFailure("integrity_event_lookup_failed", 503);
    }
    if (existing) {
      if (
        existing.action !== action ||
        existing.payload_digest !== payloadDigest ||
        existing.request_hash !== requestHash
      ) {
        return json({ error: "request_id_reuse_mismatch" }, 409);
      }
      const trustworthy = existing.mode === mode &&
        existing.decision === "enforce_allow" &&
        (!target.qa || existing.request_package_name === target.packageName) &&
        existing.reason === auditPass;
      if (!trustworthy) {
        const legacyReplay = existing.reason === "all_core_verdicts_pass";
        return json({
          allowed: false,
          mode,
          duplicate: true,
          trustworthy: false,
          reason: legacyReplay
            ? "cached_verdict_not_grantable"
            : existing.reason,
          grant: null,
          verdicts: {
            licensing: existing.app_licensing_verdict,
            app: existing.app_recognition_verdict,
            device: existing.device_recognition_verdict,
          },
        }, 403);
      }
      // A duplicate may recover only the exact outstanding grant produced by
      // its original enforced verification. Never mint a grant from a cached
      // event: legacy observe rows and stale verdicts are not live evidence.
      const grant = await findOutstandingGrant(
        adminClient,
        ownerId,
        requestId,
        action,
        payloadDigest,
      );
      if (!grant) {
        return json({
          allowed: false,
          mode,
          duplicate: true,
          trustworthy: false,
          reason: "integrity_grant_not_available",
          grant: null,
        }, 409);
      }
      return json({
        allowed: true,
        mode,
        duplicate: true,
        trustworthy: true,
        reason: "all_core_verdicts_pass",
        grant,
        verdicts: {
          licensing: existing.app_licensing_verdict,
          app: existing.app_recognition_verdict,
          device: existing.device_recognition_verdict,
        },
      });
    }

    const locallyExpectedHash = await expectedHash(
      action,
      requestId,
      payloadDigest,
    );
    const decodeToken = dependencies.decodeIntegrityToken ??
      decodeIntegrityToken;
    const { payload } = await decodeToken(
      integrityToken,
      target.packageName,
      qaAccount ?? await serviceAccount(target, setting),
    );
    const {
      failures,
      verdictPackage,
      timestampMillis,
      licensing,
      appVerdict,
      deviceVerdicts,
    } = evaluatePlayIntegrityVerdict({
      payload,
      packageName: target.packageName,
      requestHash,
      expectedRequestHash: locallyExpectedHash,
      storeBuild: target.storeBuild,
    });

    const trustworthy = failures.length === 0;
    const decision = trustworthy ? "enforce_allow" : "enforce_deny";
    const reason = trustworthy ? "all_core_verdicts_pass" : failures.join(",");

    const { error: insertError } = await adminClient.from(
      "bil_play_integrity_events",
    ).insert({
      owner_id: ownerId,
      request_id: requestId,
      action,
      payload_digest: payloadDigest,
      request_hash: requestHash,
      mode,
      request_package_name: verdictPackage || null,
      request_timestamp: Number.isFinite(timestampMillis)
        ? new Date(timestampMillis).toISOString()
        : null,
      app_licensing_verdict: licensing,
      app_recognition_verdict: appVerdict,
      device_recognition_verdict: deviceVerdicts,
      decision,
      reason: trustworthy ? auditPass : reason,
    });
    if (insertError) throw new Error("integrity_audit_write_failed");

    const grant = trustworthy
      ? await issueGrant(adminClient, ownerId, requestId, action, payloadDigest)
      : null;
    return json({
      allowed: trustworthy,
      mode,
      trustworthy,
      reason,
      grant,
      verdicts: { licensing, app: appVerdict, device: deviceVerdicts },
    }, trustworthy ? 200 : 403);
  } catch (error) {
    const reason = error instanceof PlayIntegrityFailure
      ? error.code
      : error instanceof Error
      ? error.message
      : "play_integrity_failed";
    if (
      admin && ownerId && requestId && action && payloadDigest && requestHash
    ) {
      await admin.from("bil_play_integrity_events").upsert({
        owner_id: ownerId,
        request_id: requestId,
        action,
        payload_digest: payloadDigest,
        request_hash: requestHash,
        mode,
        decision: "enforce_deny",
        reason,
      }, { onConflict: "owner_id,request_id" });
    }
    return json(
      { allowed: false, mode, trustworthy: false, reason },
      error instanceof PlayIntegrityFailure ? error.status : 403,
    );
  }
}

if (import.meta.main) Deno.serve((request) => handler(request));
