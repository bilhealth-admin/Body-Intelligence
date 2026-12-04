// @ts-ignore Deno URL import, as in the existing Supabase Edge Functions.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  createNutritionLabelServingHandler,
  type LabelServingDependencies,
} from "./adapters.ts";
import { createGeminiLabelExtractor } from "./gemini.ts";

const sessionOptions = {
  autoRefreshToken: false,
  detectSessionInUrl: false,
  persistSession: false,
};

function createDependencies(): LabelServingDependencies | null {
  const env = (name: string) => Deno.env.get(name);
  const url = env("SUPABASE_URL");
  const anonKey = env("SUPABASE_ANON_KEY");
  const serviceKey = env("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anonKey || !serviceKey) return null;

  const admin = createClient(url, serviceKey, { auth: sessionOptions });
  return {
    authenticateToken: async (token, signal) => {
      const scopedFetch: typeof fetch = (input, init) => {
        const callerSignal = init?.signal ??
          (input instanceof Request ? input.signal : null);
        return fetch(input, {
          ...init,
          signal: callerSignal
            ? AbortSignal.any([callerSignal, signal])
            : signal,
        });
      };
      const auth = createClient(url, anonKey, {
        auth: sessionOptions,
        global: { fetch: scopedFetch },
      });
      const { data, error } = await auth.auth.getUser(token);
      if (error) {
        if (
          error.status === 400 || error.status === 401 || error.status === 403
        ) return null;
        throw new Error("label_auth_unavailable");
      }
      return data.user?.id ?? null;
    },
    rpc: async (name, supplied, signal) => {
      const call = admin.rpc(name, supplied);
      const { data, error } = await (signal ? call.abortSignal(signal) : call);
      return { data, error };
    },
    extractWithGemini: createGeminiLabelExtractor(env),
  };
}

function configuredHandler() {
  try {
    return createNutritionLabelServingHandler(createDependencies());
  } catch {
    return createNutritionLabelServingHandler(null);
  }
}

Deno.serve(configuredHandler());
