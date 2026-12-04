import {
  type LabelInput,
  LabelInputFailure,
  labelIntegrityAction,
  type LabelJson,
  labelLedgerRequestId,
  labelPayloadDigest,
  labelPolicyVersion,
  labelPurpose,
  labelReplay,
  type LabelResponse,
  labelResponse,
  normalizeLabelReadings,
  parseLabelInput,
} from "./contract.ts";

export type LabelReservation =
  | { state: "reserved"; reservationId: string }
  | { state: "cached"; response: unknown }
  | {
    state:
      | "in_progress"
      | "request_expired"
      | "payload_mismatch"
      | "consent_required"
      | "quota_exhausted"
      | "boost_required";
  };

interface LabelCharge {
  readonly ownerId: string;
  readonly requestId: string;
  readonly payloadDigest: string;
}

export type LabelProviderUsage = {
  readonly inputTokens?: number;
  readonly outputTokens?: number;
  readonly costUsd?: number;
};

export interface ReadNutritionLabelPorts {
  readonly authenticate: (
    authorization: string,
    signal: AbortSignal,
  ) => Promise<string | null>;
  readonly hasConsent: (input: {
    ownerId: string;
    purpose: typeof labelPurpose;
    policyVersion: typeof labelPolicyVersion;
    signal: AbortSignal;
  }) => Promise<boolean>;
  readonly consumeIntegrity: (input: {
    ownerId: string;
    action: typeof labelIntegrityAction;
    body: LabelJson;
    signal: AbortSignal;
  }) => Promise<boolean>;
  /**
   * Atomically reserve paid/Boost quota by owner and request ID, compare the
   * payload digest on repeats, and return any granted reservation even if the
   * caller disconnects during the durable write.
   */
  readonly reserve: (
    input: LabelCharge & { signal: AbortSignal },
  ) => Promise<LabelReservation>;
  /** This is authoritative accounting and must not use the disconnected request's signal. */
  readonly settle: (
    input: LabelCharge & {
      reservationId: string;
      outcome: "succeeded" | "refunded";
      response: LabelResponse | null;
      usage?: LabelProviderUsage;
    },
  ) => Promise<boolean>;
  readonly extractWithGemini: (input: {
    locale: LabelInput["locale"];
    images: LabelInput["images"];
    signal: AbortSignal;
  }) => Promise<{ fields: unknown; usage?: LabelProviderUsage }>;
}

const providerTimeoutMs = 20_000;

class LabelFailure extends Error {
  constructor(readonly code: string, readonly status: number) {
    super(code);
  }
}

function reply(payload: object, status = 200): Response {
  return Response.json(payload, {
    status,
    headers: {
      "cache-control": "no-store",
      "x-content-type-options": "nosniff",
      ...(status === 405 ? { allow: "POST" } : {}),
    },
  });
}

function errorReply(code: string, status: number): Response {
  return reply({ error: code }, status);
}

function portsReady(
  ports: ReadNutritionLabelPorts | null,
): ports is ReadNutritionLabelPorts {
  return ports !== null && typeof ports?.authenticate === "function" &&
    typeof ports.hasConsent === "function" &&
    typeof ports.consumeIntegrity === "function" &&
    typeof ports.reserve === "function" && typeof ports.settle === "function" &&
    typeof ports.extractWithGemini === "function";
}

function validUsage(
  usage: LabelProviderUsage | undefined,
): LabelProviderUsage | undefined {
  if (usage == null) return undefined;
  const { inputTokens, outputTokens, costUsd } = usage;
  return {
    ...(typeof inputTokens === "number" && Number.isSafeInteger(inputTokens) &&
        inputTokens >= 0
      ? { inputTokens }
      : {}),
    ...(typeof outputTokens === "number" &&
        Number.isSafeInteger(outputTokens) && outputTokens >= 0
      ? { outputTokens }
      : {}),
    ...(typeof costUsd === "number" && Number.isFinite(costUsd) && costUsd >= 0
      ? { costUsd }
      : {}),
  };
}

async function withProviderDeadline<T>(
  requestSignal: AbortSignal,
  run: (signal: AbortSignal) => Promise<T>,
  timeoutMs: number,
): Promise<T> {
  const deadline = new AbortController();
  const signal = AbortSignal.any([requestSignal, deadline.signal]);
  const timer = setTimeout(() => deadline.abort(), timeoutMs);
  let onAbort: (() => void) | undefined;
  try {
    signal.throwIfAborted();
    const aborted = new Promise<never>((_, reject) => {
      onAbort = () => reject(signal.reason);
      signal.addEventListener("abort", onAbort, { once: true });
    });
    const result = await Promise.race([run(signal), aborted]);
    signal.throwIfAborted();
    return result;
  } catch {
    requestSignal.throwIfAborted();
    if (deadline.signal.aborted) {
      throw new LabelFailure("label_provider_timeout", 504);
    }
    throw new LabelFailure("label_provider_unavailable", 502);
  } finally {
    clearTimeout(timer);
    if (onAbort) signal.removeEventListener("abort", onAbort);
  }
}

