import assert from 'node:assert/strict';
import test from 'node:test';

import worker from './bilhealth_site_worker.mjs';

const productionShapeAasa = {
  applinks: {
    details: [{
      appIDs: ['A1B2C3D4E5.com.bilhealth.bodyintelligencelog'],
      components: [
        { '/': '/auth/callback' },
        { '/': '/auth/reset-password' },
        { '/': '/invite/*' },
        { '/': '/download', '?': { member: '?'.repeat(32) } },
      ],
    }],
  },
};
const fingerprint = Array.from({ length: 32 }, (_, index) =>
  index.toString(16).padStart(2, '0'),
).join(':').toUpperCase();
const productionShapeAssetLinks = [{
  relation: ['delegate_permission/common.handle_all_urls'],
  target: {
    namespace: 'android_app',
    package_name: 'com.bilhealth.bodyintelligencelog',
    sha256_cert_fingerprints: [fingerprint],
  },
}];

function environment(body, contentType = 'application/json') {
  return {
    ASSETS: {
      fetch: async () => new Response(body, {
        status: 200,
        headers: { 'Content-Type': contentType },
      }),
    },
  };
}

test('serves validated AASA as JSON', async () => {
  const response = await worker.fetch(
    new Request('https://www.bilhealth.com/.well-known/apple-app-site-association'),
    environment(JSON.stringify(productionShapeAasa)),
  );
  assert.equal(response.status, 200);
  assert.match(response.headers.get('Content-Type'), /^application\/json/);
});

test('serves validated Digital Asset Links as JSON', async () => {
  const response = await worker.fetch(
    new Request('https://www.bilhealth.com/.well-known/assetlinks.json'),
    environment(JSON.stringify(productionShapeAssetLinks)),
  );
  assert.equal(response.status, 200);
});

test('rejects SPA fallback HTML instead of returning index.html', async () => {
  const response = await worker.fetch(
    new Request('https://www.bilhealth.com/.well-known/assetlinks.json'),
    environment('<!doctype html><title>BIL</title>', 'text/html; charset=utf-8'),
  );
  assert.equal(response.status, 404);
  assert.match(response.headers.get('Content-Type'), /^text\/plain/);
});

test('rejects SPA fallback HTML even if an edge header labels it JSON', async () => {
  const response = await worker.fetch(
    new Request('https://www.bilhealth.com/.well-known/assetlinks.json'),
    environment('<!doctype html><title>BIL</title>', 'application/json'),
  );
  assert.equal(response.status, 503);
  assert.match(response.headers.get('Content-Type'), /^text\/plain/);
});

test('rejects AASA paths that are not bound to the production app entry', async () => {
  const splitAasa = {
    applinks: {
      details: [
        {
          appIDs: ['A1B2C3D4E5.com.bilhealth.bodyintelligencelog'],
          components: [],
        },
        {
          appIDs: ['A1B2C3D4E5.com.example.other'],
          components: productionShapeAasa.applinks.details[0].components,
        },
      ],
    },
  };
  const response = await worker.fetch(
    new Request('https://www.bilhealth.com/.well-known/apple-app-site-association'),
    environment(JSON.stringify(splitAasa)),
  );
  assert.equal(response.status, 503);
});

test('rejects every unknown well-known path', async () => {
  const response = await worker.fetch(
    new Request('https://www.bilhealth.com/.well-known/unknown'),
    environment(JSON.stringify(productionShapeAasa)),
  );
  assert.equal(response.status, 404);
});

test('rejects member shares if download association lacks its bounded query', async () => {
  const invalid = structuredClone(productionShapeAasa);
  const components = invalid.applinks.details[0].components;
  components.find((entry) => entry['/'] === '/download')['?'] = { member: '*' };
  const response = await worker.fetch(
    new Request('https://www.bilhealth.com/.well-known/apple-app-site-association'),
    environment(JSON.stringify(invalid)),
  );
  assert.equal(response.status, 503);
});

test('reserved recipe routes use a constant private response before asset routing', async () => {
  const identifier = 'SYNTHETIC_INVALID_REFERENCE';
  const env = { ASSETS: { fetch: async () => { throw Error('Unexpected asset access'); } } };
  const invalid = [
    '/recipeShare', '/recipe-share/', '/p', '/p/' + identifier,
    '/recipeShare/' + identifier + '?x=1', '/recipe-share/' + identifier,
    '/RECIPEshare/' + identifier, '/%70/' + identifier, '/p/%zz',
  ];
  for (const path of invalid) {
    for (const method of ['GET', 'HEAD', 'POST']) {
      const response = await worker.fetch(new Request('https://site.test' + path, { method }), env);
      assert.equal(response.status, 404);
      assert.equal(response.headers.get('referrer-policy'), 'no-referrer');
      assert.match(response.headers.get('x-robots-tag'), /noindex/);
      assert.match(response.headers.get('cache-control'), /no-store/);
      assert.match(response.headers.get('content-security-policy'), /default-src 'none'/);
      const body = await response.text();
      if (method === 'HEAD') assert.equal(body, '');
      else assert.match(body, /Page not found/);
      assert.ok(!body.includes(identifier));
    }
  }
});

test('non-reserved paths still pass through to the normal public site', async () => {
  for (const path of ['/', '/download?utm_source=fixture', '/profile', '/privacy-info', '/pancakes']) {
    const response = await worker.fetch(new Request('https://site.test' + path), {
      ASSETS: { fetch: async request => {
        assert.equal(new URL(request.url).pathname, new URL('https://site.test' + path).pathname);
        return new Response('normal site asset');
      } },
    });
    assert.equal(await response.text(), 'normal site asset');
  }
});
