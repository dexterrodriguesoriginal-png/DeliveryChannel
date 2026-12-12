// Nunca interceptar dados, APIs ou operações do caixa.
const shell = 'pdv-shell-v1';
self.addEventListener('install', event => event.waitUntil(self.skipWaiting()));
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));
self.addEventListener('fetch', event => {
  const request = event.request;
  const url = new URL(request.url);
  if (request.method !== 'GET' || url.origin !== self.location.origin || url.search) return;
  const page = request.mode === 'navigate' && /^\/pdv\/?$/.test(url.pathname);
  const asset = /^\/assets\/[^/]+\.(js|css|woff2)$/.test(url.pathname);
  if (!page && !asset) return;
  event.respondWith((async () => {
    const cache = await caches.open(shell).catch(() => null);
    try {
      const response = await fetch(request);
      if (response.ok && !response.redirected && cache) {
        await cache.put(request, response.clone()).catch(() => {});
      }
      return response;
    } catch (error) {
      const cached = await cache?.match(request);
      if (cached) return cached;
      throw error;
    }
  })());
});
