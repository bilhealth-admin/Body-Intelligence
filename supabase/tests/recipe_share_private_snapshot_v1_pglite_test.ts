import { PGlite } from "npm:@electric-sql/pglite@0.3.15";
import { assertEquals, assertRejects } from "jsr:@std/assert@1.0.14";
import previewWorker from "../../cloudflare/recipe-share-preview/worker.mjs";
import { createRecipeShareHandler } from "../functions/recipe-share-v1/handler.ts";

const owner = "25110000-0000-4000-8000-000000000001";
const other = "25110000-0000-4000-8000-000000000002";
const request = "25110000-0000-4000-8000-000000000100";
const token = "A".repeat(42) + "Q";
const otherToken = "B".repeat(42) + "A";
const recipe = {
  name: "Skillet beans",
  servings: 4,
  cookedWeightGrams: 1200,
  prepMinutes: 10,
  cookMinutes: 15,
  ingredients: [
    { name: "Beans", quantity: 500, unit: "g", sourceRecordId: "usda:173744" },
  ],
  steps: ["Simmer the beans."],
  sourceUrl: "https://example.invalid/recipe",
  nutrition: {
    caloriesKcal: 240,
    proteinG: 14,
    carbohydrateG: 45,
    fatG: 2,
    additionalNutrients: { vitaminA: null },
    provenance: {
      source: "Synthetic catalog",
      recordId: "synthetic@1",
      verifiedAt: "2026-11-01T12:00:00Z",
    },
  },
};

async function fixture() {
  const db = new PGlite();
  await db.exec(`
    create role anon;
    create role authenticated;
    create role service_role;
    create schema auth;
    create table auth.users (id uuid primary key);
    grant usage on schema public to anon, authenticated, service_role;
  `);
  await db.exec(
    await Deno.readTextFile(
      new URL(
        "../migrations/20261128133130_bil_recipe_share_private_snapshot_v1.sql",
        import.meta.url,
      ),
    ),
  );
  await db.query("insert into auth.users (id) values ($1), ($2)", [
    owner,
    other,
  ]);
  return db;
}

async function create(
  db: PGlite,
  payload: unknown = recipe,
  key: string | null = token,
  actor: string = owner,
  operationId: string = request,
) {
  return (await db.query<{ id: string }>(
    "select public.bil_recipe_share_create_v1($1, $2, $3, $4::jsonb) as id",
    [
      actor,
      operationId,
      key,
      payload === null ? null : JSON.stringify(payload),
    ],
  )).rows[0].id;
}

async function resolve(db: PGlite, key: string) {
  return (await db.query<{ recipe: unknown }>(
    "select public.bil_recipe_share_resolve_v1($1) as recipe",
    [key],
  )).rows[0].recipe;
}

async function revoke(db: PGlite, actor: string, id: string) {
  return (await db.query<{ revoked: boolean }>(
    "select public.bil_recipe_share_revoke_v1($1, $2) as revoked",
    [actor, id],
  )).rows[0].revoked;
}

async function list(db: PGlite, actor: string, after: string | null = null) {
  return (await db.query<{
    page: {
      shares: {
        id: string;
        name: string;
        createdAt: string;
        expiresAt: string;
      }[];
      next: string | null;
    };
  }>(
    "select public.bil_recipe_share_list_v1($1, $2) as page",
    [actor, after],
  )).rows[0].page;
}

Deno.test("owner retry is idempotent and revocation removes future access and payload", async () => {
  const db = await fixture();
  try {
    await db.exec("set role service_role");
    const id = await create(db);
    assertEquals(await create(db), id);
    assertEquals(await resolve(db, token), recipe);
    assertEquals(await resolve(db, otherToken), null);
    assertEquals(await resolve(db, token.toLowerCase()), null);
    await assertRejects(() => create(db, { ...recipe, name: "Changed" }));
    await assertRejects(() => create(db, recipe, otherToken));
    assertEquals(await revoke(db, other, id), false);
    assertEquals(await resolve(db, token), recipe);
    assertEquals(await revoke(db, owner, id), true);
    assertEquals(await revoke(db, owner, id), true);
    assertEquals(await resolve(db, token), null);
    await assertRejects(() => create(db));
    const state = (await db.query<{ erased: boolean; hashed: boolean }>(
      `
      select recipe is null as erased,
        token_sha256 = sha256(convert_to($1, 'UTF8')) as hashed
      from bil_recipe_share_private.snapshots
    `,
      [token],
    )).rows;
    assertEquals(state, [{ erased: true, hashed: true }]);
    await db.exec("reset role");
    await db.query("delete from auth.users where id = $1", [owner]);
    assertEquals(
      (await db.query("select 1 from bil_recipe_share_private.snapshots")).rows
        .length,
      0,
    );
  } finally {
    await db.close();
  }
});

