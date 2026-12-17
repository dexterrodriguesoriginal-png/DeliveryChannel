// @vitest-environment happy-dom
import React from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { TotemPendingPayments } from '../TotemPendingPayments';
import { totemAccessRepository } from '../../../repositories/totemAccessRepository';
vi.mock('../../../lib/supabase', () => ({ isSupabaseConfigured: true }));
vi.mock('../../../context/AuthContext', () => ({
  useAuth: () => ({ activeTenant: { id: 'tenant1', theme: { primaryColor: '#7c3aed', buttonColor: '#7c3aed' } } }),
}));
vi.mock('../../../repositories/totemAccessRepository', () => ({ totemAccessRepository: {
  listPendingPayments: vi.fn(), confirmManualPayment: vi.fn(),
} }));
afterEach(() => { cleanup(); vi.restoreAllMocks(); localStorage.clear(); });
describe('aprovação manual no PDV', () => {
  it('imprime senha numérica apenas depois da resposta do servidor', async () => {
    vi.mocked(totemAccessRepository.listPendingPayments).mockResolvedValue([{ orderId: 'order1', total: 25.8, createdAt: '', expiresAt: '', status: 'awaiting', autoPrintStore: true }]);
    let approve!: (result: { pickupCode: string }) => void;
    vi.mocked(totemAccessRepository.confirmManualPayment).mockImplementation(() => new Promise(resolve => { approve = resolve; }));
    const print = vi.fn();
    window.print = print;
    render(<TotemPendingPayments tenantId="tenant1" />);
    const confirm = await screen.findByText('Confirmar pagamento');
    expect(confirm.className).not.toMatch(/bg-emerald-700/);
    expect(confirm.getAttribute('style') || '').toMatch(/#7c3aed/i);
    fireEvent.click(confirm);
    expect(print).not.toHaveBeenCalled();
    expect(screen.queryByText('SENHA 123')).toBeNull();
    approve({ pickupCode: '123' });
    await waitFor(() => expect(print).toHaveBeenCalledOnce());
    expect(screen.getByText('SENHA 123')).toBeTruthy();
  });
  it('não imprime quando a aprovação falha', async () => {
    vi.mocked(totemAccessRepository.listPendingPayments).mockResolvedValue([{ orderId: 'order2', total: 10, createdAt: '', expiresAt: '', status: 'awaiting', autoPrintStore: true }]);
    vi.mocked(totemAccessRepository.confirmManualPayment).mockRejectedValue(new Error('Falha no servidor'));
    const print = vi.fn();
    window.print = print;
    render(<TotemPendingPayments tenantId="tenant1" />);
    fireEvent.click(await screen.findByText('Confirmar pagamento'));
    await screen.findByText('Falha no servidor');
    expect(print).not.toHaveBeenCalled();
  });
});

it('faixa de Pedidos mostra instalação apenas com pendências', async () => {
  vi.mocked(totemAccessRepository.listPendingPayments).mockResolvedValueOnce([]).mockResolvedValueOnce([
    { orderId: 'order3', total: 10, createdAt: '', expiresAt: '', status: 'awaiting', autoPrintStore: false },
  ]);
  const { rerender } = render(<TotemPendingPayments tenantId="empty" bannerSlug="loja" />);
  expect(screen.queryByTestId('instalar-totem')).toBeNull();
  rerender(<TotemPendingPayments tenantId="tenant1" bannerSlug="loja" />);
  await screen.findByText('Confirmar pagamento');
  expect(screen.getByTestId('instalar-totem')).toBeTruthy();
});
