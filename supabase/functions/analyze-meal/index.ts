import { fetchDisclosedProvider } from "../_shared/ai_provider_recipient.ts";
// The Deno runtime resolves URL imports; the workspace TypeScript server does
// not unless the Deno VS Code extension is active.
// @ts-ignore Deno URL import
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  mealVisionConsentIsCurrent,
  mealVisionNutritionConsentPurpose,
  mealVisionProviderMatchesConsent,
} from "./consent.ts";
import { buildProviderRequest } from "./providers/builders.ts";
import { loadProviderConfig } from "./providers/config.ts";
import { classifyProviderHttpFailure, normalizeProviderResponse } from "./providers/normalize.ts";
import { GeminiVisionCandidate, normalizeGeminiEstimateResponse } from "./providers/normalize_v2.ts";
import {
  buildPantryPhotoRequest,
  normalizePantryPhotoResponse,
  pantryPhotoCacheInput,
  pantryPhotoMaxBytes,
  pantryPhotoPolicyVersion,
  pantryPhotoPurpose,
} from "./providers/pantry_photo.ts";
import {
  resolveVisionLocale,
  validateVisionResponseLocale,
  visionCacheInput,
} from "./providers/locale.ts";
import {
  ProviderConfig,
  VisionProviderError,
  VisionProviderName,
} from "./providers/types.ts";

type DenoRuntime = {
  env: { get(name: string): string | undefined };
  serve(handler: (request: Request) => Response | Promise<Response>): void;
};
const deno = (globalThis as unknown as { Deno: DenoRuntime }).Deno;

const cors = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers":
    "authorization, content-type, x-idempotency-key",
};
const reply = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "content-type": "application/json" },
  });
type VisionCandidate = { name: string; confidence: number; evidence: string };
const allowedMimeTypes = new Set(["image/jpeg", "image/png", "image/webp"]);
const base64Pattern =
  /^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/;
const candidate = (value: unknown): VisionCandidate | null => {
  if (!value || typeof value !== "object") return null;
  const row = value as Record<string, unknown>;
  const name = typeof row.name === "string" ? row.name.trim() : "";
  const confidence = typeof row.confidence === "number" ? row.confidence : NaN;
  const evidence = typeof row.evidence === "string" ? row.evidence.trim() : "";
  if (
    !name || name.length > 160 || evidence.length > 500 ||
    !Number.isFinite(confidence) || confidence < 0 || confidence > 1
  ) return null;
  return { name, confidence, evidence };
};

const maximumProviderResponseBytes = 256 * 1024;

