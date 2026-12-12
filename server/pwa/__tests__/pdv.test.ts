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
