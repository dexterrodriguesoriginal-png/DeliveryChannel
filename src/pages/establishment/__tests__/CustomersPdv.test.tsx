// @vitest-environment happy-dom
import { afterEach, expect, it, vi } from 'vitest';
import { render, screen, cleanup, fireEvent } from '@testing-library/react';
import { CustomersPage } from '../CustomersPage';
const state = vi.hoisted(() => ({
  v2: null as boolean | null,
  toast: vi.fn(),
  products: vi.fn(async () => []),
}));
vi.mock('../../../pdv/usePdvV2', () => ({ usePdvV2Status: () => state.v2 }));
vi.mock('../../../context/AuthContext', () => ({
  useAuth: () => ({ activeTenant: { id: 'tenant-adega-01', slug: 'loja' }, activeRole: 'OWNER' }),
}));
vi.mock('../../../context/ToastContext', () => ({ useToast: () => ({ showToast: state.toast }) }));
vi.mock('../../../repositories/productRepository', () => ({
  productRepository: { getProducts: state.products },
}));
vi.mock('../../../lib/supabase', () => ({
  supabase: {},
  isSupabaseConfigured: false,
  ensureValidSession: async () => true,
}));
vi.mock('../../../components/establishment/PDVModal', () => ({ PDVModal: () => 'PDV legado' }));
afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
  vi.clearAllMocks();
});
it.each([false, true])('CRM geral com v2 %s', async (v2) => {
  state.v2 = null;
  const view = render(<CustomersPage />);
  const button = screen.getByText('Frente de Caixa (PDV)').closest('button')!;
  expect(button.disabled).toBe(true);
  state.v2 = v2;
  view.rerender(<CustomersPage />);
  fireEvent.click(button);
  await screen.findByText(v2 ? 'Frente de caixa' : 'PDV legado');
  expect(state.products).toHaveBeenCalledTimes(v2 ? 0 : 1);
});
it.each([true, false])('venda do cliente com v2 %s', async (v2) => {
  state.v2 = v2;
  vi.stubGlobal('open', vi.fn());
  render(<CustomersPage />);
  fireEvent.click((await screen.findAllByLabelText(/Ver histórico de/))[0]);
  fireEvent.click(await screen.findByText('Novo Pedido (PDV)'));
  if (v2) {
    expect(window.open).toHaveBeenCalledWith('/pdv', '_blank', 'noopener,noreferrer');
    expect(state.toast).toHaveBeenCalledWith(
      expect.objectContaining({ message: expect.stringContaining('sem dados') }),
    );
    expect(state.products).not.toHaveBeenCalled();
  } else await screen.findByText('PDV legado');
});
