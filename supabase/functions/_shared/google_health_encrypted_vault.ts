import type {
  GoogleHealthAuthorization,
  GoogleHealthBinding,
  GoogleHealthCredentialVault,
} from "./google_health_activity_connector.ts";

type StoreKey = readonly string[];

export interface GoogleHealthVaultStore {
  read(key: StoreKey): Promise<
    {
      readonly revision: string;
      readonly bytes: Uint8Array<ArrayBuffer>;
    } | null
  >;
  compareAndSwap(
    key: StoreKey,
    revision: string | null,
    bytes: Uint8Array<ArrayBuffer> | null,
    expireInMs?: number,
  ): Promise<boolean>;
}

const encoder = new TextEncoder();
const decoder = new TextDecoder();

/**
 * Wraps a server-side atomic store with AES-GCM and authenticated account
 * binding. The storage backend sees ciphertext, a namespace and key only.
 * Use a different encryption key and OAuth client in each environment.
 */
export class GoogleHealthEncryptedVault implements GoogleHealthCredentialVault {
  readonly #cryptoKey: Promise<CryptoKey>;

  constructor(
    private readonly storage: GoogleHealthVaultStore,
    private readonly clientId: string,
    key: Uint8Array,
    private readonly now: () => number = Date.now,
  ) {
    if (key.byteLength !== 32 || !clientId) {
      throw new TypeError("Invalid Google Health vault configuration");
    }
    this.#cryptoKey = crypto.subtle.importKey(
      "raw",
      new Uint8Array(key),
      "AES-GCM",
      false,
      ["encrypt", "decrypt"],
    );
  }

  async storeAuthorization(
    accountId: string,
    stateHash: string,
    authorization: GoogleHealthAuthorization,
  ): Promise<void> {
    const key = this.#key(accountId, "state", stateHash);
    const expireIn = authorization.expiresAt - this.now();
    if (
      expireIn <= 0 ||
      !await this.storage.compareAndSwap(
        key,
        null,
        await this.#seal(key, authorization),
        expireIn,
      )
    ) throw new Error("google_health_state_storage_conflict");
  }

  async consumeAuthorization(accountId: string, stateHash: string) {
    const key = this.#key(accountId, "state", stateHash);
    const entry = await this.storage.read(key);
    if (
      !entry || !await this.storage.compareAndSwap(key, entry.revision, null)
    ) return null;
    return await this.#open<GoogleHealthAuthorization>(key, entry.bytes);
  }

  async getBinding(accountId: string) {
    const key = this.#key(accountId, "grant");
    const entry = await this.storage.read(key);
    return entry
      ? await this.#open<GoogleHealthBinding>(key, entry.bytes)
      : null;
  }

  async compareAndSwapBinding(
    accountId: string,
    expectedVersion: string | null,
    binding: GoogleHealthBinding,
  ) {
    const key = this.#key(accountId, "grant");
    const entry = await this.storage.read(key);
    const current = entry
      ? await this.#open<GoogleHealthBinding>(key, entry.bytes)
      : null;
    if ((current?.version ?? null) !== expectedVersion) return false;
    return await this.storage.compareAndSwap(
      key,
      entry?.revision ?? null,
      await this.#seal(key, binding),
    );
  }

  #key(accountId: string, kind: "grant" | "state", suffix?: string): StoreKey {
    if (!accountId) throw new TypeError("Missing verified BIL account");
    return [
      "bil-google-health-v1",
      this.clientId,
      accountId,
      kind,
      ...(suffix ? [suffix] : []),
    ];
  }

  async #seal(
    key: StoreKey,
    record: GoogleHealthBinding | GoogleHealthAuthorization,
  ) {
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const ciphertext = new Uint8Array(
      await crypto.subtle.encrypt(
        {
          name: "AES-GCM",
          iv,
          additionalData: encoder.encode(JSON.stringify(key)),
        },
        await this.#cryptoKey,
        encoder.encode(JSON.stringify(record)),
      ),
    );
    const sealed = new Uint8Array(iv.length + ciphertext.length);
    sealed.set(iv);
    sealed.set(ciphertext, iv.length);
    return sealed;
  }

  async #open<T>(key: StoreKey, sealed: Uint8Array<ArrayBuffer>): Promise<T> {
    if (sealed.byteLength < 28) throw new Error("google_health_vault_invalid");
    try {
      const cleartext = await crypto.subtle.decrypt(
        {
          name: "AES-GCM",
          iv: sealed.subarray(0, 12),
          additionalData: encoder.encode(JSON.stringify(key)),
        },
        await this.#cryptoKey,
        sealed.subarray(12),
      );
      return JSON.parse(decoder.decode(cleartext)) as T;
    } catch {
      throw new Error("google_health_vault_invalid");
    }
  }
}
