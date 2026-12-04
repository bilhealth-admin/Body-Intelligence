import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import worker, { tokenFor } from './worker.mjs';
import { renderPreview } from './assets/preview.mjs';

const origin = 'https://review.example.test';
const token = 'aZ0_-'.repeat(8) + '0_-';
const url = origin + '/recipe-share/' + token;
const recipe = {
  name: '</template><img src=x>', servings: 4,
  ingredients: [{ name: '<b>عدس</b>', quantity: .5, unit: 'cup', private: 'secret ingredient ID' }],
  steps: ['Stir & serve.'], ownerId: 'secret owner ID', sourceUrl: 'https://private.example/file',
};

function responder(result, init, calls = []) {
  return { async fetch(request) {
    calls.push({ request, body: await request.json() });
    return Response.json(result, init);
  } };
}
const get = (uri = url, env = {}, init) =>
  worker.fetch(new Request(uri, init), { PREVIEW_ORIGIN: origin, ...env });

test('capabilities require the configured HTTPS origin and exactly 43 base64url characters', () => {
  assert.equal(tokenFor(url, origin), token);
  for (const bad of [url + '/', url + '?', url + '#', url + '?next=x', url + '#x', url + '=', url.slice(0, -1),
    url.replace('aZ','%61Z'),url.replace('review.', 'other.'),url.replace('https:', 'http:'),
    url.replace('/recipe-share/', '/recipe-share//'),url.replace('aZ','a+'),url.replace('aZ','aü')]) {
    assert.equal(tokenFor(bad, origin), null);
  }
  for (const scope of ['', 'http://review.example.test', origin + '/', origin + ':987',
    'https://bilhealth.com', 'https://www.bilhealth.com', 'https://www.bilhealth.com.',
    'https://tgmanzhqulksykhslrzb.supabase.co']) {
    assert.equal(tokenFor(scope + '/recipe-share/' + token, scope), null);
  }
});

test('all permitted step text fits including a 1000-character step; unsupported units fail closed', async () => {
  const steps = Array.from({ length: 100 }, (_, index) => index === 0 ? 'a'.repeat(1000) : 'Combine.');
  const edge = { ...recipe, name: '🥘'.repeat(60), steps };
  const served = await get(url, { RECIPE_SHARE_RESOLVER: responder({ recipe: edge }) });
  assert.equal(served.status, 200);
  const rejected = { ...recipe, ingredients: [{ name: 'Salt', quantity: 4, unit: 'invented' }] };
  assert.equal((await get(url, { RECIPE_SHARE_RESOLVER: responder({ recipe: rejected }) })).status, 404);
});

test('private response resolves once using only the token and displays allowlisted, escaped fields', async () => {
  const calls = [];
  const result = await get(url, { RECIPE_SHARE_RESOLVER: responder({ recipe, viewer: 'secret sender' }, {}, calls) },
    { headers: { Cookie: 'not-forwarded', Authorization: 'not-forwarded', Referer: 'private' } });
  assert.equal(result.status, 200);
  assert.equal(calls.length, 1);
  assert.deepEqual(calls[0].body, { action: 'resolve', token });
  assert.equal(calls[0].request.method, 'POST');
  assert.equal(calls[0].request.redirect, 'manual');
  assert.equal(new URL(calls[0].request.url).pathname, '/functions/v1/recipe-share-v1');
  for (const key of ['Authorization', 'Cookie', 'Referer']) assert.equal(calls[0].request.headers.get(key), null);
  const html = await result.text();
  assert.match(html, /&lt;\/template&gt;&lt;img src=x&gt;/);
  assert.doesNotMatch(html, /<img|secret|private\.example|Stir & serve/);
  assert.ok(!html.includes(token));
  assert.match(result.headers.get('Cache-Control'), /no-store/);
  assert.equal(result.headers.get('Referrer-Policy'), 'no-referrer');
  assert.match(result.headers.get('X-Robots-Tag'), /noindex/);
  assert.match(result.headers.get('Content-Security-Policy'), /default-src 'none'/);
});

