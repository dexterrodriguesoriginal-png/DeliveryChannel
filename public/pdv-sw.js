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
  const page = request.mode === 'navigate' && /^\/pdv(?:\/cliente)?\/?$/.test(url.pathname);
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
const mediaCache = 'pdv-media-v1';
function publicMedia(value) {
  try {
    const url = new URL(value);
    return (
      url.protocol === 'https:' &&
      !url.search &&
      !url.hash &&
      !url.username &&
      !url.password &&
      /^\/storage\/v1\/object\/public\/marketing-public\/[a-f0-9-]{36}\/published\/[a-f0-9-]{36}\.(?:jpg|jpeg|webp|png|mp4|webm)$/.test(
        url.pathname,
      )
    );
  } catch {
    return false;
  }
}
let syncing = Promise.resolve();
self.addEventListener('message', (event) => {
  const { type, urls } = event.data ?? {};
  if (type !== 'PDV_MEDIA' || !Array.isArray(urls) || urls.length > 10 || !urls.every(publicMedia)) return;
  syncing = syncing
    .then(async () => {
      const cache = await caches.open(mediaCache);
      const current = new Set(urls);
      for (const key of await cache.keys()) if (!current.has(key.url)) await cache.delete(key);
      for (const url of current) {
        if (await cache.match(url)) continue;
        try {
          const response = await fetch(url, {
            credentials: 'omit',
            redirect: 'error',
            signal: AbortSignal.timeout(30000),
          });
          if (response.status === 200 && /^(image|video)\//.test(response.headers.get('Content-Type')))
            await cache.put(url, response);
        } catch {
          /* A próxima atualização tenta novamente. */
        }
      }
    })
    .catch(() => {});
  event.waitUntil(syncing);
});

async function fromMedia(request) {
  const cached = await caches
    .open(mediaCache)
    .then((cache) => cache.match(request.url))
    .catch(() => null);
  if (!cached) return fetch(request);
  const range = request.headers.get('Range');
  if (!range) return cached;
  const match = /^bytes=(\d*)-(\d*)$/.exec(range);
  if (!match || (!match[1] && !match[2])) return fetch(request);
  const blob = await cached.blob();
  const start = match[1] ? Number(match[1]) : Math.max(0, blob.size - Number(match[2]));
  const end = match[1] && match[2] ? Math.min(Number(match[2]), blob.size - 1) : blob.size - 1;
  if (start > end)
    return new Response(null, { status: 416, headers: { 'Content-Range': 'bytes */' + blob.size } });
  return new Response(blob.slice(start, end + 1), {
    status: 206,
    headers: {
      'Accept-Ranges': 'bytes',
      'Content-Type': blob.type,
      'Content-Length': String(end - start + 1),
      'Content-Range': `bytes ${start}-${end}/${blob.size}`,
    },
  });
}
self.addEventListener('fetch', (event) => {
  const r = event.request;
  if (
    r.method === 'GET' &&
    ['image', 'video'].includes(r.destination) &&
    publicMedia(r.url) &&
    r.credentials !== 'include' &&
    !r.headers?.has('authorization') &&
    !r.headers?.has('apikey')
  )
    event.respondWith(fromMedia(r));
});
