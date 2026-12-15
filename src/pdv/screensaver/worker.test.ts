// @vitest-environment node
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';
import { it, expect, vi } from 'vitest';
it('pré-carrega, serve 206, ignora autenticação e remove mídia antiga', async () => {
  const url =
    'https://example.org/storage/v1/object/public/marketing-public/' +
    'a'.repeat(36) +
    '/published/' +
    'b'.repeat(36) +
    '.mp4';
  const files = new Map<string, Response>();
  const cache = {
    keys: () => Array.from(files.keys(), (url) => ({ url })),
    match: (url: string) => files.get(url)?.clone(),
    put: (url: string, r: Response) => files.set(url, r),
    delete: (key: Request) => files.delete(key.url),
  };
  const fetch = vi.fn(async () => new Response('abcdef', { headers: { 'Content-Type': 'video/mp4' } }));
  const listeners: Record<string, ((e: object) => void)[]> = {};
  const self = {
    location: new URL('https://example.org/pdv'),
    addEventListener: (name: string, fn: (e: object) => void) => (listeners[name] ??= []).push(fn),
  };
  runInNewContext(readFileSync('public/pdv-sw.js', 'utf8'), {
    self,
    caches: { open: async () => cache },
    fetch,
    Response,
    URL,
    AbortSignal,
  });
  function sync(urls: string[]) {
    let done: Promise<void> | undefined;
    listeners.message[0]({ data: { type: 'PDV_MEDIA', urls }, waitUntil: (p: Promise<void>) => (done = p) });
    return done;
  }
  await sync([url]);
  await sync([url]);
  expect(fetch).toHaveBeenCalledOnce();
  const request = { url, method: 'GET', destination: 'video', headers: new Headers({ Range: 'bytes=2-4' }) };
  const respondWith = vi.fn();
  listeners.fetch.forEach((fn) => fn({ request, respondWith }));
  const response: Response = await respondWith.mock.calls[0][0];
  expect(response.status).toBe(206);
  expect(response.headers.get('content-range')).toBe('bytes 2-4/6');
  expect(await response.text()).toBe('cde');
  request.headers.set('authorization', 'test');
  listeners.fetch.forEach((fn) => fn({ request, respondWith }));
  expect(respondWith).toHaveBeenCalledOnce();
  await sync([]);
  expect(files.size).toBe(0);
});
