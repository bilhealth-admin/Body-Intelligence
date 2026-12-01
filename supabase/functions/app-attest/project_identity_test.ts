import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { handler } from "./index.ts";

const qa = "https://tkwtnoycdelthnxwtpdo.supabase.co";
const production = "https://tgmanzhqulksykhslrzb.supabase.co";
const publicId = "QAAPP12345.com.bilhealth.bodyintelligencelog";
const qaId = publicId + ".adqa";
const scenarios = [
  {
    name: "QA development",
    host: qa,
    id: qaId,
    env: "development",
    pass: true,
  },
  {
    name: "QA distribution",
    host: qa + "/",
    id: qaId,
    env: "production",
    pass: true,
  },
  {
    name: "production existing identity and legacy policy",
    host: production,
    id: publicId,
    env: "production",
    legacy: "true",
    pass: true,
  },
  { name: "public app on QA", host: qa, id: publicId, env: "production" },
  {
    name: "QA app on production",
    host: production,
    id: qaId,
    env: "production",
  },
  {
    name: "suffix lookalike on QA",
    host: qa,
    id: qaId + ".other",
    env: "production",
  },
  {
    name: "QA app and unrecognized ref",
    host: "https://other.invalid",
    id: qaId,
    env: "development",
  },
  {
    name: "unrecognized ref and public ID",
    host: "https://other.invalid",
    id: publicId,
    env: "production",
  },
  { name: "missing hosted identity", host: "", id: qaId, env: "development" },
  {
    name: "mixed QA environments",
    host: qa,
    id: qaId,
    env: "development,production",
  },
  {
    name: "QA legacy opt-in",
    host: qa,
    id: qaId,
    env: "development",
    legacy: "true",
  },
  { name: "unset exact app ID", host: qa, id: "", env: "development" },
  {
    name: "unset version allowlist",
    host: qa,
    id: qaId,
    env: "development",
    version: "",
  },
];

for (const s of scenarios) {
  Deno.test("project identity, all three operations: " + s.name, async () => {
    const config = {
      SUPABASE_URL: s.host,
      BIL_APP_ATTEST_APP_ID: s.id,
      BIL_APP_ATTEST_ENVIRONMENTS: s.env,
      BIL_APP_ATTEST_BUNDLE_VERSIONS: s.version ?? "100",
      BIL_APP_ATTEST_ALLOW_LEGACY: s.legacy ?? "false",
    };
    const old = new Map(Object.keys(config).map((k) => [k, Deno.env.get(k)]));
    try {
      for (const [k, v] of Object.entries(config)) Deno.env.set(k, v);
      for (const operation of ["challenge", "register", "assert"]) {
        let reads = 0, quota = 0, authentication = 0;
        const authenticate = async () => {
          authentication++;
          return {
            ownerId: "synthetic-local",
            auth: {
              rpc: () => {
                quota++;
                return Promise.resolve({ data: null, error: null });
              },
            },
            admin: {
              from: () => {
                reads++;
                throw new Error("unexpected data access");
              },
            },
          };
        };
        const req = new Request("https://client.invalid/", {
          method: "POST",
          body: JSON.stringify({
            operation,
            appId: qaId,
            environment: "development",
            SUPABASE_URL: qa,
            // Deliberately invalid action/key prove only the gate was crossed.
            action: "",
            key_id: "",
          }),
        });
        const res = await handler(req, { authenticate: authenticate as never });
        const payload = await res.json();
        assertEquals(authentication, 1);
        assertEquals(reads, 0);
        assertEquals(quota, s.pass && operation === "challenge" ? 1 : 0);
        if (s.pass) {
          assertEquals(res.status, 400);
        } else {
          assertEquals(res.status, 503);
          assertEquals(payload.trustworthy, false);
          assertEquals(payload.allowed, false);
        }
      }
    } finally {
      for (const [k, v] of old) {
        v === undefined ? Deno.env.delete(k) : Deno.env.set(k, v);
      }
    }
  });
}
