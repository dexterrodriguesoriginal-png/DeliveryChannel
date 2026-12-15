import { buildStoreManifest, storeDisplayName, type StoreIdentityInput } from './storeManifest';

export const PDV_MANIFEST_PATH = '/pdv/manifest.webmanifest';
export const isPdvRoute = (path: string) => /^\/pdv(?:\/cliente)?\/?$/.test(path);
export const manifestFor = (slug?: string) => PDV_MANIFEST_PATH + (slug ? '?loja=' + encodeURIComponent(slug) : '');

export function buildPdvManifest(store?: StoreIdentityInput | null) {
  const base = store && buildStoreManifest(store, '');
  return {
    id: '/pdv', start_url: '/pdv', scope: '/pdv', display: 'fullscreen',
    display_override: ['fullscreen', 'standalone'], lang: 'pt-BR',
    name: (store ? storeDisplayName(store) : 'Delivery Channel') + ' — PDV',
    short_name: 'PDV', theme_color: store?.theme?.primaryColor || base?.theme_color || '#10b981',
    background_color: base?.background_color || '#020617',
    icons: base?.icons ?? [192, 512].map(n => ({ src: '/icon-' + n + '.png', sizes: n + 'x' + n, type: 'image/png' })),
  };
}

export function injectPdvHead(html: string) {
  return html.replace(/<link\b[^>]*rel=["']manifest["'][^>]*>/gi, '')
    .replace(/<meta\b[^>]*name=["']theme-color["'][^>]*>/gi, '')
    .replace(/<title>[\s\S]*?<\/title>/i, '<title>Delivery Channel — PDV</title>')
    .replace(/<\/head>/i, '<link rel="manifest" href="' + PDV_MANIFEST_PATH + '" data-server-injected="1" />'
      + '<meta name="application-name" content="PDV" /><meta name="apple-mobile-web-app-capable" content="yes" />'
      + '<meta name="theme-color" content="#10b981" /></head>');
}
