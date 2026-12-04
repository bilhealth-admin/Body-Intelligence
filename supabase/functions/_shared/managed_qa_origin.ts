// Keep aligned with AppEnvironment.approvedManagedOrigin in the Flutter client.
export function isBilIsolatedQaOrigin(origin: string): boolean {
  return origin.replace(/\/$/, "") ===
    "https://tkwtnoycdelthnxwtpdo.supabase.co";
}
