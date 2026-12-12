import { expect, it } from 'vitest';
import { buildPdvManifest, injectPdvHead, isPdvRoute, PDV_MANIFEST_PATH } from '../pdvManifest';
import { resolvePwaScope } from '../registerSw';

it('separa a rota de venda da tela reservada', () => {
  expect(['/pdv', '/pdv/', '/pdv/cliente', '/pdv2'].map(isPdvRoute)).toEqual([true, true, false, false]);
  expect(resolvePwaScope('/pdv/')).toBe('/pdv');
  expect(buildPdvManifest()).toMatchObject({
    scope: '/pdv/', start_url: '/pdv', display: 'fullscreen', display_override: ['fullscreen', 'standalone'],
  });
});

it('substitui o manifesto e título do painel', () => {
  const html = injectPdvHead('<head><title>Painel</title><link rel="manifest" href="/manifest.json"></head>');
  expect(html).toContain(PDV_MANIFEST_PATH);
  expect(html.match(/rel="manifest"/g)).toHaveLength(1);
  expect(html).not.toContain('Painel');
});