export function createReadNutritionLabelHandler(
  ports: ReadNutritionLabelPorts | null,
  options: { providerTimeoutMs?: number } = {},
): (request: Request) => Promise<Response> {
  return async (request) => {
    if (request.method !== "POST") return errorReply("method_not_allowed", 405);
    if (!portsReady(ports)) {
      return errorReply("label_service_not_configured", 503);
    }
    const authorization = request.headers.get("authorization");
    if (
      !authorization || authorization.length > 8192 ||
      !/^Bearer [^\s]+$/i.test(authorization)
    ) {
      return errorReply("authentication_required", 401);
    }

    let charge: LabelCharge | null = null;
    let reservationId: string | null = null;
    let settlementAttempted = false;
    let usage: LabelProviderUsage | undefined;
    const { signal } = request;
    try {
      signal.throwIfAborted();
      const ownerId = await ports.authenticate(authorization, signal);
      signal.throwIfAborted();
      if (!ownerId) throw new LabelFailure("invalid_session", 401);
      const checkConsent = async () => {
        signal.throwIfAborted();
        const granted = await ports.hasConsent({
          ownerId,
          purpose: labelPurpose,
          policyVersion: labelPolicyVersion,
          signal,
        });
        signal.throwIfAborted();
        if (granted !== true) {
          throw new LabelFailure("label_consent_required", 403);
        }
      };
      await checkConsent();

      const input = await parseLabelInput(request, signal);
      const integrityOk = await ports.consumeIntegrity({
        ownerId,
        action: labelIntegrityAction,
        body: input.integrityBody,
        signal,
      });
      signal.throwIfAborted();
      if (integrityOk !== true) {
        throw new LabelFailure("label_integrity_required", 403);
      }
      charge = {
        ownerId,
        requestId: labelLedgerRequestId(input.requestId),
        payloadDigest: await labelPayloadDigest(input),
      };
      signal.throwIfAborted();
      const reservation = await ports.reserve({ ...charge, signal });
      // Capture successful ownership before looking at abort, so a concurrent
      // disconnect cannot strand a known reservation.
      if (reservation.state === "reserved") {
        reservationId = reservation.reservationId;
        if (
          typeof reservationId !== "string" || !reservationId ||
          reservationId.length > 128
        ) {
          reservationId = null;
          throw new LabelFailure("label_quota_unavailable", 503);
        }
      }
      signal.throwIfAborted();
      switch (reservation.state) {
        case "cached": {
          await checkConsent();
          const response = labelReplay(reservation.response, input);
          if (!response) throw new LabelFailure("label_receipt_invalid", 503);
          return reply(response);
        }
        case "payload_mismatch":
          throw new LabelFailure("idempotency_payload_mismatch", 409);
        case "in_progress":
          throw new LabelFailure("label_request_in_progress", 409);
        case "request_expired":
          throw new LabelFailure("label_request_expired", 409);
        case "consent_required":
          throw new LabelFailure("label_consent_required", 403);
        case "quota_exhausted":
          throw new LabelFailure("label_quota_exhausted", 429);
        case "boost_required":
          throw new LabelFailure("label_boost_required", 402);
        case "reserved":
          break;
        default:
          throw new LabelFailure("label_quota_unavailable", 503);
      }
      await checkConsent();
      const provider = await withProviderDeadline(
        signal,
        (providerSignal) =>
          ports.extractWithGemini({
            locale: input.locale,
            images: input.images,
            signal: providerSignal,
          }),
        options.providerTimeoutMs ?? providerTimeoutMs,
      );
      usage = validUsage(provider.usage);
      const fields = normalizeLabelReadings(
        provider.fields,
        input.images.length,
      );
      if (!fields) throw new LabelFailure("invalid_label_response", 502);
      if (!fields.length) throw new LabelFailure("label_unreadable", 422);
      await checkConsent();
      const response = labelResponse(input, fields);

      settlementAttempted = true;
      const committed = await ports.settle({
        ...charge,
        reservationId: reservation.reservationId,
        outcome: "succeeded",
        response,
        usage,
      });
      if (committed !== true) {
        return errorReply("label_receipt_unavailable", 503);
      }
      signal.throwIfAborted();
      return reply(response);
    } catch (error) {
      if (charge && reservationId && !settlementAttempted) {
        try {
          const refunded = await ports.settle({
            ...charge,
            reservationId,
            outcome: "refunded",
            response: null,
            usage,
          });
          if (refunded !== true) {
            return errorReply("label_receipt_unavailable", 503);
          }
        } catch {
          return errorReply("label_receipt_unavailable", 503);
        }
      }
      if (signal.aborted) return errorReply("label_request_cancelled", 499);
      if (settlementAttempted) {
        return errorReply("label_receipt_unavailable", 503);
      }
      if (error instanceof LabelFailure || error instanceof LabelInputFailure) {
        return errorReply(error.code, error.status);
      }
      return errorReply("label_service_unavailable", 503);
    }
  };
}
