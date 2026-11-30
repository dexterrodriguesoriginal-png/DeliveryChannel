// @vitest-environment happy-dom
import React from 'react';
import { cleanup, render, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { InstallStoreAppHint } from '../InstallStoreAppHint';
import { installKeys, markInstalled } from '../../../lib/pwa/installState';

vi.mock('../../../lib/pwa/openInstalledApp', async importOriginal => {
  const original = await importOriginal<typeof import('../../../lib/pwa/openInstalledApp')>();
  return { ...original, detectInstalledApp: vi.fn(async () => false) };
});
vi.mock('../StoreLogo', () => ({ StoreLogo: () => null }));

afterEach(() => {
  cleanup();
  localStorage.clear();
  sessionStorage.clear();
  vi.restoreAllMocks();
});

describe('convite de instalação após desinstalar', () => {
  it('mostra a barra sem beforeinstallprompt e limpa a marca órfã somente da loja', async () => {
    vi.spyOn(window, 'matchMedia').mockImplementation(() => ({ matches: false } as MediaQueryList));
    markInstalled(localStorage, 'loja-a');
    markInstalled(localStorage, 'loja-b');
    const ui = render(<InstallStoreAppHint tenantId="loja-a" storeName="Loja A" color="green" />);
    expect(ui.getByTestId('install-store-app-banner')).toBeTruthy();
    expect(ui.getByTestId('install-primary').textContent).toBe('Instalar');
    await waitFor(() => expect(localStorage.getItem(installKeys('loja-a').installed)).toBeNull());
    expect(localStorage.getItem(installKeys('loja-b').installed)).not.toBeNull();
    expect(ui.queryByTestId('open-app-bar')).toBeNull();
  });
});
