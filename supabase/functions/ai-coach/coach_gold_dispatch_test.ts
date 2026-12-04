import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { handler } from "./server.ts";

const owner = "00000000-0000-4000-8000-000000000001";
const requestId = "coach-gold-dispatch-0001";
const hold = {
  duplicate: false,
  state: "reserved",
  bil_ai_tokens_reserved: 100,
  weekly_tokens_reserved: 25,
  gold_tokens_reserved: 60,
  paid_tokens_reserved: 15,
};
const consentRpc = "bil_has_remote_ai_consent";
const reserveGold = "bil_reserve_coach_gold_v1";
const reserveOld = "bil_reserve_ai_usage";
const settle = "bil_settle_ai_usage";

function fixture(
  options: {
    auth?: boolean;
    consent?: boolean;
    reserveError?: string;
    reservation?: unknown;
    providerError?: boolean;
  } = {},
) {
  const calls: Array<{ name: string; args: Record<string, unknown> }> = [];
  let providerCalls = 0, held = false;
  async function send(extra: Record<string, unknown> = {}) {
    const request = new Request("https://unit.test/coach", {
      method: "POST",
      headers: { authorization: "Bearer fixture" },
      body: JSON.stringify({
        request_id: requestId,
        locale: "en",
        messages: [{ role: "user", content: "Review my day." }],
        ...extra,
      }),
    });
    const response = await handler(request, {
      clients: (() => ({
        auth: {
          auth: {
            getUser: async () => ({
              data: { user: options.auth === false ? null : { id: owner } },
              error: null,
            }),
          },
        },
        admin: {
          rpc: async (name: string, args: Record<string, unknown>) => {
            calls.push({ name, args });
            if (name === consentRpc) {
              return { data: options.consent !== false, error: null };
            }
            if (name === settle) {
              return {
                data: { state: args.p_succeeded ? "succeeded" : "refunded" },
                error: null,
              };
            }
            if (name !== reserveGold && name !== reserveOld) {
              throw new Error("unexpected RPC");
            }
            if (options.reserveError) {
              return { data: null, error: { message: options.reserveError } };
            }
            if (held) {
              return {
                data: {
                  duplicate: true,
                  state: "succeeded",
                  gold_tokens_reserved: 60,
                },
                error: null,
              };
            }
            held = true;
            return {
              data: "reservation" in options
                ? options.reservation
                : name === reserveGold
                ? hold
                : { duplicate: false, state: "reserved" },
              error: null,
            };
          },
        },
      })) as never,
      requireIntegrity: async ({ body }) => body,
      diagnosticLog: () => {},
      providerDiagnosticLog: () => {},
      geminiCall: async () => {
        providerCalls++;
        if (options.providerError) {
          throw new Error("ai_safety_blocked");
        }
        return {
          attempts: 1,
          data: {
            candidates: [{
              finishReason: "STOP",
              content: {
                parts: [{
                  text: JSON.stringify({
                    reply: "Ready.",
                    spoken_reply: "Ready.",
                    reason: "Fixture.",
                    confidence: 1,
                    evidence: [],
                    citations: [],
                    requires_health_citation: false,
                    missing_data: [],
                    proposed_actions: [],
                  }),
                }],
              },
            }],
            usageMetadata: { promptTokenCount: 1, candidatesTokenCount: 1 },
          },
        };
      },
    });
    return { status: response.status, body: await response.json() };
  }
  return {
    send,
    calls,
    names: () => calls.map((c) => c.name),
    providers: () => providerCalls,
  };
}

Deno.test("numeric v1 exclusively reserves Gold with authenticated owner, settles text once and blocks replay", async () => {
  const f = fixture();
  const request = {
    coach_gold_funding_version: 1,
    owner_id: "spoof",
    p_owner_id: "spoof",
    p_capability: "vision",
    p_units: 999,
  };
  const success = await f.send(request);
  assertEquals(success.status, 200);
  assertEquals(success.body.coach_gold_funding_version, 1);
  assertEquals(f.names(), [consentRpc, reserveGold, settle]);
  assertEquals(f.calls[1].args, { p_owner_id: owner, p_request_id: requestId });
  assertEquals([
    f.calls[2].args.p_succeeded,
    f.calls[2].args.p_owner_id,
    f.calls[2].args.p_request_id,
    f.calls[2].args.p_capability,
  ], [true, owner, requestId, "text"]);
  assertEquals(f.providers(), 1);
  assertEquals((await f.send(request)).status, 409);
  assertEquals(f.providers(), 1);
  assertEquals(f.names(), [
    consentRpc,
    reserveGold,
    settle,
    consentRpc,
    reserveGold,
  ]);
});

