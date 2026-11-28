// Cross-origin isolation shim for static hosts that can't set headers (e.g. GitHub Pages).
// UZDoom's wasm build uses threads, which need SharedArrayBuffer, which needs the page to be
// cross-origin isolated (COOP: same-origin + COEP: require-corp). This service worker adds
// those headers to every response, then the page reloads once so they take effect.
if (typeof window === 'undefined') {
  self.addEventListener('install', () => self.skipWaiting());
  self.addEventListener('activate', (e) => e.waitUntil(self.clients.claim()));
  self.addEventListener('fetch', (e) => {
    const r = e.request;
    if (r.cache === 'only-if-cached' && r.mode !== 'same-origin') return;
    e.respondWith(
      fetch(r).then((res) => {
        if (res.status === 0) return res;
        const h = new Headers(res.headers);
        h.set('Cross-Origin-Embedder-Policy', 'require-corp');
        h.set('Cross-Origin-Opener-Policy', 'same-origin');
        h.set('Cross-Origin-Resource-Policy', 'cross-origin');
        return new Response(res.body, { status: res.status, statusText: res.statusText, headers: h });
      })
    );
  });
} else if (!window.crossOriginIsolated && window.isSecureContext && 'serviceWorker' in navigator) {
  navigator.serviceWorker.register(document.currentScript.src).then((reg) => {
    if (sessionStorage.getItem('coi-reloaded')) return; // avoid reload loops
    sessionStorage.setItem('coi-reloaded', '1');
    if (reg.active && !navigator.serviceWorker.controller) location.reload();
    else reg.addEventListener('updatefound', () => {
      reg.installing.addEventListener('statechange', (ev) => {
        if (ev.target.state === 'activated') location.reload();
      });
    });
  });
}
