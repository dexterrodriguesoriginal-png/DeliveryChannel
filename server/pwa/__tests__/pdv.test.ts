// @vitest-environment node
import express from 'express';
import type { AddressInfo } from 'node:net';
import { expect, it } from 'vitest';
import { createPwaRouter } from '../routes';

it('serve manifesto genérico e da loja sem cache persistente', async () => {
  const app = express();
  app.use(createPwaRouter({
    publicDir: '/nonexistent',
    resolveStore: async slug => ({ status: 'ok', store: {
      slug, id: '1', name: 'Café', theme: { primaryColor: '#123abc' },
    } }),
  }));
  const server = app.listen(0, '127.0.0.1');
  try {
    await new Promise<void>(resolve => server.once('listening', resolve));
    const url = 'http://127.0.0.1:' + (server.address() as AddressInfo).port + '/pdv/manifest.webmanifest';
    const generic = await fetch(url);
    expect(generic.headers.get('cache-control')).toBe('no-cache');
    expect(generic.headers.get('content-type')).toContain('application/manifest+json');
    expect((await generic.json()).name).toContain('Delivery Channel');
    const store = await (await fetch(url + '?loja=cafe')).json();
    expect(store.name).toContain('Café');
    expect(store.theme_color).toBe('#123abc');
    expect(store.icons[0].src).toContain('/app/cafe/icons/icon-192.png?v=');
  } finally { server.close(); }
});

it('worker cobre /pdv e /pdv/cliente e ignora APIs, dados de venda e outras origens', async () => {
  const { readFile } = await import('node:fs/promises');
  const { runInNewContext } = await import('node:vm');
  const handlers = new Map<string, Function[]>();
  const self = {
    location: { origin: 'https://example.org' },
    addEventListener: (name: string, fn: Function) => handlers.set(name, [...(handlers.get(name) ?? []), fn]),
  };
  runInNewContext(await readFile('public/pdv-sw.js', 'utf8'), {
    self, URL, caches: { open: async () => null }, fetch: async () => new Response('ok'),
  });
  const handles = (path: string, method = 'GET') => {
    let intercepted = false;
    for (const fn of handlers.get('fetch') ?? []) fn({
      request: { method, mode: 'navigate', destination: 'document', headers: new Headers(),
        url: new URL(path, self.location.origin).href },
      respondWith: () => { intercepted = true; },
    });
    return intercepted;
  };
  expect(handles('/pdv')).toBe(true);
  // E22: a tela do cliente usa o mesmo shell HTML do PDV (sem dados de venda) e abre offline.
  expect(handles('/pdv/cliente')).toBe(true);
  expect(handles('/pdv/cliente/x')).toBe(false);
  expect(handles('/assets/app-123.js')).toBe(true);
  expect(handles('/pdv', 'POST')).toBe(false);
  for (const path of ['/api/orders', '/rest/v1/rpc/pos_sale_v3', '/pdv?x=1', 'https://example.net/assets/app.js']) {
    expect(handles(path)).toBe(false);
  }
});