Deno.test("anon and authenticated have no direct table or RPC access", async () => {
  const db = await fixture();
  try {
    await db.exec("set role service_role");
    const id = await create(db);
    for (const actor of ["anon", "authenticated"]) {
      await db.exec(`reset role; set role ${actor}`);
      await assertRejects(() => create(db), Error, "permission denied");
      await assertRejects(() => resolve(db, token), Error, "permission denied");
      await assertRejects(
        () => revoke(db, owner, id),
        Error,
        "permission denied",
      );
      await assertRejects(
        () => list(db, owner),
        Error,
        "permission denied",
      );
      await assertRejects(
        () => db.query("select public.bil_recipe_share_purge_expired_v1(1)"),
        Error,
        "permission denied",
      );
      await assertRejects(
        () => db.query("select * from bil_recipe_share_private.snapshots"),
        Error,
        "permission denied",
      );
    }
  } finally {
    await db.close();
  }
});

Deno.test("owner can paginate and revoke without the original share token", async () => {
  const db = await fixture();
  try {
    await db.exec("set role service_role");
    await db.query(
      `
      insert into bil_recipe_share_private.snapshots (
        owner_id, request_id, token_sha256, recipe
      )
      select $1::uuid, gen_random_uuid(), sha256(convert_to(n::text, 'UTF8')),
        $2::jsonb
      from generate_series(1, 51) as n
    `,
      [owner, JSON.stringify(recipe)],
    );
    const first = await list(db, owner);
    assertEquals(first.shares.length, 50);
    assertEquals(first.shares.at(-1)?.id, first.next);
    assertEquals(Object.keys(first.shares[0]).sort(), [
      "createdAt",
      "expiresAt",
      "id",
      "name",
    ]);
    assertEquals(await list(db, other), { shares: [], next: null });
    await assertRejects(() => list(db, other, first.next));
    if (!first.next) throw new Error("expected next cursor");
    assertEquals(await revoke(db, owner, first.next), true);
    const second = await list(db, owner, first.next);
    assertEquals(second.shares.length, 1);
    assertEquals(second.next, null);
    assertEquals(
      first.shares.some((row) => row.id === second.shares[0].id),
      false,
    );
  } finally {
    await db.close();
  }
});

