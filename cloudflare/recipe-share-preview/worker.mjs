const headers = {
  'Cache-Control': 'private, no-store, max-age=0',
  'CDN-Cache-Control': 'no-store',
  'Referrer-Policy': 'no-referrer',
  'X-Robots-Tag': 'noindex, nofollow, noarchive, nosnippet',
  'X-Frame-Options': 'DENY',
  'X-Content-Type-Options': 'nosniff',
  'Content-Security-Policy': "default-src 'none'; script-src 'self'; style-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'",
  'Permissions-Policy': 'camera=(), microphone=(), geolocation=(), clipboard-write=(self)',
};

function reply(body, status = 200, type = 'text/html; charset=utf-8') {
  return new Response(body, { status, headers: { ...headers, 'Content-Type': type } });
}

function allowedOrigin(raw) {
  if (!raw) return null;
  try {
    const url = new URL(raw);
    if (url.protocol !== 'https:' || url.origin !== raw || url.port ||
        ['www.bilhealth.com', 'bilhealth.com', 'tgmanzhqulksykhslrzb.supabase.co'].includes(url.hostname.replace(/\.$/, ''))) return null;
    return url.origin;
  } catch { return null; }
}

export function tokenFor(raw, origin) {
  if (!allowedOrigin(origin)) return null;
  const prefix = origin + '/recipe-share/';
  if (!raw.startsWith(prefix)) return null;
  const token = raw.slice(prefix.length);
  return token.length === 43 && /^[A-Za-z0-9_-]+$/.test(token) ? token : null;
}

function textField(value, max) {
  return typeof value === 'string' && value.trim().length > 0 && [...value.trim()].length <= max;
}

const units = new Set(['g', 'kg', 'mg', 'ml', 'l', 'tsp', 'tbsp', 'cup', 'piece', 'slice', 'oz']);
// Copy only the recipe fields drawn by the preview, including on future backend revisions.
function previewFields(recipe) {
  if (!recipe || !textField(recipe.name, 120) || !Number.isInteger(recipe.servings) ||
      recipe.servings < 1 || recipe.servings > 100 ||
      !Array.isArray(recipe.ingredients) || !recipe.ingredients.length || recipe.ingredients.length > 100 ||
      !Array.isArray(recipe.steps) || !recipe.steps.length || recipe.steps.length > 100 ||
      !recipe.steps.every(step => textField(step, 1000))) return null;
  const ingredients = [];
  for (const item of recipe.ingredients) {
    if (!item || !textField(item.name, 120) || !units.has(item.unit) ||
        !Number.isFinite(item.quantity) || item.quantity <= 0 || item.quantity > 100000) return null;
    ingredients.push({ name: item.name.trim(), quantity: item.quantity, unit: item.unit });
  }
  const weight = recipe.cookedWeightGrams;
  const measuredWeight = Number.isFinite(weight) && weight >= .001 && weight <= 100000;
  return {
    name: recipe.name.trim(),
    servings: recipe.servings,
    ingredients,
    steps: recipe.steps.map(step => step.trim()),
    ...(measuredWeight ? { cookedWeightGrams: weight } : {}),
  };
}

function appleStoreUrl(raw) {
  try {
    const url = new URL(raw);
    return url.origin === 'https://apps.apple.com' && !url.username && !url.password &&
      !url.search && !url.hash && /\/id[0-9]+\/?$/.test(url.pathname) ? url.href : null;
  } catch { return null; }
}

async function resolveRecipe(binding, token) {
  const response = await binding.fetch(new Request('https://resolver.invalid/functions/v1/recipe-share-v1', {
    method: 'POST', redirect: 'manual', signal: AbortSignal.timeout(8000),
    headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
    body: JSON.stringify({ action: 'resolve', token }),
  }));
  if (response.status !== 200 || !response.headers.get('Content-Type')?.toLowerCase().includes('application/json')) return null;
  const reader = response.body?.getReader();
  if (!reader) return null;
  const decoder = new TextDecoder('utf-8', { fatal: true });
  let size = 0, body = '';
  for (;;) {
    const { value, done } = await reader.read();
    if (done) break;
    size += value.byteLength;
    if (size > 512 * 1024) { await reader.cancel(); return null; }
    body += decoder.decode(value, { stream: true });
  }
  return previewFields(JSON.parse(body + decoder.decode())?.recipe);
}

const unavailable = '<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>BIL</title><main><h1>Recipe unavailable</h1><p>Ask the sender for a new link.</p><p lang="ar" dir="rtl">تعذّر عرض الوصفة. اطلب رابطًا جديدًا من المُرسل.</p></main></html>';

export default {
  async fetch(request, env) {
    const origin = allowedOrigin(env.PREVIEW_ORIGIN);
    const url = new URL(request.url);
    if (request.method !== 'GET' || !origin || url.origin !== origin) return reply(unavailable, 404);
    if (request.url === origin + '/robots.txt') return reply('User-agent: *\nDisallow: /\n', 200, 'text/plain; charset=utf-8');
    const assets = { '/preview.mjs': 'text/javascript', '/preview.css': 'text/css' };
    if (Object.hasOwn(assets, url.pathname) && request.url === origin + url.pathname && env.ASSETS) {
      const asset = await env.ASSETS.fetch(new Request(origin + url.pathname));
      return asset.status === 200 ? reply(asset.body, 200, assets[url.pathname]) : reply(unavailable, 404);
    }
    const token = tokenFor(request.url, origin);
    if (!token || !env.RECIPE_SHARE_RESOLVER) return reply(unavailable, 404);
    let recipe;
    try { recipe = await resolveRecipe(env.RECIPE_SHARE_RESOLVER, token); } catch { /* Generic unavailable page. */ }
    if (!recipe) return reply(unavailable, 404);
    // The inert template is parsed as HTML before JS reads it; escape all HTML delimiters.
    const data = JSON.stringify({ recipe, appleStoreUrl: appleStoreUrl(env.APPLE_STORE_URL) })
      .replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
    return reply(`<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><meta name="robots" content="noindex,nofollow"><title>BIL · Recipe</title><link rel="stylesheet" href="/preview.css"></head><body><main id="preview"></main><noscript>Enable JavaScript to view this recipe. <span lang="ar">فعّل JavaScript لعرض الوصفة.</span></noscript><template id="recipe-data">${data}</template><script type="module" src="/preview.mjs"></script></body></html>`);
  },
};
