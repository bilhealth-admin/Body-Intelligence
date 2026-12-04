import {
  type IntegrityGrantAdmin,
  MobileIntegrityFailure,
  requireMobileIntegrityGrant,
} from "../_shared/mobile_integrity.ts";
import {
  labelPolicyVersion,
  labelPurpose,
  maxLabelImageBytes,
} from "./contract.ts";
import {
  createReadNutritionLabelHandler,
  type LabelReservation,
  type ReadNutritionLabelPorts,
} from "./handler.ts";

type Rpc = (
  name: string,
  parameters: Record<string, unknown>,
  signal?: AbortSignal,
) => ReturnType<IntegrityGrantAdmin["rpc"]>;

export interface LabelServingDependencies {
  readonly authenticateToken: (
    token: string,
    signal: AbortSignal,
  ) => Promise<string | null>;
  readonly rpc: Rpc;
  readonly extractWithGemini: ReadNutritionLabelPorts["extractWithGemini"];
}

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function parseReservation(data: unknown): LabelReservation {
  if (data && typeof data === "object" && !Array.isArray(data)) {
    const row = data as Record<string, unknown>;
    const state = row.state;
    switch (state) {
      case "reserved":
        if (
          typeof row.reservation_id === "string" &&
          uuid.test(row.reservation_id)
        ) {
          return { state, reservationId: row.reservation_id };
        }
        break;
      case "cached":
        if (row.response_body != null) {
          return { state, response: row.response_body };
        }
        break;
      case "in_progress":
      case "request_expired":
      case "payload_mismatch":
      case "consent_required":
      case "quota_exhausted":
      case "boost_required":
        return { state };
    }
  }
  throw new Error("invalid_label_quota_receipt");
}

export function createNutritionLabelServingHandler(
  dependencies: LabelServingDependencies | null,
): (request: Request) => Promise<Response> {
  async function ownerFromAuthorization(
    authorization: string,
    signal: AbortSignal,
  ) {
    signal.throwIfAborted();
    if (!dependencies) return null;
    const token = authorization.slice("Bearer ".length);
    const owner = await dependencies.authenticateToken(token, signal);
    signal.throwIfAborted();
    if (owner !== null && !uuid.test(owner)) {
      throw new Error("invalid_label_auth_receipt");
    }
    return owner;
  }

  async function rpc(
    name: string,
    parameters: Record<string, unknown>,
    signal?: AbortSignal,
  ): Promise<unknown> {
    if (!dependencies) throw new Error("label_service_not_configured");
    signal?.throwIfAborted();
    const { data, error } = await dependencies.rpc(name, parameters, signal);
    signal?.throwIfAborted();
    if (error) throw new Error("label_rpc_failed");
    return data;
  }

  const post = createReadNutritionLabelHandler(
    dependencies && {
      authenticate: ownerFromAuthorization,
      hasConsent: async ({ ownerId, policyVersion, signal }) => {
        const data = await rpc("bil_is_nutrition_label_consent_current_v1", {
          p_owner_id: ownerId,
          p_policy_version: policyVersion,
        }, signal);
        if (typeof data !== "boolean") {
          throw new Error("invalid_label_consent_receipt");
        }
        return data;
      },
      consumeIntegrity: async ({ ownerId, action, body, signal }) => {
        signal.throwIfAborted();
        try {
          // Both new mobile clients require integrity. Compatibility fallbacks
          // for other endpoints cannot be used when sending a label to Gemini.
          await requireMobileIntegrityGrant({
            admin: {
              rpc: (name, parameters) => {
                signal.throwIfAborted();
                return dependencies.rpc(name, parameters);
              },
            },
            ownerId,
            action,
            body,
            enforcement: "enforce",
          });
        } catch (error) {
          if (
            error instanceof MobileIntegrityFailure && error.status === 403
          ) return false;
          throw error;
        }
        signal.throwIfAborted();
        return true;
      },
      reserve: async ({ ownerId, requestId, payloadDigest, signal }) => {
        signal.throwIfAborted();
        // Let an issued write return its receipt even if the client disconnects.
        // The core owns the corresponding refund when that happens.
        return parseReservation(
          await rpc("bil_reserve_nutrition_label_v1", {
            p_owner_id: ownerId,
            p_request_id: requestId,
            p_payload_digest: payloadDigest,
          }),
        );
      },
      settle: async (
        {
          ownerId,
          requestId,
          payloadDigest,
          reservationId,
          outcome,
          response,
          usage,
        },
      ) => {
        return await rpc("bil_settle_nutrition_label_v1", {
          p_owner_id: ownerId,
          p_request_id: requestId,
          p_payload_digest: payloadDigest,
          p_reservation_id: reservationId,
          p_succeeded: outcome === "succeeded",
          p_response_body: response,
          p_input_tokens: usage?.inputTokens ?? null,
          p_output_tokens: usage?.outputTokens ?? null,
          p_cost_usd: usage?.costUsd ?? null,
        }) === true;
      },
      extractWithGemini: dependencies.extractWithGemini,
    },
  );

  function reply(body: object, status = 200) {
    return Response.json(body, {
      status,
      headers: {
        "cache-control": "no-store",
        "x-content-type-options": "nosniff",
        ...(status === 405 ? { allow: "GET, POST" } : {}),
      },
    });
  }

  return async (request) => {
    if (request.method === "POST") return await post(request);
    if (request.method !== "GET") {
      return reply({ error: "method_not_allowed" }, 405);
    }
    if (!dependencies) {
      return reply({ error: "label_service_not_configured" }, 503);
    }
    const authorization = request.headers.get("authorization");
    if (
      !authorization || authorization.length > 8192 ||
      !/^Bearer [^\s]+$/i.test(authorization)
    ) {
      return reply({ error: "authentication_required" }, 401);
    }
    const { signal } = request;
    try {
      const ownerId = await ownerFromAuthorization(authorization, signal);
      if (!ownerId) return reply({ error: "invalid_session" }, 401);
      const eligible = await rpc("bil_nutrition_label_eligible_v1", {
        p_owner_id: ownerId,
      }, signal);
      if (eligible === false) {
        return reply({ error: "label_capability_unavailable" }, 403);
      }
      if (eligible !== true) {
        throw new Error("invalid_label_eligibility_receipt");
      }
      return reply({
        schema_version: 1,
        purpose: labelPurpose,
        available: true,
        policy_version: labelPolicyVersion,
        max_images: 2,
        max_image_bytes: maxLabelImageBytes,
      });
    } catch {
      if (signal.aborted) {
        return reply({ error: "label_request_cancelled" }, 499);
      }
      return reply({ error: "label_service_unavailable" }, 503);
    }
  };
}
