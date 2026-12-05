// @vitest-environment happy-dom
import React from 'react';
import { act, cleanup, render, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

/**
 * Regressão do "pisca-pisca" da prévia do Design do App: o painel voltava do Google com
 * /?error=invalid_request&error_code=bad_oauth_state&... e o AuthProvider tomava "error_code=" por "code=".
 * Cada SIGNED_IN do mesmo usuário (o iframe da prévia emite um ao carregar) disparava a confirmação de
 * estabelecimento, que liga o loading global, desmonta o painel (e o iframe) e recomeça o ciclo.
 */
const h = vi.hoisted(() => {
  const state: { cb: ((event: string, session: unknown) => void) | null; rpc: ReturnType<typeof vi.fn> } = { cb: null, rpc: vi.fn() };
  const chain: any = {};
  for (const m of ['select', 'eq', 'in', 'order', 'limit', 'neq', 'is', 'single']) chain[m] = () => chain;
  chain.maybeSingle = () => Promise.resolve({ data: null, error: null });
  chain.then = (res: (v: unknown) => unknown) => Promise.resolve({ data: [], error: null }).then(res);
  return { state, chain };
});

const USER = {
  id: 'u-owner', email: 'dono@example.com', email_confirmed_at: '2026-01-01T00:00:00Z',
  app_metadata: { provider: 'google', providers: ['google'] }, user_metadata: {}, identities: [{ provider: 'google' }],
};
const session = () => ({ access_token: 'a', refresh_token: 'r', expires_at: 9999999999, user: { ...USER } });

vi.mock('../../lib/supabase', () => ({
  isSupabaseConfigured: true,
  supabase: {
    auth: {
      getSession: () => Promise.resolve({ data: { session: session() }, error: null }),
      onAuthStateChange: (cb: (event: string, s: unknown) => void) => {
        h.state.cb = cb;
        return { data: { subscription: { unsubscribe: () => { h.state.cb = null; } } } };
      },
    },
    rpc: (...a: unknown[]) => h.state.rpc(...a),
    from: () => h.chain,
  },
}));

import { AuthProvider, useAuth } from '../AuthContext';

let panelMounts = 0;
let panelUnmounts = 0;
function Panel() {
  React.useEffect(() => { panelMounts += 1; return () => { panelUnmounts += 1; }; }, []);
  return <div data-testid="panel" />;
}
function App() {
  const { authState } = useAuth();
  if (authState === 'AUTHENTICATING' || authState === 'AUTHENTICATED_RESOLVING_MEMBERSHIP') return <div data-testid="loading" />;
  return <Panel />;
}

async function runScenario(search: string) {
  window.history.replaceState(null, '', `/${search}`);
  panelMounts = 0;
  panelUnmounts = 0;
  h.state.rpc.mockReset();
  h.state.rpc.mockImplementation(() => new Promise(r => setTimeout(() => r({ data: { success: true }, error: null }), 20))); // rede de verdade demora
  vi.spyOn(console, 'log').mockImplementation(() => {});
  vi.spyOn(console, 'warn').mockImplementation(() => {});
  render(<AuthProvider><App /></AuthProvider>);
  await waitFor(() => expect(panelMounts).toBeGreaterThanOrEqual(1));
  // O iframe da prévia carrega e o Supabase avisa todas as abas/janelas: SIGNED_IN do mesmo usuário, várias vezes.
  for (let i = 0; i < 5; i++) {
    await act(async () => { h.state.cb?.('SIGNED_IN', session()); await new Promise(r => setTimeout(r, 30)); });
  }
  await act(async () => { await new Promise(r => setTimeout(r, 50)); });
}

describe('retorno do Google com erro (?error_code=bad_oauth_state)', () => {
  beforeEach(() => { vi.stubEnv('PROD', false); });
  afterEach(() => { cleanup(); vi.restoreAllMocks(); vi.unstubAllEnvs(); window.history.replaceState(null, '', '/'); });

  it('não confirma estabelecimento nem desmonta o painel a cada SIGNED_IN do mesmo usuário', async () => {
    await runScenario('?error=invalid_request&error_code=bad_oauth_state&error_description=OAuth+state+has+expired');
    expect(panelUnmounts).toBe(0);
    expect(h.state.rpc).not.toHaveBeenCalled();
  });

  it('sem parâmetros na URL o painel também fica montado', async () => {
    await runScenario('');
    expect(panelUnmounts).toBe(0);
  });
});