test('measured cooked weight is divided by servings and omitted for an unknown weight', async () => {
  const measured = { ...recipe, cookedWeightGrams: 1200 };
  const response = await get(url, { RECIPE_SHARE_RESOLVER: responder({ recipe: measured }) });
  assert.match(await response.text(), /"cookedWeightGrams":1200/);
  const { nodes } = draw('en', undefined, { recipe: measured });
  assert.ok(nodes.some(node => node.textContent === 'Cooked weight per serving · 300 g'));
  const unknown = await get(url, {
    RECIPE_SHARE_RESOLVER: responder({ recipe: { ...recipe, cookedWeightGrams: -1 } }),
  });
  assert.doesNotMatch(await unknown.text(), /"cookedWeightGrams"/);
  assert.ok(!draw('en').nodes.some(node => node.textContent?.includes('Cooked weight')));
});

test('malformed, expired, revoked, broken and unconfigured links have the same private 404', async () => {
  const calls = [];
  const binding = responder({ recipe }, {}, calls);
  const results = await Promise.all([
    get(url + '?bad=1', { RECIPE_SHARE_RESOLVER: binding }),
    get(url, { PREVIEW_ORIGIN: '', RECIPE_SHARE_RESOLVER: binding }),
    get(url, { RECIPE_SHARE_RESOLVER: binding }, { method: 'POST' }),
    get(),
    get(url, { RECIPE_SHARE_RESOLVER: responder({ owner: 'secret' }, { status: 404 }) }),
    get(url, { RECIPE_SHARE_RESOLVER: responder({ recipe }, { status: 302,
      headers: { Location: 'https://other.example.invalid/must-not-follow' },
    }) }),
    get(url, { RECIPE_SHARE_RESOLVER: { fetch() { throw new Error('secret'); } } }),
    get(url, { RECIPE_SHARE_RESOLVER: responder({ recipe: { ...recipe, servings: 0 } }) }),
    get(url, { RECIPE_SHARE_RESOLVER: responder({ recipe, extra: 'x'.repeat(512 * 1024) }) }),
  ]);
  const messages = [];
  for (const result of results) {
    assert.equal(result.status, 404);
    assert.equal(result.headers.get('Referrer-Policy'), 'no-referrer');
    assert.match(result.headers.get('Cache-Control'), /no-store/);
    messages.push(await result.text());
  }
  assert.equal(new Set(messages).size, 1);
  assert.equal(calls.length, 0);
  assert.doesNotMatch(messages[0], /secret|ownerId/);
});

