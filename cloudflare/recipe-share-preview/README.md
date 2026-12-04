# Isolated recipe share preview

This Worker serves a read-only bilingual recipe at `/recipe-share/<token>`. A valid token has exactly 43 base64url characters. The Worker passes only the token and `action: "resolve"` to the private resolver. The browser receives the recipe name, serving count, ingredient quantities, steps and measured cooked weight where available. Opening a link does not save a recipe or add food to a diary.

The checked-in configuration has no domain, service binding or enabled preview URL. The existing site and its production Worker have separate entry points.

## Private integration

- Set `PREVIEW_ORIGIN` to the approved isolated HTTPS website origin used by the recipient build. Use a canonical origin without a trailing slash. The BIL production website and production Supabase host are rejected.
- Bind `RECIPE_SHARE_RESOLVER` to an authorized private resolver service. The binding receives `POST /functions/v1/recipe-share-v1` and forwards only `{action:"resolve",token}` to the isolated backend. The internal `resolver.invalid` address names a request sent through the binding. The preview does not perform public DNS fetches or require end-user credentials. The binding must point to the same isolated project as the mobile build.
- The library button uses the non-secret `bil://recipes` route. Recipients can paste the HTTPS link in My Recipes. Test direct opening only after App Links and Universal Links are verified for the isolated origin and signed test build.
- The Google Play link follows the public BIL download page. Supply `APPLE_STORE_URL` only for a verified BIL listing. Without it, the iOS action opens BIL support. A recipient can explicitly copy the original link and return after installation. When clipboard access fails, the page selects the link for manual copying.
- Apply private access and disable request-path logging at the actual host or reverse proxy. The token is a bearer capability in the request path. The Worker contains no analytics, sets no cookies, and returns no-store, no-referrer and no-index headers for content and errors. A revoked or expired link returns the same generic unavailable page on a fresh request.
- The isolated backend authorizes a link for 30 days from creation. In the isolated environment, validate a trusted scheduled runner calling `public.bil_recipe_share_purge_expired_v1()` with the service role. The operation clears up to 250 retired recipe payloads per default batch and returns only a count. Set a schedule and verify backlog clearance before enabling the preview origin. Access closes at the recorded expiry even if cleanup has not run yet. No scheduler or schedule is enabled by this Worker.

Run `node --test cloudflare/recipe-share-preview/preview.test.mjs` from the repository root for isolated contract and rendering checks.