Deno.test("a 30-day link closes at its exact deadline, purge retains replay tombstones and account removal isolates other owners", async () => {
  const db = await fixture();
  try {
    await db.exec("set role service_role");
    const id = await create(db);
    const live = await create(
      db,
      { ...recipe, name: "Other tenant recipe" },
      otherToken,
      other,
    );
    const nextRequest = "25110000-0000-4000-8000-000000000101";
    const nextToken = "C".repeat(42) + "A";
    const secondDue = await create(db, recipe, nextToken, owner, nextRequest);
    const initial = await list(db, owner);
    const first = initial.shares.find((share) => share.id === id)!;
    assertEquals(
      Date.parse(first.expiresAt) - Date.parse(first.createdAt),
      30 * 86400000,
    );
    assertEquals(await create(db), id);
    assertEquals(
      (await list(db, owner)).shares.find((share) => share.id === id),
      first,
    );
    // Move only the synthetic timestamps to an exact deadline in this local
    // fixture. The normal service role cannot rewrite a link's lifetime.
    await assertRejects(
      () =>
        db.query(
          "update bil_recipe_share_private.snapshots set expires_at = statement_timestamp() where id = $1",
          [id],
        ),
      Error,
      "permission denied",
    );
    await db.exec("reset role");
    await db.query(
      `update bil_recipe_share_private.snapshots
       set created_at = statement_timestamp() - interval '720 hours',
           expires_at = statement_timestamp()
       where id in ($1, $2)`,
      [id, secondDue],
    );
    await db.exec("set role service_role");
    assertEquals(await resolve(db, token), null);
    assertEquals(await resolve(db, nextToken), null);
    assertEquals((await list(db, owner)).shares, []);
    assertEquals((await list(db, other)).shares.map((share) => share.id), [
      live,
    ]);
    assertEquals(await revoke(db, other, id), false);
    await assertRejects(
      () => create(db),
      Error,
      "recipe share request retired",
    );
    await assertRejects(
      () => create(db, recipe, "m".repeat(43)),
      Error,
      "recipe share request already used",
    );
    await assertRejects(
      () => create(db, recipe, token, other),
      Error,
      "recipe share request already used",
    );
    await assertRejects(() =>
      db.query("select public.bil_recipe_share_purge_expired_v1(0)")
    );
    const purge = async () =>
      (await db.query<{ removed: number }>(
        "select public.bil_recipe_share_purge_expired_v1(1) as removed",
      )).rows[0].removed;
    assertEquals(await purge(), 1);
    assertEquals(
      (await db.query(
        "select id from bil_recipe_share_private.snapshots where recipe is null",
      )).rows.length,
      1,
    );
    assertEquals(await purge(), 1);
    assertEquals(await purge(), 0);
    const erased = (await db.query<{ erased: boolean }>(
      "select recipe is null as erased from bil_recipe_share_private.snapshots where id = $1",
      [id],
    )).rows[0];
    assertEquals(erased, { erased: true });
    await assertRejects(
      () => create(db),
      Error,
      "recipe share request retired",
    );
    await assertRejects(
      () => create(db, recipe, nextToken, owner, nextRequest),
      Error,
      "recipe share request retired",
    );
    assertEquals(await revoke(db, owner, id), true);
    assertEquals((await list(db, other)).shares.map((share) => share.id), [
      live,
    ]);
    if (await resolve(db, otherToken) == null) {
      throw new Error("live tenant lost its recipe");
    }
    // Deleting the actual account removes its still-active capability, while
    // the previous owner's independent tombstone is left alone.
    await db.exec("reset role");
    await db.query("delete from auth.users where id = $1", [other]);
    await db.exec("set role service_role");
    assertEquals(await resolve(db, otherToken), null);
    assertEquals(
      (await db.query<{ count: number }>(
        "select count(*)::integer as count from bil_recipe_share_private.snapshots where owner_id = $1",
        [owner],
      )).rows,
      [{ count: 2 }],
    );
  } finally {
    await db.close();
  }
});