Deno.test("absent version preserves existing RPC and ordinary success shape", async () => {
  const f = fixture();
  const result = await f.send();
  assertEquals(result.status, 200);
  assertEquals(result.body.reply, "Ready.");
  assertEquals("coach_gold_funding_version" in result.body, false);
  assertEquals(f.names(), [consentRpc, reserveOld, settle]);
  assertEquals(f.calls[1].args, {
    p_owner_id: owner,
    p_request_id: requestId,
    p_capability: "text",
    p_units: 1,
  });
  assertEquals(f.providers(), 1);
});

Deno.test("unsupported, null, textual and composite versions do not reserve or invoke a provider", async () => {
  for (const bad of [null, false, true, 0, -1, 2, 1.1, "1", " 1 ", [], {}]) {
    const f = fixture();
    const result = await f.send({ coach_gold_funding_version: bad });
    assertEquals([result.status, result.body.error], [
      400,
      "invalid_coach_gold_funding_version",
    ]);
    assertEquals(f.names(), [consentRpc]);
    assertEquals(f.providers(), 0);
  }
});

Deno.test("unavailable Gold RPC, exhausted funding and unconfirmed holds fail closed without legacy fallback", async () => {
  for (
    const [failure, status, code] of [
      [
        { reserveError: "Could not find the function in the schema cache" },
        503,
        "reservation_failed",
      ],
      [{ reserveError: "ai_usage_exhausted" }, 402, "ai_usage_exhausted"],
      [{ reservation: null }, 503, "reservation_failed"],
      [{ reservation: {} }, 503, "reservation_failed"],
      [{ reservation: { state: "reserved" } }, 503, "reservation_failed"],
      [
        { reservation: { duplicate: "yes", state: "reserved" } },
        503,
        "reservation_failed",
      ],
      [
        { reservation: { duplicate: true, state: "unknown" } },
        503,
        "reservation_failed",
      ],
    ] as const
  ) {
    const f = fixture(failure);
    const result = await f.send({ coach_gold_funding_version: 1 });
    assertEquals([result.status, result.body.error], [status, code]);
    assertEquals(f.names(), [consentRpc, reserveGold]);
    assertEquals(f.providers(), 0);
  }
});

Deno.test("confirmed malformed allocation is released once before generation", async () => {
  for (
    const malformed of [
      { ...hold, gold_tokens_reserved: undefined },
      { ...hold, gold_tokens_reserved: "60" },
      { ...hold, gold_tokens_reserved: -1 },
      { ...hold, gold_tokens_reserved: 61 },
      { ...hold, bil_ai_tokens_reserved: 0 },
    ]
  ) {
    const f = fixture({ reservation: malformed });
    const result = await f.send({ coach_gold_funding_version: 1 });
    assertEquals([result.status, result.body.error], [
      503,
      "reservation_failed",
    ]);
    assertEquals(f.names(), [consentRpc, reserveGold, settle]);
    assertEquals(f.calls[2].args.p_succeeded, false);
    assertEquals(f.providers(), 0);
  }
});

Deno.test("zero Gold is valid when included and paid cover the reservation", async () => {
  const f = fixture({
    reservation: {
      ...hold,
      weekly_tokens_reserved: 80,
      gold_tokens_reserved: 0,
      paid_tokens_reserved: 20,
    },
  });
  assertEquals((await f.send({ coach_gold_funding_version: 1 })).status, 200);
  assertEquals(f.names(), [consentRpc, reserveGold, settle]);
  assertEquals(f.providers(), 1);
});

Deno.test("failed provider compensates the Gold request once through existing settlement", async () => {
  const f = fixture({ providerError: true });
  const result = await f.send({ coach_gold_funding_version: 1 });
  assertEquals([result.status, result.body.error], [422, "ai_safety_blocked"]);
  assertEquals(f.names(), [consentRpc, reserveGold, settle]);
  assertEquals([
    f.calls[2].args.p_succeeded,
    f.calls[2].args.p_owner_id,
    f.calls[2].args.p_request_id,
    f.calls[2].args.p_capability,
  ], [false, owner, requestId, "text"]);
  assertEquals(f.providers(), 1);
});

Deno.test("authentication and remote consent precede Gold admission", async () => {
  const unauth = fixture({ auth: false });
  assertEquals(
    (await unauth.send({ coach_gold_funding_version: 1 })).status,
    401,
  );
  assertEquals(unauth.names(), []);
  const denied = fixture({ consent: false });
  assertEquals(
    (await denied.send({ coach_gold_funding_version: 1 })).status,
    403,
  );
  assertEquals(denied.names(), [consentRpc]);
  assertEquals(denied.providers(), 0);
});
