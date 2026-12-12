// Nunca interceptar dados, APIs ou operações do caixa.
const shell = 'pdv-shell-v1';
const isAsset = path => /^\/assets\/[\w.-]+\.(js|css|woff2)$/.test(path);

// A primeira navegação ainda não passa por este worker.
async function prime() {
  const response = await fetch('/pdv', { cache: 'no-cache' });
  if (!response.ok || response.redirected) return;
  const html = await response.clone().text();
  const assets = Array.from(html.matchAll(/(?:src|href)="([^"]+)"/g), match => match[1]).filter(isAsset);
  const cache = await caches.open(shell);
  await cache.addAll([...new Set(assets)]);
  await cache.put('/pdv', response);
}

self.addEventListener('install', event => {
  event.waitUntil(Promise.all([self.skipWaiting(), prime().catch(() => {})]));
});
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));
self.addEventListener('fetch', event => {
  const request = event.request;
  const url = new URL(request.url);
  if (request.method !== 'GET' || url.origin !== self.location.origin || url.search) return;
  const page = request.mode === 'navigate' && /^\/pdv\/?$/.test(url.pathname);
  const asset = isAsset(url.pathname);
  if (!page && !asset) return;
  event.respondWith((async () => {
    const cache = await caches.open(shell).catch(() => null);
    try {
      const response = await fetch(request);
      if (response.ok && !response.redirected && cache) {
        await cache.put(page ? '/pdv' : request, response.clone()).catch(() => {});
      }
      return response;
    } catch (error) {
      const cached = await cache?.match(page ? '/pdv' : request);
      if (cached) return cached;
      throw error;
    }
  })());
});