Deno.test("actual web preview uses the same immutable database snapshot and honors owner revocation", async () => {
  const db = await fixture();
  try {
    await db.exec("set role service_role");
    const handler = createRecipeShareHandler({
      authenticatedOwner: (jwt) =>
        Promise.resolve(
          jwt === "owner-session"
            ? owner
            : jwt === "other-session"
            ? other
            : null,
        ),
      create: async (actor, operationId, key, payload) => ({
        data: (await db.query<{ id: string }>(
          "select public.bil_recipe_share_create_v1($1, $2, $3, $4::jsonb) as id",
          [actor, operationId, key, JSON.stringify(payload)],
        )).rows[0].id,
        error: null,
      }),
      resolve: async (key) => ({ data: await resolve(db, key), error: null }),
      list: async (actor, cursor) => ({
        data: await list(db, actor, cursor),
        error: null,
      }),
      revoke: async (actor, id) => ({
        data: await revoke(db, actor, id),
        error: null,
      }),
    });
    const send = (body: Record<string, unknown>, session: string) =>
      handler(
        new Request("https://resolver.invalid/functions/v1/recipe-share-v1", {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${session}`,
          },
          body: JSON.stringify(body),
        }),
      );
    const createResponse = await send(
      { action: "create", requestId: request, token, recipe },
      "owner-session",
    );
    assertEquals(createResponse.status, 200);
    const { id } = await createResponse.json();
    const previewOrigin = "https://bil-recipe-preview.example.invalid";
    const preview = () =>
      previewWorker.fetch(
        new Request(`${previewOrigin}/recipe-share/${token}`),
        {
          PREVIEW_ORIGIN: previewOrigin,
          RECIPE_SHARE_RESOLVER: { fetch: handler },
        },
      );
    const before = await preview();
    assertEquals(before.status, 200);
    const beforeBody = await before.text();
    if (
      !beforeBody.includes("Skillet beans") ||
      !beforeBody.includes('"cookedWeightGrams":1200')
    ) {
      throw new Error("preview omitted the shared immutable recipe");
    }
    if (beforeBody.includes(owner) || beforeBody.includes(token)) {
      throw new Error("preview disclosed account or capability");
    }
    const foreign = await send({ action: "revoke", id }, "other-session");
    assertEquals(foreign.status, 404);
    assertEquals(await (await preview()).text(), beforeBody);
    const revoked = await send({ action: "revoke", id }, "owner-session");
    assertEquals(revoked.status, 200);
    const after = await preview();
    assertEquals(after.status, 404);
    const revokedBody = await after.text();
    if (revokedBody.includes("Skillet beans")) {
      throw new Error("revoked recipe still appears");
    }
    const expiringToken = "C".repeat(42) + "M";
    const expiryId = await create(
      db,
      recipe,
      expiringToken,
      owner,
      "25110000-0000-4000-8000-000000000105",
    );
    await db.exec("reset role");
    await db.query(
      `update bil_recipe_share_private.snapshots
       set created_at = statement_timestamp() - interval '720 hours',
           expires_at = statement_timestamp() where id = $1`,
      [expiryId],
    );
    await db.exec("set role service_role");
    const expired = await previewWorker.fetch(
      new Request(`${previewOrigin}/recipe-share/${expiringToken}`),
      {
        PREVIEW_ORIGIN: previewOrigin,
        RECIPE_SHARE_RESOLVER: { fetch: handler },
      },
    );
    assertEquals(expired.status, 404);
    assertEquals(await expired.text(), revokedBody);
    assertEquals(
      expired.headers.get("Cache-Control"),
      "private, no-store, max-age=0",
    );
  } finally {
    await db.close();
  }
});

Deno.test("export boundary rejects diary data, identifiers, invalid measures and malformed tokens", async () => {
  const db = await fixture();
  try {
    await db.exec("set role service_role");
    await assertRejects(() => create(db, recipe, "short"));
    await assertRejects(() => create(db, recipe, null));
    for (
      const payload of [
        null,
        "not a recipe",
        { ...recipe, ownerId: owner },
        { ...recipe, dailyLog: { calories: 240 } },
        { ...recipe, cookedWeightGrams: 0 },
        {
          ...recipe,
          ingredients: [{
            ...recipe.ingredients[0],
            sourceRecordId: "local:secret",
          }],
        },
        {
          ...recipe,
          ingredients: [{ ...recipe.ingredients[0], portionHistory: [240] }],
        },
        {
          ...recipe,
          ingredients: [{ ...recipe.ingredients[0], quantity: "2" }],
        },
        {
          ...recipe,
          sourceUrl: "https://example.invalid/path?access_token=private-value",
        },
        { ...recipe, nutrition: true },
        { ...recipe, nutrition: { ...recipe.nutrition, caloriesKcal: -1 } },
        { ...recipe, nutrition: { ...recipe.nutrition, caloriesKcal: 100001 } },
        {
          ...recipe,
          nutrition: {
            ...recipe.nutrition,
            provenance: {
              ...recipe.nutrition.provenance,
              verifiedAt: "2026-99-99T12:00:00Z",
            },
          },
        },
        {
          ...recipe,
          nutrition: { ...recipe.nutrition, additionalNutrients: { diary: 1 } },
        },
      ]
    ) {
      await assertRejects(() => create(db, payload));
    }
    assertEquals(
      (await db.query("select 1 from bil_recipe_share_private.snapshots")).rows
        .length,
      0,
    );
  } finally {
    await db.close();
  }
});

Deno.test("share backend preserves the full editor step and provenance ranges", async () => {
  const db = await fixture();
  try {
    await db.exec("set role service_role");
    const extended = {
      ...recipe,
      steps: Array.from(
        { length: 100 },
        (_, i) => i === 0 ? "a".repeat(1000) : `Step ${i + 1}`,
      ),
      nutrition: {
        ...recipe.nutrition,
        provenance: {
          ...recipe.nutrition.provenance,
          source: "a".repeat(200),
          recordId: "b".repeat(200),
        },
      },
    };
    await create(db, extended);
    assertEquals(await resolve(db, token), extended);
  } finally {
    await db.close();
  }
});
