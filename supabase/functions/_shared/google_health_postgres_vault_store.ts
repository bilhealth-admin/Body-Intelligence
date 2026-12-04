import type {
  GoogleHealthVaultStore,
} from "./google_health_encrypted_vault.ts";

export interface GoogleHealthSqlSession {
  query(query: string, args: readonly string[]): Promise<readonly SqlRow[]>;
}

export interface GoogleHealthSqlDatabase {
  transaction<T>(
    run: (session: GoogleHealthSqlSession) => Promise<T>,
  ): Promise<T>;
}

type SqlRow = Record<string, unknown>;
type VaultKey = readonly string[];
type VaultAddress = readonly [string, string, string, string];

const ownerPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const statePattern = /^[a-zA-Z0-9_-]{43}$/;

export class GoogleHealthPostgresVaultStore implements GoogleHealthVaultStore {
  constructor(private readonly database: GoogleHealthSqlDatabase) {}

  async read(key: VaultKey) {
    return await this.#withOwner(key, async (sql, address) => {
      const [row] = await sql.query(
        "select revision::text, encode(sealed, 'base64') as sealed " +
          "from bil_google_health_private.vault " +
          "where owner_id = $1::uuid and client_id = $2 and kind = $3 " +
          "and state_hash = $4 and (expires_at is null or expires_at > statement_timestamp())",
        address,
      );
      if (!row) return null;
      if (typeof row.revision !== "string" || typeof row.sealed !== "string") {
        throw new Error("google_health_vault_invalid_row");
      }
      return {
        revision: row.revision,
        bytes: Uint8Array.from(atob(row.sealed), (c) => c.charCodeAt(0)),
      };
    });
  }

  async compareAndSwap(
    key: VaultKey,
    revision: string | null,
    bytes: Uint8Array<ArrayBuffer> | null,
    expireInMs?: number,
  ) {
    if (revision !== null && !ownerPattern.test(revision)) {
      throw new TypeError("Invalid Google Health vault revision");
    }
    if (
      expireInMs !== undefined &&
      (!Number.isSafeInteger(expireInMs) || expireInMs < 1 ||
        expireInMs > 600_000)
    ) throw new TypeError("Invalid Google Health vault expiry");
    return await this.#withOwner(key, async (sql, address) => {
      if (bytes === null) {
        if (revision === null) return false;
        return (await sql.query(
          "delete from bil_google_health_private.vault " +
            "where owner_id = $1::uuid and client_id = $2 and kind = $3 " +
            "and state_hash = $4 and revision = $5::uuid " +
            "and (expires_at is null or expires_at > statement_timestamp()) " +
            "returning revision",
          [...address, revision],
        )).length === 1;
      }
      const isState = address[2] === "state";
      if (
        bytes.byteLength < 28 || bytes.byteLength > 65_536 ||
        isState !== (expireInMs !== undefined) ||
        (isState && revision !== null)
      ) throw new TypeError("Invalid Google Health vault payload");

      if (revision === null) {
        if (isState) {
          // Remove abandoned attempts for this owner as links are renewed.
          await sql.query(
            "delete from bil_google_health_private.vault " +
              "where owner_id = $1::uuid and client_id = $2 " +
              "and kind = 'state' and expires_at <= statement_timestamp()",
            address.slice(0, 2),
          );
        }
        return (await sql.query(
          "insert into bil_google_health_private.vault " +
            "(owner_id, client_id, kind, state_hash, sealed, expires_at) " +
            "values ($1::uuid, $2, $3, $4, decode($5, 'base64'), " +
            "case when $3 = 'state' then statement_timestamp() + " +
            "$6::bigint * interval '1 millisecond' else null end) " +
            "on conflict do nothing returning revision",
          [...address, encodeBase64(bytes), String(expireInMs ?? 0)],
        )).length === 1;
      }
      return (await sql.query(
        "update bil_google_health_private.vault set sealed = decode($5, 'base64'), " +
          "revision = gen_random_uuid() where owner_id = $1::uuid " +
          "and client_id = $2 and kind = $3 and state_hash = $4 " +
          "and expires_at is null and revision = $6::uuid returning revision",
        [...address, encodeBase64(bytes), revision],
      )).length === 1;
    });
  }

  async #withOwner<T>(
    key: VaultKey,
    run: (sql: GoogleHealthSqlSession, address: VaultAddress) => Promise<T>,
  ) {
    const [namespace, client, owner, kind, state = ""] = key;
    if (
      namespace !== "bil-google-health-v1" ||
      !client || client.length > 255 || !ownerPattern.test(owner) ||
      !(kind === "grant" && key.length === 4 ||
        kind === "state" && key.length === 5 && statePattern.test(state))
    ) throw new TypeError("Invalid Google Health vault key");
    return await this.database.transaction(async (sql) => {
      await sql.query(
        "select set_config('bil.google_health_owner', $1, true)",
        [owner],
      );
      return await run(sql, [owner, client, kind, state]);
    });
  }
}

function encodeBase64(bytes: Uint8Array): string {
  let binary = "";
  for (let offset = 0; offset < bytes.length; offset += 8192) {
    binary += String.fromCharCode(...bytes.subarray(offset, offset + 8192));
  }
  return btoa(binary);
}
