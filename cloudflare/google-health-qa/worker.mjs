const relayPath = "/google-health/return";

// No dependencies run before removing callback bytes from browser history.
const relayScript = String.raw`(() => {
  const fragment = location.hash.slice(1);
  const hasQuery = location.search !== "";
  history.replaceState(null, "", "/google-health/return");
  const params = new URLSearchParams(fragment);
  const states = params.getAll("state");
  const codes = params.getAll("code");
  const errors = params.getAll("error");
  const validCode = codes.length === 1 &&
    /^[A-Za-z0-9._~\/-]{1,4096}$/.test(codes[0]) && errors.length === 0;
  const denied = codes.length === 0 && errors.length === 1 &&
    errors[0] === "access_denied";
  let message = "Start the connection again from the original BIL QA tab.";
  if (!hasQuery && fragment.length <= 6144 && states.length === 1 &&
      new RegExp("^[A-Za-z0-9_-]{43}$").test(states[0]) &&
      [...params.keys()].length === 2 && (validCode || denied)) {
    try {
      const channel = new BroadcastChannel("bil-google-health-qa:" + states[0]);
      channel.postMessage(JSON.stringify(validCode
        ? { state: states[0], code: codes[0] }
        : { state: states[0], error: "access_denied" }));
      channel.close();
      message = "Return to the original BIL QA tab to finish.";
    } catch (_) {
      // Browser messaging can be unavailable. Never fall back to a URL handoff.
    }
  }
  addEventListener("DOMContentLoaded", () => {
    document.getElementById("status").textContent = message;
  }, { once: true });
})();
`;

function approvedOrigin(value) {
  try {
    const u = new URL(value);
    if (u.protocol === "https:" && value === u.origin &&
        !u.hostname.endsWith(".") && u.hostname !== "bilhealth.com" &&
        !u.hostname.endsWith(".bilhealth.com") && u.hostname !== "localhost") {
      return u.origin;
    }
  } catch (_) {
    // Remain inert until an exact first-party QA origin is provisioned.
  }
  return null;
}

function headers(nonce) {
  return {
    "cache-control": "private, no-store, max-age=0",
    "content-security-policy": "default-src 'none'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'" +
      (nonce ? "; script-src 'nonce-" + nonce + "'" : ""),
    "content-type": "text/html; charset=utf-8",
    "cross-origin-opener-policy": "same-origin",
    "referrer-policy": "no-referrer",
    "x-content-type-options": "nosniff",
    "x-robots-tag": "noindex, nofollow",
  };
}

export default {
  fetch(request, env) {
    const url = new URL(request.url);
    const origin = approvedOrigin(env.BIL_GOOGLE_HEALTH_QA_WEB_ORIGIN);
    if (env.BIL_GOOGLE_HEALTH_MODE !== "isolated-qa" ||
        !origin || url.origin !== origin || url.pathname !== relayPath ||
        request.method !== "GET") {
      return new Response(null, { status: 404, headers: headers() });
    }
    const nonce = btoa(String.fromCharCode(...crypto.getRandomValues(new Uint8Array(18))));
    const html = '<!doctype html><html lang="en"><head><meta charset="utf-8">' +
      '<script nonce="' + nonce + '">' + relayScript + '</script>' +
      '<meta name="viewport" content="width=device-width, initial-scale=1">' +
      '<title>Return to BIL QA</title></head><body><main>' +
      '<h1>Google Health</h1><p id="status" role="status">' +
      'Return to the original BIL QA tab.</p></main></body></html>';
    return new Response(html, { headers: headers(nonce) });
  },
};
