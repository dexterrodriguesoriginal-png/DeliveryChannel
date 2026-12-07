// @vitest-environment happy-dom
import React from 'react';
import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
const h = vi.hoisted(() => ({ posState: vi.fn(), retryQueue: vi.fn(async () => 0), emit: vi.fn(), status: vi.fn(), cancel: vi.fn() }));
vi.mock('../../src/lib/supabase', () => ({ supabase: {}, isSupabaseConfigured: false, ensureValidSession: async () => true }));
vi.mock('../../src/context/AuthContext', () => ({ useAuth: () => ({ activeTenant: { id: 'tenant-1' } }) }));
vi.mock('../../src/components/establishment/TotemPendingPayments', () => ({ TotemPendingPayments: () => null }));
vi.mock('../../src/lib/fiscal/fiscalRepository', () => ({ fiscalRepository: h }));
import { PDVModal } from '../../src/components/establishment/PDVModal';
import type { Product } from '../../src/types';

const products = [{ id: 'p1', tenantId: 'tenant-1', categoryId: 'c', name: 'Cerveja Lata', description: '', price: 6, imageUrl: '', isAvailable: true, isActive: true, stockQuantity: 9, unit: 'un' }] as Product[];
const live = { module_enabled: true, live: true, environment: 'homologacao', ask_cpf: 'always', auto_emit: true, queued: 0 };
const authorized = { id: 'd1', status: 'authorized', environment: 'homologacao', numero: '7', danfe_url: 'https://x/d.html', created_at: new Date().toISOString(), authorized_at: new Date().toISOString() };

afterEach(cleanup);
beforeEach(() => { Object.values(h).forEach(f => f.mockReset()); h.retryQueue.mockResolvedValue(0); });

async function sell(onSubmit: any, onClose = vi.fn()) {
  render(<PDVModal isOpen tenantId="tenant-1" products={products} addonsEnabled={false} onClose={onClose} onSubmit={onSubmit} />);
  fireEvent.click(screen.getByText('Cerveja Lata'));
  return onClose;
}

describe('PDV com nota fiscal', () => {
  it('sem nota ligada: PDV igual a antes, sem CPF, e fecha após a venda', async () => {
    h.posState.mockResolvedValue(null);
    const onClose = await sell(vi.fn(async () => ({ id: 'o1', totalAmount: 6, paymentStatus: 'PAID' })));
    await act(async () => {});
    expect(screen.queryByLabelText('CPF na nota')).toBeNull();
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: /Finalizar Venda/ })); });
    expect(onClose).toHaveBeenCalled();
    expect(h.emit).not.toHaveBeenCalled();
  });

  it('com nota ligada: pede CPF, bloqueia CPF inválido, emite e mostra a nota sem fechar o caixa', async () => {
    h.posState.mockResolvedValue({ ...live, queued: 2 });
    h.emit.mockResolvedValue(authorized);
    const onSubmit = vi.fn(async () => ({ id: 'o1', totalAmount: 6, paymentStatus: 'PAID', paymentMethod: 'CASH' }));
    const onClose = await sell(onSubmit);
    const cpf = await screen.findByLabelText('CPF na nota');
    expect(h.retryQueue).toHaveBeenCalledWith('tenant-1');
    fireEvent.change(cpf, { target: { value: '111.111.111-11' } });
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: /Finalizar Venda/ })); });
    expect(onSubmit).not.toHaveBeenCalled();
    expect(screen.getByRole('alert').textContent).toContain('CPF inválido');
    fireEvent.change(cpf, { target: { value: '529.982.247-25' } });
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: /Finalizar Venda/ })); });
    expect(onSubmit).toHaveBeenCalled();
    expect(await screen.findByText('Nota autorizada')).toBeTruthy();
    expect(h.emit).toHaveBeenCalledWith('tenant-1', 'o1', '52998224725');
    expect(onClose).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole('button', { name: 'Nova venda' }));
    await waitFor(() => expect(screen.queryByText('Nota autorizada')).toBeNull());
    expect((screen.getByLabelText('CPF na nota') as HTMLInputElement).value).toBe('');
  });

  it('“só se o cliente pedir”: CPF aparece ao tocar em “+ CPF na nota”', async () => {
    h.posState.mockResolvedValue({ ...live, ask_cpf: 'on_request' });
    await sell(vi.fn());
    fireEvent.click(await screen.findByRole('button', { name: '+ CPF na nota' }));
    expect(screen.getByLabelText('CPF na nota')).toBeTruthy();
  });

  it('se o emissor falhar, a venda continua registrada e o caixa vê o aviso', async () => {
    h.posState.mockResolvedValue(live);
    h.emit.mockRejectedValue(Object.assign(new Error('Sem conexão com o servidor. A venda está salva; tente de novo em instantes.'), { code: 'NETWORK' }));
    const onSubmit = vi.fn(async () => ({ id: 'o1', totalAmount: 6, paymentStatus: 'PAID' }));
    await sell(onSubmit);
    await screen.findByLabelText('CPF na nota');
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: /Finalizar Venda/ })); });
    expect(await screen.findByText(/A venda está salva; tente de novo/)).toBeTruthy();
    expect(screen.getByText('Venda registrada')).toBeTruthy();
  });
});
