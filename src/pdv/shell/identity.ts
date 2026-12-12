import { manifestFor } from '../../lib/pwa/pdvManifest';
import type { DeviceContext } from '../device/pdvDeviceApi';

export function applyIdentity(ctx?: DeviceContext) {
  const path = manifestFor(ctx?.slug);
  const link = document.querySelector<HTMLLinkElement>('link[rel="manifest"]');
  if (link) link.href = path;
  const apple = document.querySelector<HTMLLinkElement>('link[rel="apple-touch-icon"]');
  if (apple) apple.href = ctx ? '/app/' + encodeURIComponent(ctx.slug) + '/icons/icon-192.png' : '/icon-192.png';
  document.title = (ctx?.storeName || 'Delivery Channel') + ' — PDV';
  const root = document.querySelector<HTMLElement>('[data-testid="pdv-device"]');
  const color = document.querySelector<HTMLMetaElement>('meta[name="theme-color"]');
  root?.style.removeProperty('--brand');
  if (color) color.content = '#10b981';
  if (!ctx) return;
  const controller = new AbortController();
  void fetch(path, { signal: controller.signal }).then(r => r.json()).then(m => {
    if (controller.signal.aborted || !/^#[0-9a-f]{6}$/i.test(m.theme_color)) return;
    root?.style.setProperty('--brand', m.theme_color);
    if (color) color.content = m.theme_color;
  }).catch(() => {});
  return () => controller.abort();
}
