import { createClient } from "npm:@supabase/supabase-js@2.112.3";
import {
  createRecipeShareHandler,
  isIsolatedRecipeShareOrigin,
  recipeShareResponse,
} from "./handler.ts";

const url = Deno.env.get("SUPABASE_URL");
const isolatedUrl = Deno.env.get("BIL_RECIPE_SHARE_ISOLATED_SUPABASE_URL");
const anon = Deno.env.get("SUPABASE_ANON_KEY");
const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");

if (
  Deno.env.get("BIL_RECIPE_SHARE_ISOLATED_ENABLED") !== "true" ||
  !isIsolatedRecipeShareOrigin(url, isolatedUrl) || !anon || !service
) {
  Deno.serve(() =>
    recipeShareResponse(404, { error: "recipe_share_not_found" })
  );
} else {
  const options = { auth: { persistSession: false, autoRefreshToken: false } };
  const auth = createClient(url, anon, options);
  const admin = createClient(url, service, options);
  Deno.serve(createRecipeShareHandler({
    authenticatedOwner: async (jwt) => {
      const { data, error } = await auth.auth.getUser(jwt);
      if (error || !data.user || data.user.is_anonymous) return null;
      return data.user.id;
    },
    create: async (owner, request, token, recipe) =>
      await admin.rpc("bil_recipe_share_create_v1", {
        p_owner: owner,
        p_request: request,
        p_token: token,
        p_recipe: recipe,
      }),
    resolve: async (token) =>
      await admin.rpc("bil_recipe_share_resolve_v1", { p_token: token }),
    list: async (owner, after) =>
      await admin.rpc("bil_recipe_share_list_v1", {
        p_owner: owner,
        p_after: after,
      }),
    revoke: async (owner, id) =>
      await admin.rpc("bil_recipe_share_revoke_v1", {
        p_owner: owner,
        p_id: id,
      }),
  }));
}
