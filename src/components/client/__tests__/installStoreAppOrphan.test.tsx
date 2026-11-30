// @vitest-environment happy-dom
import React from 'react';
import { act, cleanup, render, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { InstallStoreAppHint } from '../InstallStoreAppHint';
import { captureInstallEvents, clearDeferredPrompt, installKeys, markInstalled } from '../../../lib/pwa/installState';

vi.mock('../StoreLogo', () => ({ StoreLogo: () => null }));

const originalDetection = Object.getOwnPropertyDescriptor(navigator, 'getInstalledRelatedApps');
const setDetection = (value: unknown) => Object.defineProperty(navigator, 'getInstalledRelatedApps', { configurable: true, value });

afterEach(() => {
  cleanup();
  clearDeferredPrompt();
  localStorage.clear();
  sessionStorage.clear();
  vi.restoreAllMocks();
  if (originalDetection) Object.defineProperty(navigator, 'getInstalledRelatedApps', originalDetection);
  else Reflect.deleteProperty(navigator, 'getInstalledRelatedApps');
});

describe('convite de instalação após desinstalar', () => {
  it.each(['ausente', 'rejeitada'] as const)('preserva a marca e Abrir app com API %s', async mode => {
    vi.spyOn(window, 'matchMedia').mockImplementation(() => ({ matches: false } as MediaQueryList));
    const rejectDetection = vi.fn(async () => { throw new Error('indisponível'); });
    setDetection(mode === 'ausente' ? undefined : rejectDetection);
    markInstalled(localStorage, 'loja-a');
    const key = installKeys('loja-a').installed;
    const original = localStorage.getItem(key);
    const ui = render(<InstallStoreAppHint tenantId="loja-a" storeName="Loja A" color="green" />);
    expect(ui.getByTestId('open-installed-app')).toBeTruthy();
    await act(async () => { await Promise.resolve(); });
    if (mode === 'rejeitada') expect(rejectDetection).toHaveBeenCalled();
    expect(localStorage.getItem(key)).toBe(original);
    expect(ui.getByTestId('open-app-bar')).toBeTruthy();
    expect(ui.queryByTestId('install-store-app-banner')).toBeNull();
  });
  it('restaura o convite ao receber beforeinstallprompt com detecção indisponível', async () => {
    vi.spyOn(window, 'matchMedia').mockImplementation(() => ({ matches: false } as MediaQueryList));
    setDetection(undefined);
    markInstalled(localStorage, 'loja-a');
    markInstalled(localStorage, 'loja-b');
    const handlers: Record<string, EventListener> = {};
    captureInstallEvents({ addEventListener: (name: string, handler: EventListener) => { handlers[name] = handler; } } as unknown as Window);
    const ui = render(<InstallStoreAppHint tenantId="loja-a" storeName="Loja A" color="green" />);
    await act(async () => { await Promise.resolve(); });
    expect(ui.getByTestId('open-app-bar')).toBeTruthy();
    expect(localStorage.getItem(installKeys('loja-a').installed)).not.toBeNull();
    act(() => { handlers.beforeinstallprompt(new Event('beforeinstallprompt', { cancelable: true })); });
    expect(await ui.findByTestId('install-store-app-banner')).toBeTruthy();
    expect(ui.getByTestId('install-primary').textContent).toBe('Instalar');
    expect(ui.queryByTestId('open-app-bar')).toBeNull();
    expect(localStorage.getItem(installKeys('loja-a').installed)).toBeNull();
    expect(localStorage.getItem(installKeys('loja-b').installed)).not.toBeNull();
  });
  it('mostra a barra sem beforeinstallprompt e limpa a marca órfã somente da loja', async () => {
    vi.spyOn(window, 'matchMedia').mockImplementation(() => ({ matches: false } as MediaQueryList));
    setDetection(async () => []);
    markInstalled(localStorage, 'loja-a');
    markInstalled(localStorage, 'loja-b');
    const ui = render(<InstallStoreAppHint tenantId="loja-a" storeName="Loja A" color="green" />);
    expect(await ui.findByTestId('install-store-app-banner')).toBeTruthy();
    expect(ui.getByTestId('install-primary').textContent).toBe('Instalar');
    await waitFor(() => expect(localStorage.getItem(installKeys('loja-a').installed)).toBeNull());
    expect(localStorage.getItem(installKeys('loja-b').installed)).not.toBeNull();
    expect(ui.queryByTestId('open-app-bar')).toBeNull();
  });
});
