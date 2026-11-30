// @vitest-environment happy-dom
import React from 'react';
import { DEFAULT_PALETTE } from '../../../lib/theme/themeEngine';

import { createRoot, type Root } from 'react-dom/client';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { AppIdentityUpdate, readAppIdentityMeta } from '../AppIdentityUpdate';
import { getIconNoticeVisible, getReplacedScreenVisible } from '../../client/IconUpdateNotice';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

let root: Root;
let container: HTMLDivElement;
beforeEach(() => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true);
  container = document.createElement('div');
  document.body.appendChild(container);
  root = createRoot(container);
});
afterEach(async () => {
  await React.act(async () => root.unmount());
  container.remove();
  vi.unstubAllGlobals();
});
async function render() {
  await React.act(async () => {
    root.render(<AppIdentityUpdate slug="loja" currentIdentity="0123456789" />);
  });
}
describe('instalação antiga substituída', () => {
  it('mantém o link de atualização no verde oficial mesmo com primary customizada', async () => {
    container.style.setProperty('--dc-primary', 'purple');
    container.style.setProperty('--dc-button-text', 'black');
    await render();
    const link = container.querySelector('[data-testid="identity-open-new-version"]') as HTMLAnchorElement;
    expect(link.style.background).toBe(DEFAULT_PALETTE.primary);
    expect(link.style.color).toBe('white');
    expect(link.getAttribute('style')).not.toContain('--dc-primary');
  });

  it('ClientApp entrega ao convite de instalação a cor oficial, com ou sem logo', () => {
    const client = readFileSync(resolve(process.cwd(), 'src/pages/client/ClientApp.tsx'), 'utf8');
    const hint = client.match(/<InstallStoreAppHint\b[\s\S]*?\/>/)?.[0];
    expect(hint).toBeDefined();
    expect(hint).toContain('color={DEFAULT_PALETTE.primary}');
    expect(hint).toContain('logoUrl={theme.logoUrl}');
    expect(hint).not.toContain('theme.primaryColor');
  });
  it('ClientApp antigo não bloqueia o catálogo mesmo após o novo app ser aberto', () => {
    const client = readFileSync(resolve(process.cwd(), 'src/pages/client/ClientApp.tsx'), 'utf8');
    expect(client).not.toContain('<AppIdentityUpdate');
    expect(client).not.toContain("if (appStatus === 'old-icon'");
    expect(client).toContain('versionedStoreRedirect({');
    expect(client).toContain('<StoreUpdateGuide');
  });

  it('CookieBanner global não é renderizado quando a tela bloqueante está visível', () => {
    const app = readFileSync(resolve(process.cwd(), 'src/App.tsx'), 'utf8');
    expect(app).toContain('useSyncExternalStore(subscribeReplacedScreen, getReplacedScreenVisible');
    expect(app).toContain('return updateOverlayVisible ? null : <CookieBanner />');
    expect(app).toContain('<CookieBannerWhenAvailable />');
    const blocked = readFileSync(resolve(process.cwd(), 'src/components/pwa/AppIdentityUpdate.tsx'), 'utf8');
    expect(blocked).toContain('setIconNoticeVisible(true)');
    expect(blocked).toContain('setIconNoticeVisible(false)');
    expect(blocked).toContain('setReplacedScreenVisible(true)');
    expect(blocked).toContain('setReplacedScreenVisible(false)');
    expect(app).not.toContain('subscribeIconNotice, getIconNoticeVisible');
  });


  it('marca ambos os estados somente enquanto a tela bloqueante está montada', async () => {
    expect(getReplacedScreenVisible()).toBe(false);
    expect(getIconNoticeVisible()).toBe(false);
    await render();
    expect(getReplacedScreenVisible()).toBe(true);
    expect(getIconNoticeVisible()).toBe(true);
    await React.act(async () => { root.render(null); });
    expect(getReplacedScreenVisible()).toBe(false);
    expect(getIconNoticeVisible()).toBe(false);
  });

  it('lê só hashes de dez caracteres na meta da identidade', () => {
    const meta = document.createElement('meta');
    meta.name = 'dc-app-identity';
    meta.content = '0123456789';
    document.head.appendChild(meta);
    try {
      expect(readAppIdentityMeta()).toBe('0123456789');
      meta.content = 'invalid';
      expect(readAppIdentityMeta()).toBeNull();
    } finally { meta.remove(); }
  });

  it('bloqueia a tela toda, mostra o texto exato e somente um link HTTPS relativo para a nova versão', async () => {
    await render();
    const screen = container.querySelector('[data-testid="identity-replaced-screen"]') as HTMLElement;
    expect(screen).toBeTruthy();
    expect(screen.style.position).toBe('fixed');
    expect(screen.style.inset).toMatch(/^0(px)?$/);
    expect(screen.textContent).toContain('Esta versão foi substituída. A nova versão já está instalada no seu celular. Remova esta versão e abra a nova.');
    const links = screen.querySelectorAll('a');
    expect(links).toHaveLength(1);
    expect(links[0].textContent).toBe('Abrir nova versão');
    expect(links[0].getAttribute('href')).toBe('/app/loja~0123456789/?source=pwa');
    expect(links[0].hasAttribute('target')).toBe(false);
    expect(screen.querySelector('button')).toBeNull();
    expect(screen.innerHTML).not.toContain('intent://');
  });
});