test('static assets are exact and private, robots disallows crawling and removed bindings cannot serve the app', async () => {
  const calls = [];
  const assets = { async fetch(request) { calls.push(request.url); return new Response('asset'); } };
  const js = await get(origin + '/preview.mjs', { ASSETS: assets });
  assert.equal(js.status, 200);
  assert.equal(js.headers.get('Content-Type'), 'text/javascript');
  assert.match(js.headers.get('Cache-Control'), /no-store/);
  assert.equal((await get(origin + '/preview.mjs?x=1', { ASSETS: assets })).status, 404);
  assert.equal((await get(origin + '/secret.mjs', { ASSETS: assets })).status, 404);
  assert.deepEqual(calls, [origin + '/preview.mjs']);
  assert.match(await (await get(origin + '/robots.txt')).text(), /Disallow: \//);
  const config = JSON.parse(await readFile(new URL('./wrangler.jsonc', import.meta.url), 'utf8'));
  assert.equal(config.vars.PREVIEW_ORIGIN, '');
  assert.equal(config.workers_dev, false);
  assert.equal(config.preview_urls, false);
  assert.equal(config.observability.enabled, false);
  assert.equal(config.routes, undefined);
  assert.equal(config.services, undefined);
});

class Element {
  children = []; listeners = {}; attributes = {};
  constructor(tag) { this.tag = tag; }
  append(...nodes) { this.children.push(...nodes); }
  replaceChildren(...nodes) { this.children = nodes; }
  setAttribute(key, value) { this.attributes[key] = value; }
  addEventListener(event, callback) { this.listeners[event] = callback; }
  focus() { this.focused = true; }
  select() { this.selected = true; }
  set innerHTML(_) { throw Error('User content must be a text node'); }
}
const flatten = element => [element, ...element.children.flatMap(flatten)];
function draw(locale, clipboard, options = {}) {
  const main = new Element('main');
  const doc = { documentElement: {}, getElementById: () => main, createElement: tag => new Element(tag) };
  renderPreview(doc, { recipe, ...options }, { locale, pageUrl: url, clipboard });
  return { doc, nodes: flatten(main) };
}

test('Arabic and English render inert recipe text, with explicit library opening and token-free store/support links', async () => {
  const stores = await readFile(new URL('../../public_site/community_links.mjs', import.meta.url), 'utf8');
  for (const locale of ['ar-JO', 'en']) {
    const writes = [];
    const { doc, nodes } = draw(locale, { writeText: async value => writes.push(value) });
    assert.equal(doc.documentElement.dir, locale === 'en' ? 'ltr' : 'rtl');
    assert.equal(nodes.find(node => node.tag === 'h1').textContent, recipe.name);
    assert.ok(nodes.some(node => node.tag === 'li' && node.textContent.includes('<b>عدس</b>')));
    assert.ok(!nodes.some(node => node.tag === 'img' || node.tag === 'b'));
    const sharePolicy = locale === 'en' ? /revoke.*30-day expiry.*Copies you save/ : /إلغاء الرابط.*٣٠ يومًا.*تبقى النسخ/;
    assert.ok(nodes.some(node => node.tag === 'p' && sharePolicy.test(node.textContent)));
    const links = nodes.filter(node => node.tag === 'a');
    assert.deepEqual(links.map(link => link.href), ['bil://recipes',
      'https://play.google.com/store/apps/details?id=com.bilhealth.bodyintelligencelog','https://www.bilhealth.com/support']);
    assert.ok(stores.includes(links[1].href));
    assert.match(links[0].textContent, /library|مكتبة/);
    assert.ok(links.every(link => link.rel.includes('noreferrer') && !link.href.includes(token)));
    assert.deepEqual(writes, []);
    await nodes.find(node => node.tag === 'button').listeners.click();
    assert.deepEqual(writes, [url]);
    assert.ok(nodes.find(node => node.attributes.role === 'status').textContent);
  }
});

test('unavailable clipboard offers selected read-only text after the explicit button press', async () => {
  for (const clipboard of [undefined, { writeText: async () => { throw Error('denied'); } }]) {
    const { nodes } = draw('en', clipboard);
    const input = nodes.find(node => node.tag === 'input');
    assert.equal(input.hidden, true);
    assert.equal(input.value, undefined);
    await nodes.find(node => node.tag === 'button').listeners.click();
    assert.equal(input.value, url);
    assert.equal(input.readOnly, true);
    assert.equal(input.hidden, false);
    assert.equal(input.selected, true);
    assert.equal(input.focused, true);
  }
});

test('private capability can be copied as HTTPS and is never sent to an app scheme', async () => {
  const writes = [];
  const { nodes } = draw('ar', { writeText: async value => writes.push(value) });
  const links = nodes.filter(node => node.tag === 'a');
  assert.equal(links[0].href, 'bil://recipes');
  assert.ok(links.every(node => !node.href.includes(token)));
  assert.ok(nodes.some(node => node.textContent?.includes('فتح رابط وصفة')));
  await nodes.find(node => node.tag === 'button').listeners.click();
  assert.deepEqual(writes, [url]);
});

test('iOS store option uses only a configured official App Store listing', async () => {
  for (const [config, allowed] of [['https://apps.apple.com/us/app/example/id123456789', true],
    ['https://apps.apple.com.evil.example/id123', false], ['https://apps.apple.com/us/app/example/id123?token=x', false],
    ['https://u:p@apps.apple.com/id123', false], ['', false]]) {
    const response = await get(url, { RECIPE_SHARE_RESOLVER: responder({ recipe }), APPLE_STORE_URL: config });
    const html = await response.text();
    assert.ok(html.includes('"appleStoreUrl":' + JSON.stringify(allowed ? config : null)));
  }
});
