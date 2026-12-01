import assert from "node:assert/strict";

import { handleAccountDeletion } from "./account_deletion_worker.ts";

const ownerA = "10000000-0000-4000-8000-000000000001";
const ownerB = "10000000-0000-4000-8000-000000000002";
const requestA = "20000000-0000-4000-8000-000000000001";
const requestB = "20000000-0000-4000-8000-000000000002";
const internalSecret = "fixture-scheduler-secret";

type Row = {
  id: string;
  user_id: string;
  status: "pending" | "processing";
  processing_started_at: string | null;
  failure_code?: string | null;
};

function staleRequest(id: string, user_id: string): Row {
  return {
    id,
    user_id,
    status: "processing",
    processing_started_at: "2000-01-01T00:00:00.000Z",
  };
}

async function withFixture(
  run: (fixture: ReturnType<typeof createFixture>) => Promise<void>,
) {
  const fixture = createFixture();
  const server = Deno.serve(
    { hostname: "127.0.0.1", port: 0, onListen() {} },
    fixture.respond,
  );
  const settings = {
    SUPABASE_URL: `http://127.0.0.1:${(server.addr as Deno.NetAddr).port}`,
    SUPABASE_SERVICE_ROLE_KEY: "fixture-service-key",
    BIL_INTERNAL_DELETION_SECRET: internalSecret,
  };
  const original = Object.keys(settings).map((key) =>
    [key, Deno.env.get(key)] as const
  );
  try {
    for (const [key, value] of Object.entries(settings)) {
      Deno.env.set(key, value);
    }
    await run(fixture);
  } finally {
    for (const [key, value] of original) {
      if (value === undefined) Deno.env.delete(key);
      else Deno.env.set(key, value);
    }
    await server.shutdown();
  }
}

function createFixture() {
  const rows = [staleRequest(requestA, ownerA), staleRequest(requestB, ownerB)];
  const files = new Set([`${ownerA}/cover.webp`, `${ownerB}/cover.webp`]);
  const deletedUsers: string[] = [];
  const calls: string[] = [];
  let failStorage = false;

  return {
    rows,
    files,
    deletedUsers,
    calls,
    failStorageOnce() {
      failStorage = true;
    },
    async respond(request: Request) {
      const { pathname, searchParams } = new URL(request.url);
      calls.push(`${request.method} ${pathname}`);
      if (request.method === "GET" && pathname === "/auth/v1/user") {
        if (request.headers.get("authorization") === "Bearer owner-a-token") {
          return Response.json({ id: ownerA });
        }
        return Response.json({ message: "Invalid token" }, { status: 401 });
      }
      if (
        request.method === "GET" && pathname.startsWith("/auth/v1/admin/users/")
      ) {
        const id = pathname.split("/").at(-1)!;
        return Response.json({ id });
      }
      if (pathname === "/rest/v1/bil_account_deletion_requests") {
        const matched = rows.filter((row) =>
          ["id", "user_id", "status"].every((field) =>
            !searchParams.has(field) ||
            searchParams.get(field) === `eq.${row[field as keyof Row]}`
          ) && (!searchParams.has("processing_started_at") ||
            (row.processing_started_at !== null &&
              row.processing_started_at <
                searchParams.get("processing_started_at")!.slice(3)))
        );
        if (request.method === "PATCH") {
          const patch = await request.json();
          for (const row of matched) Object.assign(row, patch);
          if (!searchParams.has("select")) {
            return new Response(null, { status: 204 });
          }
        }
        return request.headers.get("accept") ===
            "application/vnd.pgrst.object+json"
          ? Response.json(matched[0] ?? null)
          : Response.json(matched);
      }
      if (pathname === "/rest/v1/rpc/bil_read_apple_sign_in_credential") {
        return Response.json(null);
      }
      if (pathname.startsWith("/storage/v1/object/list/")) {
        const { prefix } = await request.json();
        const entries = pathname.endsWith("/community-circle-media")
          ? [...files].filter((file) => file.startsWith(`${prefix}/`)).map((
            file,
          ) => ({
            id: file,
            name: file.slice(prefix.length + 1),
            metadata: { size: 1 },
          }))
          : [];
        return Response.json(entries);
      }
      if (
        request.method === "DELETE" &&
        pathname === "/storage/v1/object/community-circle-media"
      ) {
        const { prefixes } = await request.json();
        if (failStorage) {
          failStorage = false;
          return Response.json({ message: "Fixture failure" }, { status: 503 });
        }
        for (const file of prefixes) files.delete(file);
        return Response.json([]);
      }
      if (
        request.method === "DELETE" &&
        pathname.startsWith("/auth/v1/admin/users/")
      ) {
        const id = pathname.split("/").at(-1)!;
        assert.equal(
          [...files].some((file) => file.startsWith(`${id}/`)),
          false,
        );
        deletedUsers.push(id);
        return Response.json({ id });
      }
      throw new Error(
        `Unexpected fixture route: ${request.method} ${pathname}`,
      );
    },
  };
}

function deleteRequest(id?: string, internal = false) {
  return handleAccountDeletion(
    new Request("https://fixture.invalid/account-data-deletion", {
      method: "POST",
      headers: internal
        ? { "x-bil-deletion-secret": internalSecret }
        : { authorization: "Bearer owner-a-token" },
      body: JSON.stringify(id ? { request_id: id } : {}),
    }),
  );
}

Deno.test("explicit foreign request leaves both accounts' stale claims unchanged", async () => {
  await withFixture(async ({ rows, calls }) => {
    const before = structuredClone(rows);
    const result = await deleteRequest(requestB);
    assert.equal(result.status, 404);
    assert.deepEqual(await result.json(), {
      error: "deletion_request_not_found",
    });
    assert.deepEqual(rows, before);
    assert.equal(calls.some((call) => call.startsWith("DELETE")), false);
  });
});

Deno.test("owner retry cleans storage before deleting Auth and preserves the other owner", async () => {
  await withFixture(async ({ rows, files, deletedUsers, failStorageOnce }) => {
    const otherBefore = structuredClone(rows[1]);
    failStorageOnce();
    const failure = await deleteRequest();
    assert.equal(failure.status, 503);
    assert.equal((await failure.json()).error, "storage_cleanup_failed");
    assert.equal(rows[0].status, "pending");
    assert.deepEqual(deletedUsers, []);
    const success = await deleteRequest(requestA);
    assert.equal(success.status, 200);
    assert.deepEqual(await success.json(), {
      status: "completed",
      request_id: requestA,
      removed_storage_objects: 1,
    });
    assert.deepEqual(deletedUsers, [ownerA]);
    assert.deepEqual([...files], [`${ownerB}/cover.webp`]);
    assert.deepEqual(rows[1], otherBefore);
  });
});

Deno.test("scheduler keeps global stale recovery and processes the pending batch", async () => {
  await withFixture(async ({ files, deletedUsers }) => {
    const result = await deleteRequest(undefined, true);
    assert.equal(result.status, 200);
    assert.deepEqual(await result.json(), {
      processed: 2,
      completed: 2,
      failed: 0,
      skipped: 0,
      removed_storage_objects: 2,
    });
    assert.deepEqual(deletedUsers, [ownerA, ownerB]);
    assert.equal(files.size, 0);
  });
});
