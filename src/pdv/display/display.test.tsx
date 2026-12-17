// @vitest-environment happy-dom
import { afterEach, beforeEach, it, expect, vi } from 'vitest';
import { render, renderHook, screen, act, cleanup, fireEvent } from '@testing-library/react';
import { Display } from './Display';
import { PairedDisplay } from './PairedDisplay';
import { useCustomerDisplay } from './useCustomerDisplay';
import { resolveDesign } from '../design/resolve';
import { idle, type DisplayState } from './state';
import type { DeviceContext } from '../device/pdvDeviceApi';
const { poll, publish, post } = vi.hoisted(() => ({ poll: vi.fn(), publish: vi.fn(), post: vi.fn() }));
vi.mock('./repository', () => ({ poll, publish }));
vi.mock('../../lib/supabase', () => ({ supabaseUrl: location.origin }));
vi.mock('../device/pdvDeviceApi', () => ({ pdvClient: vi.fn() }));
const branding = { name: 'Loja', logo: null, design: resolveDesign(), items: [] };
const ctx = { storeName: 'Loja', tenantId: 't', logoUrl: null } as DeviceContext;
const sale: DisplayState = {
  mode: 'SALE',
  items: [{ name: 'Café', quantity: 2, unit: 'un', unit_price: 3, total: 6, photo: null }],
  current: 0,
  total: 5,
  subtotal: 6,
  discount: 1,
};
beforeEach(() => {
  vi.useFakeTimers();
  vi.stubGlobal(
    'BroadcastChannel',
    class {
      postMessage = post;
      close = vi.fn();
    },
  );
  vi.spyOn(document, 'hidden', 'get').mockReturnValue(false);
});
afterEach(() => {
  cleanup();
  vi.useRealTimers();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  vi.resetAllMocks();
});
async function tick(ms: number) {
  await act(async () => {
    await vi.advanceTimersByTimeAsync(ms);
  });
}
it('sem caixa habilitado ou sessão não publica', async () => {
  for (const [id, token] of [
    [undefined, 'token'],
    ['id', undefined],
  ]) {
    const hook = renderHook(() =>
      useCustomerDisplay(id, token, branding, { lines: [] }, 0, undefined, undefined),
    );
    expect(hook.result.current).toBeUndefined();
    await tick(61000);
    hook.unmount();
  }
  expect(post).not.toHaveBeenCalled();
  expect(publish).not.toHaveBeenCalled();
});
it('debounce, canal local sem credenciais, heartbeat e cinco segundos de agradecimento', async () => {
  const receipt = {};
  const hook = renderHook(
    ({ done }) =>
      useCustomerDisplay('id', 'token', branding, { lines: [] }, 0, undefined, done ? receipt : undefined),
    { initialProps: { done: false } },
  );
  await tick(149);
  expect(post).not.toHaveBeenCalled();
  await tick(1);
  expect(post).toHaveBeenCalledWith({ state: idle, branding });
  hook.rerender({ done: false });
  await tick(59850);
  expect(publish).toHaveBeenCalledTimes(2);
  hook.rerender({ done: true });
  await tick(150);
  expect(publish).toHaveBeenLastCalledWith('token', { mode: 'THANKS' });
  await tick(4850);
  await tick(150);
  expect(publish).toHaveBeenLastCalledWith('token', idle);
});
it.each([
  ['LIGHT', 1920, 1080],
  ['DARK', 768, 1024],
  ['DARK', 1024, 768],
] as const)('venda, PIX, pago, obrigado e ocioso em %s %ix%i', async (mode, width, height) => {
  vi.stubGlobal('innerWidth', width);
  vi.stubGlobal('innerHeight', height);
  const design = resolveDesign();
  design.colors.mode = mode;
  design.screensaver.sound = 'ON';
  design.screensaver.content = 'OFF';
  const view = (state: DisplayState) => <Display state={state} paired branding={{ ...branding, design }} />;
  const { rerender, container } = render(view(sale));
  expect(container.querySelector('main')?.dataset.theme).toBe(mode);
  expect(screen.getAllByText('Café')).toHaveLength(2);
  expect(screen.getByText(/Desconto/)).toBeTruthy();
  const pix = {
    brcode: 'sample',
    expires_at: new Date(Date.now() + 1000).toISOString(),
    amount: 5,
    status: 'PENDING' as const,
  };
  rerender(view({ mode: 'PIX', pix }));
  expect(screen.getByText('Aguardando pagamento')).toBeTruthy();
  await tick(1000);
  expect(screen.getByText('PIX expirado')).toBeTruthy();
  rerender(view({ mode: 'PAID' }));
  expect(screen.getByText('Pago ✓')).toBeTruthy();
  rerender(view({ mode: 'THANKS' }));
  expect(screen.getByText('Obrigado!')).toBeTruthy();
  rerender(view(idle));
  expect(screen.getByLabelText('Protetor de tela')).toBeTruthy();
  fireEvent.click(screen.getByText('Toque para ativar o som'));
  expect(screen.queryByText('Toque para ativar o som')).toBeNull();
});
it('poll visível, recuo preserva venda, oculto e retomada imediata', async () => {
  poll
    .mockResolvedValueOnce({ seq: 1, state: sale })
    .mockRejectedValueOnce(Error())
    .mockRejectedValueOnce(Error())
    .mockResolvedValue({ seq: 1 });
  render(<PairedDisplay ctx={ctx} token="d" revoke={vi.fn()} />);
  await tick(1500);
  expect(screen.getByText('Reconectando…')).toBeTruthy();
  expect(screen.getAllByText('Café')).toHaveLength(2);
  await tick(3000);
  await tick(5999);
  expect(poll).toHaveBeenCalledTimes(3);
  await tick(1);
  expect(poll).toHaveBeenCalledTimes(4);
  const hidden = vi.spyOn(document, 'hidden', 'get').mockReturnValue(true);
  document.dispatchEvent(new Event('visibilitychange'));
  await tick(9999);
  expect(poll).toHaveBeenCalledTimes(4);
  await tick(1);
  expect(poll).toHaveBeenCalledTimes(5);
  hidden.mockReturnValue(false);
  document.dispatchEvent(new Event('visibilitychange'));
  await tick(0);
  expect(poll).toHaveBeenCalledTimes(6);
});
it.each(['DEVICE_NOT_PAIRED', 'DISPLAY_DISABLED', 'PDV_V2_DISABLED'])('bloqueia %s', async (message) => {
  poll.mockRejectedValue({ message });
  const revoke = vi.fn();
  render(<PairedDisplay ctx={ctx} token="d" revoke={revoke} />);
  await tick(5000);
  if (message === 'DEVICE_NOT_PAIRED') expect(revoke).toHaveBeenCalledOnce();
  else expect(screen.getByText('Tela do cliente desligada neste caixa')).toBeTruthy();
  expect(poll).toHaveBeenCalledOnce();
});

it('visor pareado aplica tipografia, cores e marca do modelo publicado', async () => {
  poll.mockResolvedValue({ seq: 1, state: sale, items: [], design: {
    schema_version: 1, model_id: 'boutique', overrides: { brand: { name: 'Empório' } },
  } });
  render(<PairedDisplay token="teste" ctx={ctx} revoke={vi.fn()} />);
  await tick(1);
  const visor = screen.getByRole('main');
  expect(visor.style.fontFamily).toBe('serif');
  expect(visor.style.getPropertyValue('--pdv-accent')).toBe('#e8c277');
  expect(visor.textContent).toContain('Empório');
});
