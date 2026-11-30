// @vitest-environment happy-dom
import React from 'react';
import { act, cleanup, fireEvent, render } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { PwaUpdateToast } from '../PwaUpdateToast';
import { checkPwaVersion, pwaDismissedVersionKey, registerPwaServiceWorker, resetSwUpdateState, triggerSwUpdateToast, setPwaAutoReloadBlocked, applySwUpdate } from '../../../lib/pwa/registerSw';

vi.mock('../../client/IconUpdateNotice', () => ({
  getIconNoticeVisible: () => false,
  subscribeIconNotice: () => () => {},
}));

afterEach(() => {
  cleanup();
  resetSwUpdateState();
  localStorage.removeItem(pwaDismissedVersionKey('/'));
  localStorage.removeItem('deliverychannel_pwa_version_/');
});

describe('atualização com rascunho no painel', () => {
  it('impede a recarga enquanto o rascunho está sujo e permite depois de salvar', async () => {
    const reload = vi.fn();
    const fetchImpl = vi.fn(async () => ({ ok: true, json: async () => ({ version: 'v1' }) } as Response));
    await registerPwaServiceWorker({ pathname: '/', serviceWorker: null, fetchImpl, storage: localStorage, reload, win: null });
    const ui = render(<PwaUpdateToast />);
    act(() => {
      setPwaAutoReloadBlocked('theme-draft', true);
      triggerSwUpdateToast(null, 'v2');
    });
    const action = ui.getByTestId('pwa-update-action') as HTMLButtonElement;
    expect(action.disabled).toBe(true);
    expect(action.textContent).toContain('Salve ou descarte');
    fireEvent.click(action);
    act(() => applySwUpdate());
    expect(reload).not.toHaveBeenCalled();
    expect(ui.queryByTestId('pwa-update-toast')).not.toBeNull();
    act(() => setPwaAutoReloadBlocked('theme-draft', false));
    expect(action.disabled).toBe(false);
    fireEvent.click(action);
    expect(reload).toHaveBeenCalledTimes(1);
    expect(ui.queryByTestId('pwa-update-toast')).toBeNull();
  });
});

describe('dispensar aviso de atualização', () => {
  it('fecha sem recarregar e não volta para a mesma versão, inclusive após reiniciar o estado', async () => {
    const reload = vi.fn();
    let version = 'v1';
    const fetchImpl = vi.fn(async () => ({ ok: true, json: async () => ({ version }) } as Response));
    const opts = { pathname: '/', serviceWorker: null, fetchImpl, storage: localStorage, reload, win: null };
    await registerPwaServiceWorker(opts);
    const ui = render(<PwaUpdateToast />);
    act(() => triggerSwUpdateToast(null, 'v2'));
    expect(ui.getByTestId('pwa-update-toast')).toBeTruthy();
    fireEvent.click(ui.getByRole('button', { name: 'Dispensar aviso de atualização' }));
    expect(ui.queryByTestId('pwa-update-toast')).toBeNull();
    expect(localStorage.getItem(pwaDismissedVersionKey('/'))).toBe('v2');
    act(() => triggerSwUpdateToast(null, 'v2'));
    expect(ui.queryByTestId('pwa-update-toast')).toBeNull();
    version = 'v2';
    await act(async () => {
      await checkPwaVersion({ pathname: '/', scope: '/', fetchImpl, storage: localStorage, mode: 'resume' });
    });
    expect(ui.queryByTestId('pwa-update-toast')).toBeNull();
    await act(async () => {
      resetSwUpdateState();
      await registerPwaServiceWorker(opts);
      triggerSwUpdateToast(null, 'v2');
    });
    expect(ui.queryByTestId('pwa-update-toast')).toBeNull();
    expect(reload).not.toHaveBeenCalled();
    act(() => triggerSwUpdateToast(null, 'v3'));
    expect(ui.getByTestId('pwa-update-toast')).toBeTruthy();
  });
});
