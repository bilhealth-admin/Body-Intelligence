import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'bil-ios-plus8-runtime-'));
process.env.BIL_QA_STATE_PATH = path.join(temporary, 'state.json');
process.env.BIL_EVIDENCE_DIR = path.join(temporary, 'evidence');
const originalDirectory = process.cwd();
const configDir = path.join(temporary, 'lib', 'app', 'environment');
const mockHost = 'canary-fixture.example.invalid';
const mockKey = 'sb_publishable_local_fixture';
fs.mkdirSync(configDir, { recursive: true });
fs.writeFileSync(path.join(configDir, 'app_environment.dart'), `
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: _explicitCloudOnly ? '' : 'https://$productionSupabaseHost',
  );
  static const productionSupabaseHost = '${mockHost}';
  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: _explicitCloudOnly ? '' : '${mockKey}',
  );
`);
process.chdir(temporary);

let captured;
const originalFetch = globalThis.fetch;
globalThis.fetch = async (url, options) => {
  captured = { url: String(url), options };
  return {
    status: 200,
    text: async () => '{"ok":true}',
  };
};

try {
  const runtime = await import('./ios_plus8_canary/runtime.mjs');
  assert.equal(runtime.letters(40).length, 40);
  assert.match(runtime.letters(64), /^[A-HJ-NP-Z]{64}$/);
  assert.throws(() => runtime.letters(-1), /invalid_random_identifier_length/);
  assert.throws(() => runtime.letters(4097), /invalid_random_identifier_length/);
  process.stdout.write('IOS_PLUS8_CANARY_RANDOM_IDENTIFIERS=PASS\n');
  const result = await runtime.request({ route: '/rest/v1/runtime_probe' });
  assert.equal(result.status, 200);
  assert.deepEqual(result.data, { ok: true });
  assert.equal(runtime.supabaseConfig.anon, mockKey);
  assert.equal(runtime.supabaseConfig.url, `https://${mockHost}`);
  assert.equal(captured.options.headers.apikey, runtime.supabaseConfig.anon);
  assert.ok(captured.options.headers.apikey.startsWith('sb_publishable_'));
  assert.equal(
    captured.url,
    `${runtime.supabaseConfig.url}/rest/v1/runtime_probe`,
  );
  await assert.rejects(
    runtime.request({ route: 'https://attacker.example/collect' }),
    /TRUSTED_URL/,
  );
  process.stdout.write('IOS_PLUS8_CANARY_REQUEST_ORIGIN_GUARD=PASS\n');
  process.stdout.write('IOS_PLUS8_CANARY_RUNTIME_FETCH_INJECTION=PASS\n');

  process.env.BIL_SUPABASE_SERVICE_ROLE_KEY = 'local-scope-probe-only';
  const serviceRuntime = await import('./ios_plus8_canary/service_runtime.mjs');
  let paginationCalls = 0;
  globalThis.fetch = async () => {
    paginationCalls += 1;
    return {
      status: 200,
      text: async () => JSON.stringify({ users: Array(1000).fill({}) }),
    };
  };
  await assert.rejects(
    serviceRuntime.adminUsersByEmail('absent@example.invalid'),
    /admin_user_scan_page_cap_reached/,
  );
  assert.equal(paginationCalls, 20);
  process.stdout.write('IOS_PLUS8_ADMIN_USER_SCAN_CAP_FAIL_CLOSED=PASS\n');
} finally {
  delete process.env.BIL_SUPABASE_SERVICE_ROLE_KEY;
  globalThis.fetch = originalFetch;
  process.chdir(originalDirectory);
  fs.rmSync(temporary, { recursive: true, force: true });
}