export async function readProviderResponseBody(
  response: Pick<Response, "body">,
  maximumBytes = maximumProviderResponseBytes,
): Promise<string> {
  if (!response.body) return "";
  const reader = response.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (!value) continue;
      total += value.byteLength;
      if (total > maximumBytes) {
        await reader.cancel("provider_response_too_large").catch(() => {});
        throw new Error("provider_response_too_large");
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  const joined = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    joined.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return new TextDecoder().decode(joined);
}

deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: cors });
  }
  const pantry = new URL(request.url).searchParams.get("purpose") ===
    pantryPhotoPurpose;
  const pantryCapability = pantry && request.method === "GET";
  if (request.method !== "POST" && !pantryCapability) {
    return reply({ error: "method_not_allowed" }, 405);
  }
  const authorization = request.headers.get("authorization");
  const idempotencyKey = request.headers.get("x-idempotency-key")?.trim() ?? "";
  const url = deno.env.get("SUPABASE_URL");
  const anonKey = deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const gatewayUrl = deno.env.get("BIL_MEAL_VISION_GATEWAY_URL");
  const gatewaySecret = deno.env.get("BIL_MEAL_VISION_GATEWAY_SECRET");
  const providerChoice =
    (deno.env.get("BIL_MEAL_VISION_PROVIDER") ?? "legacy_gateway").trim()
      .toLowerCase();
  if (pantry &&
    (deno.env.get("BIL_PANTRY_IMAGE_RECOGNITION_ENABLED") !== "true" ||
      providerChoice !== "gemini")) {
    return reply({ error: "pantry_photo_not_enabled" }, 503);
  }
  if (!mealVisionProviderMatchesConsent(providerChoice)) {
    return reply({ error: "meal_vision_provider_mismatch" }, 503);
  }
  const directProvider =
    new Set(["openai", "gemini", "mistral"]).has(providerChoice)
      ? providerChoice as VisionProviderName
      : null;
  let directConfig: ProviderConfig | null = null;
  if (directProvider) {
    try {
      directConfig = loadProviderConfig(
        directProvider,
        (name) => deno.env.get(name),
      );
    } catch (_) {
      return reply({ error: "vision_not_configured" }, 503);
    }
  } else if (providerChoice !== "legacy_gateway") {
    return reply({ error: "vision_provider_not_supported" }, 503);
  }
  const providerLabel = directConfig?.provider ??
    deno.env.get("BIL_MEAL_VISION_PROVIDER_LABEL") ?? "configured-provider";
  const modelRevision = directConfig?.model ??
    deno.env.get("BIL_MEAL_VISION_MODEL_REVISION") ?? "server-managed";
  if (!authorization) return reply({ error: "authentication_required" }, 401);
  if (!pantryCapability && !/^[A-Za-z0-9_-]{16,128}$/.test(idempotencyKey)) {
    return reply({ error: "idempotency_key_required" }, 400);
  }
  if (
    !url || !anonKey || !serviceKey ||
    (!directConfig && (!gatewayUrl || !gatewaySecret))
  ) {
    return reply({ error: "vision_not_configured" }, 503);
  }
  const auth = createClient(url, anonKey, {
    global: { headers: { Authorization: authorization } },
  });
  const admin = createClient(url, serviceKey);
  const { data, error } = await auth.auth.getUser();
  if (error || !data.user) return reply({ error: "invalid_session" }, 401);
  if (pantry && data.user.is_anonymous === true) {
    return reply({ error: "authentication_required" }, 401);
  }
  const { data: consent, error: consentError } = await admin
    .from("bil_consent_receipts")
    .select("granted,policy_version")
    .eq("user_id", data.user.id)
    .eq("purpose", "meal_vision_ai")
    .order("recorded_at", { ascending: false })
    .limit(1)
    .maybeSingle();
  if (consentError) return reply({ error: "consent_check_failed" }, 503);
  if (!mealVisionConsentIsCurrent(consent)) {
    return reply({ error: "meal_vision_ai_consent_required" }, 403);
  }
  if (pantryCapability) {
    return reply({
      purpose: pantryPhotoPurpose,
      schema_version: 1,
      policy_version: pantryPhotoPolicyVersion,
      available: true,
      max_image_bytes: pantryPhotoMaxBytes,
    });
  }
  const pantryBodyLimit = Math.ceil(pantryPhotoMaxBytes / 3) * 4 + 2048;
  const contentLength = Number(request.headers.get("content-length") ?? "0");
  if (Number.isFinite(contentLength) &&
    contentLength > (pantry ? pantryBodyLimit : 17 * 1024 * 1024)) {
    return reply({ error: "image_size_out_of_range" }, 413);
  }
  let body;
  if (pantry) {
    const raw = await readProviderResponseBody(request, pantryBodyLimit)
      .catch(() => null);
    if (raw === null) return reply({ error: "image_size_out_of_range" }, 413);
    try {
      body = JSON.parse(raw);
    } catch (_) {
      body = null;
    }
  } else {
    body = await request.json().catch(() => null);
  }
  if (
    !body || ![1, 2].includes(body.schema_version) ||
    typeof body.image_base64 !== "string" ||
    typeof body.mime_type !== "string" || !allowedMimeTypes.has(body.mime_type)
  ) {
    return reply({ error: "invalid_image_payload" }, 400);
  }
  if (pantry && (body.schema_version !== 1 ||
    body.purpose !== pantryPhotoPurpose || body.consent !== true ||
    body.policy_version !== pantryPhotoPolicyVersion ||
    body.mime_type !== "image/jpeg" || !body.image_base64.startsWith("/9j/"))) {
    return reply({ error: "invalid_pantry_photo_payload" }, 400);
  }
  if (!pantry && body.purpose === pantryPhotoPurpose) {
    return reply({ error: "invalid_image_payload" }, 400);
  }
  const schemaVersion: 1 | 2 = body.schema_version === 2 ? 2 : 1;
  if (schemaVersion === 2) {
    if (deno.env.get("BIL_MEAL_VISION_ESTIMATES_V2_ENABLED") !== "true" ||
        directConfig?.provider !== "gemini") {
      return reply({ error: "vision_estimates_not_enabled" }, 503);
    }
    const { data: nutritionConsent, error: nutritionConsentError } = await admin
      .from("bil_consent_receipts").select("granted,policy_version")
      .eq("user_id", data.user.id).eq("purpose", mealVisionNutritionConsentPurpose)
      .order("recorded_at", { ascending: false }).limit(1).maybeSingle();
    if (nutritionConsentError) return reply({ error: "consent_check_failed" }, 503);
    if (!mealVisionConsentIsCurrent(nutritionConsent)) {
      return reply({ error: "meal_vision_nutrition_consent_required" }, 403);
    }
  }
  if (!base64Pattern.test(body.image_base64)) {
    return reply({ error: "invalid_image_payload" }, 400);
  }
  const estimatedBytes = Math.floor(body.image_base64.length * 0.75);
  const padding = body.image_base64.endsWith("==")
    ? 2
    : body.image_base64.endsWith("=")
    ? 1
    : 0;
  if (estimatedBytes < 1 || (pantry
    ? estimatedBytes - padding > pantryPhotoMaxBytes
    : estimatedBytes > 12 * 1024 * 1024)) {
    return reply({ error: "image_size_out_of_range" }, 413);
  }
  const requestedLocale = resolveVisionLocale(body.requested_locale);
  const cacheInput = visionCacheInput(
    requestedLocale, body.mime_type, body.image_base64, schemaVersion,
  );
  const digestBytes = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(
      pantry ? pantryPhotoCacheInput(cacheInput) : cacheInput,
    ),
  );
  const payloadDigest = Array.from(new Uint8Array(digestBytes))
    .map((value) => value.toString(16).padStart(2, "0")).join("");
  const { data: throttle, error: throttleError } = await admin.rpc(
    "bil_check_vision_nonfood_throttle",
    { p_owner_id: data.user.id },
  );
  if (throttleError) return reply({ error: "vision_quota_unavailable" }, 503);
  if (throttle?.allowed === false) {
    return reply({
      error: "vision_nonfood_throttled",
      retry_after_seconds: throttle.retry_after_seconds,
    }, 429);
  }
  const { data: reservation, error: reserveError } = await admin.rpc(
    "bil_reserve_ai_vision",
    {
      p_owner_id: data.user.id,
      p_request_id: idempotencyKey,
      p_image_digest: payloadDigest,
    },
  );
  if (reserveError) {
    const message = reserveError.message ?? "";
    if (message.includes("ai_boost_required")) {
      return reply({ error: "ai_boost_required" }, 402);
    }
    if (message.includes("ai_usage_exhausted")) {
      return reply({ error: "vision_quota_exhausted" }, 429);
    }
    if (message.includes("duplicate_image")) {
      return reply({ error: "duplicate_image" }, 409);
    }
    if (message.includes("idempotency_payload_mismatch")) {
      return reply({ error: "idempotency_payload_mismatch" }, 409);
    }
    return reply({ error: "vision_quota_unavailable" }, 503);
  }
  if (reservation?.duplicate === true) {
    if (reservation.state === "succeeded" && reservation.response_body) {
      const cached = reservation.response_body as Record<string, unknown>;
      if (schemaVersion === 2 && cached.schema_version !== 2) {
        return reply({ error: "idempotency_payload_mismatch" }, 409);
      }
      if (pantry !== (cached.purpose === pantryPhotoPurpose)) {
        return reply({ error: "idempotency_payload_mismatch" }, 409);
      }
      return reply({
        ...cached,
        request_id: idempotencyKey,
        cache: {
          hit: reservation.cache_hit === true,
          charged: false,
        },
      });
    }
    return reply({
      error: "request_already_processed",
      state: reservation.state,
    }, 409);
  }
  let providerAttempts = 0;
  const settle = async (
    succeeded: boolean,
    metrics: Record<string, unknown> = {},
    responseBody: unknown = null,
  ) =>
    await admin.rpc("bil_settle_ai_vision", {
      p_owner_id: data.user.id,
      p_request_id: idempotencyKey,
      p_succeeded: succeeded,
      p_provider: providerLabel,
      p_model: modelRevision,
      p_latency_ms: metrics.latency_ms ?? null,
      p_input_tokens: metrics.input_tokens ?? null,
      p_output_tokens: metrics.output_tokens ?? null,
      p_cost_usd: metrics.cost_usd ?? null,
      p_response_body: responseBody,
      p_provider_attempts: providerAttempts,
      p_cost_source: metrics.cost_source ?? "unavailable",
    });
  let upstream: Response | null = null;
  let upstreamText: string | null = null;
  let invalidProviderBody = false;
  const startedAt = Date.now();
  // Gemini image requests regularly exceed 12 seconds even when healthy.
  // Keep each attempt bounded, but allow one normal high-latency response to
  // finish before using the single retry and risking duplicate provider cost.
  const providerAttemptTimeoutMs = 25_000;
  const transientStatus = (status: number) =>
    [408, 429, 500, 502, 503, 504].includes(status);
  for (let attempt = 1; attempt <= 2; attempt++) {
    providerAttempts = attempt;
    const abort = new AbortController();
    const timer = setTimeout(() => abort.abort(), providerAttemptTimeoutMs);
    try {
      if (directConfig) {
        const providerRequest = pantry
          ? buildPantryPhotoRequest(
            directConfig, body.image_base64, body.mime_type, requestedLocale,
          )
          : buildProviderRequest(directConfig, {
          imageBase64: body.image_base64,
          mimeType: body.mime_type,
          requestedLocale,
          schemaVersion,
        });
        upstream = await fetchDisclosedProvider(fetch, providerRequest.url, {
          method: "POST",
          signal: abort.signal,
          headers: providerRequest.headers,
          body: providerRequest.body,
        });
      } else {
        upstream = await fetchDisclosedProvider(fetch, gatewayUrl!, {
          method: "POST",
          signal: abort.signal,
          headers: {
            "content-type": "application/json",
            authorization: `Bearer ${gatewaySecret!}`,
          },
          body: JSON.stringify({
            schema_version: 1,
            image_base64: body.image_base64,
            mime_type: body.mime_type,
            requested_locale: requestedLocale,
            rules: {
              identify_visible_food_only: true,
              no_nutrition_estimation: true,
              no_medical_claims: true,
              maximum_candidates: 8,
              all_visible_text_in_requested_locale: true,
              response_locale_required: true,
              canonical_units: ["g", "ml", "piece"],
            },
          }),
        });
      }
      if (upstream.ok || !transientStatus(upstream.status) || attempt === 2) {
        try {
          // Keep the abort deadline active through body consumption. Fetch
          // resolving headers alone does not mean the provider request ended.
          upstreamText = await readProviderResponseBody(upstream);
        } catch (_) {
          // Once headers arrived the provider may already have charged us.
          // Settle this reservation as failed instead of issuing a duplicate.
          invalidProviderBody = true;
          upstream = null;
        }
        break;
      }
      await upstream.body?.cancel();
    } catch (_) {
      upstream = null;
      if (attempt === 2) break;
    } finally {
      clearTimeout(timer);
    }
  }
  if (!upstream) {
    await settle(false, { latency_ms: Date.now() - startedAt });
    return reply({
      error: invalidProviderBody
        ? "invalid_vision_response"
        : directConfig
        ? "vision_provider_failed"
        : "vision_gateway_failed",
    }, 502);
  }
  if (!upstream.ok) {
    await settle(false, { latency_ms: Date.now() - startedAt });
    let providerDiagnostic = classifyProviderHttpFailure(upstream.status, null);
    try {
      providerDiagnostic = classifyProviderHttpFailure(
        upstream.status, JSON.parse(upstreamText ?? ""),
      );
    } catch (_) {
      // Never return or log an unstructured upstream body.
    }
    return reply({
      error: directConfig ? "vision_provider_failed" : "vision_gateway_failed",
      provider_status: upstream.status,
      provider_error_code: providerDiagnostic.code,
      provider_error_category: providerDiagnostic.category,
      provider_error_keywords: providerDiagnostic.keywords,
    }, 502);
  }
  if (upstreamText == null) {
    await settle(false, { latency_ms: Date.now() - startedAt });
    return reply({ error: "invalid_vision_response" }, 502);
  }
  const decoded: unknown = (() => {
    try {
      return JSON.parse(upstreamText);
    } catch (_) {
      return null;
    }
  })();
  let candidates: Array<
    VisionCandidate & {
      amount: number | null;
      unit: string | null;
      alternatives: Array<{ name: string; confidence: number }>;
      uncertainty: string | null;
      warnings: string[];
    }
  >;
  let estimatedCandidates: GeminiVisionCandidate[] | null = null;
  let providerUsage: {
    input_tokens: number | null;
    output_tokens: number | null;
    cost_usd: number | null;
  };
  const safeMetric = (key: string): number | null => {
    const root = decoded && typeof decoded === "object"
      ? decoded as Record<string, unknown>
      : {};
    const usage = root.usage && typeof root.usage === "object"
      ? root.usage as Record<string, unknown>
      : {};
    const value = usage[key];
    return typeof value === "number" && Number.isFinite(value) && value >= 0
      ? value
      : null;
  };
  if (directConfig) {
    try {
      if (pantry) {
        const normalized = normalizePantryPhotoResponse(
          decoded, directConfig, requestedLocale,
        );
        candidates = normalized.candidates.map((item) => ({
          ...item, evidence: "", amount: null, unit: null, alternatives: [],
          uncertainty: null, warnings: [],
        }));
        providerUsage = normalized.usage;
      } else {
        const normalized = schemaVersion === 2
          ? normalizeGeminiEstimateResponse(decoded, directConfig, requestedLocale)
          : normalizeProviderResponse(decoded, directConfig, requestedLocale);
        if (normalized.schema_version === 2) estimatedCandidates = normalized.candidates;
        candidates = normalized.candidates;
        providerUsage = normalized.usage;
      }
    } catch (error) {
      await settle(false, { latency_ms: Date.now() - startedAt });
      const providerFailure = error instanceof VisionProviderError &&
        error.code === "provider_error";
      return reply({
        error: error instanceof VisionProviderError &&
            error.code === "language_mismatch"
          ? "vision_language_mismatch"
          : providerFailure
          ? "vision_provider_failed"
          : "invalid_vision_response",
        provider_validation_code: error instanceof VisionProviderError
          ? error.code
          : "unknown",
        provider_validation_reason: error instanceof VisionProviderError
          ? error.message
          : "Unknown normalization failure",
      }, 502);
    }
  } else {
    const root = decoded && typeof decoded === "object"
      ? decoded as Record<string, unknown>
      : null;
    const raw = root && Array.isArray(root.candidates) ? root.candidates : null;
    if (!raw || raw.length > 8) {
      await settle(false, { latency_ms: Date.now() - startedAt });
      return reply({ error: "invalid_vision_response" }, 502);
    }
    const legacy = raw.map(candidate);
    if (legacy.some((item: VisionCandidate | null) => item === null)) {
      await settle(false, { latency_ms: Date.now() - startedAt });
      return reply({ error: "invalid_vision_response" }, 502);
    }
    candidates = (legacy as VisionCandidate[]).map((item) => ({
      ...item,
      amount: null,
      unit: null,
      alternatives: [],
      uncertainty: null,
      warnings: [],
    }));
    try {
      validateVisionResponseLocale(
        root?.response_locale,
        requestedLocale,
        candidates,
      );
    } catch (_) {
      await settle(false, { latency_ms: Date.now() - startedAt });
      return reply({ error: "vision_language_mismatch" }, 502);
    }
    providerUsage = {
      input_tokens: safeMetric("input_tokens"),
      output_tokens: safeMetric("output_tokens"),
      cost_usd: safeMetric("cost_usd"),
    };
  }
  let costSource = providerUsage.cost_usd === null ? "unavailable" : "provider";
  if (
    providerUsage.cost_usd === null && providerUsage.input_tokens !== null &&
    providerUsage.output_tokens !== null
  ) {
    const { data: estimatedCost } = await auth.rpc("bil_estimate_vision_cost", {
      p_provider: providerLabel,
      p_model: modelRevision,
      p_input_tokens: providerUsage.input_tokens,
      p_output_tokens: providerUsage.output_tokens,
    });
    const parsedCost = typeof estimatedCost === "number"
      ? estimatedCost
      : typeof estimatedCost === "string"
      ? Number(estimatedCost)
      : NaN;
    if (Number.isFinite(parsedCost) && parsedCost >= 0) {
      providerUsage.cost_usd = parsedCost;
      costSource = "pricing_table";
    }
  }
  const legacyResponseBody = {
    schema_version: 1,
    response_locale: requestedLocale,
    request_id: idempotencyKey,
    candidates: candidates.map((item) => ({
      ...item,
      provenance: {
        identification_provider: providerLabel,
        model_revision: modelRevision,
        nutrition_resolution: "requires_verified_food_match",
      },
    })),
    // The client owns localized review copy; legacy clients use their local
    // default notice when this field is absent rather than a forced English one.
    notice_key: "review_verified_food",
    provider_metrics: {
      provider: providerLabel,
      model_revision: modelRevision,
      latency_ms: Date.now() - startedAt,
      input_tokens: providerUsage.input_tokens,
      output_tokens: providerUsage.output_tokens,
      cost_usd: providerUsage.cost_usd,
      cost_source: costSource,
      provider_attempts: providerAttempts,
    },
    quota: reservation,
  };
  const responseBody = pantry ? {
    purpose: pantryPhotoPurpose,
    schema_version: 1,
    response_locale: requestedLocale,
    request_id: idempotencyKey,
    candidates: candidates.map(({ name, confidence }) => ({ name, confidence })),
    provider_metrics: legacyResponseBody.provider_metrics,
  } : schemaVersion === 2
    ? { ...legacyResponseBody, schema_version: 2,
      candidates: estimatedCandidates!, notice_key: "review_gemini_estimate" }
    : legacyResponseBody;
  if (candidates.length === 0) {
    const { data: nonFoodPolicy, error: policyError } = await admin.rpc(
      "bil_decide_unknown_nonfood_settlement",
      { p_owner_id: data.user.id, p_request_id: idempotencyKey },
    );
    if (policyError) return reply({ error: "vision_receipt_failed" }, 503);
    const courtesyRefund = nonFoodPolicy?.courtesy_refund === true;
    const { error: refundError } = await settle(!courtesyRefund, {
      latency_ms: Date.now() - startedAt,
      input_tokens: providerUsage.input_tokens,
      output_tokens: providerUsage.output_tokens,
      cost_usd: providerUsage.cost_usd,
      cost_source: costSource,
    });
    if (refundError) return reply({ error: "vision_receipt_failed" }, 503);
    return reply({
      error: "non_food_or_unrecognized",
      notice: courtesyRefund
        ? "No food could be identified reliably. This courtesy attempt was not charged."
        : "No food could be identified reliably. This analyzed attempt was charged.",
      charged: !courtesyRefund,
      courtesy_refund: courtesyRefund,
      provider_metrics: responseBody.provider_metrics,
    }, 422);
  }
  const { error: foodMarkError } = await admin.rpc("bil_mark_ai_vision_food", {
    p_owner_id: data.user.id,
    p_request_id: idempotencyKey,
  });
  if (foodMarkError) return reply({ error: "vision_receipt_failed" }, 503);
  const { error: settleError } = await settle(true, {
    latency_ms: Date.now() - startedAt,
    input_tokens: providerUsage.input_tokens,
    output_tokens: providerUsage.output_tokens,
    cost_usd: providerUsage.cost_usd,
    cost_source: costSource,
  }, responseBody);
  if (settleError) return reply({ error: "vision_receipt_failed" }, 503);
  return reply(responseBody);
});
