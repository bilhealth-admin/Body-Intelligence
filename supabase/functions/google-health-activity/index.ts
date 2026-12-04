import postgres from "npm:postgres@3.4.7";

import { GoogleHealthActivityConnector } from "../_shared/google_health_activity_connector.ts";
import { GoogleHealthEncryptedVault } from "../_shared/google_health_encrypted_vault.ts";
import {
  GoogleHealthPostgresVaultStore,
  type GoogleHealthSqlDatabase,
} from "../_shared/google_health_postgres_vault_store.ts";
import {
  createGoogleHealthQaHandler,
  googleHealthQaAuthenticator,
  loadGoogleHealthQaConfiguration,
} from "../_shared/google_health_qa_handler.ts";

function isolateHandler() {
  const config = loadGoogleHealthQaConfiguration((name) => Deno.env.get(name));
  if (!config) {
    return () =>
      Response.json({ error: "unavailable" }, {
        status: 503,
        headers: { "cache-control": "no-store" },
      });
  }
  const pool = postgres(config.databaseUrl, {
    ssl: { rejectUnauthorized: true },
    prepare: false,
    max: 1,
    connect_timeout: 5,
    idle_timeout: 12,
    connection: { statement_timeout: 5000 },
  });
  const database: GoogleHealthSqlDatabase = {
    async transaction(run) {
      const result = await pool.begin(async (sql) => {
        const value = await run({
          async query(query, args) {
            return await sql.unsafe<Record<string, unknown>[]>(query, [
              ...args,
            ]);
          },
        });
        return { value };
      });
      return result.value;
    },
  };
  const vault = new GoogleHealthEncryptedVault(
    new GoogleHealthPostgresVaultStore(database),
    config.clientId,
    config.vaultKey,
  );
  const connector = new GoogleHealthActivityConnector({
    clientId: config.clientId,
    clientSecret: config.clientSecret,
    redirectUri: config.callbackUrl.href,
  }, vault);
  return createGoogleHealthQaHandler(
    config,
    connector,
    googleHealthQaAuthenticator(config),
  );
}

if (import.meta.main) Deno.serve(isolateHandler());
