// @vitest-environment happy-dom
import React from 'react';
import { afterEach, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { Modes } from './Modes';
import { listBills, receive, type Bill } from './api';
vi.mock('./api', async (original) => ({
  ...(await original<typeof import('./api')>()),
  listBills: vi.fn(),
  receive: vi.fn(),
}));
vi.mock('../device/pdvDeviceApi', () => ({ pdvClient: vi.fn() }));
afterEach(cleanup);
const bill: Bill = {
  id: 'a',
  opened_at: new Date().toISOString(),
  guests: 2,
  label: '7',
  card_number: null,
  short_name: 'Ana',
  status: 'BILL_REQUESTED',
  pending: false,
  paid_pix: false,
  total: 1100,
  subtotal: 1000,
  fee: 100,
  items: [{ quantity: 1, name: 'Café', amount: 1000, round: 1 }],
  channel: 'TABLE',
  agreed: null,
};
function mount(rows: Bill[], theme = 'dark') {
  vi.mocked(listBills).mockResolvedValue(rows);
  render(
    <div className="sale" data-pdv-mode={theme.toUpperCase()}>
      <Modes token="test" online paused={false} cash={vi.fn()} />
    </div>,
  );
  fireEvent.click(screen.getByText('Mesa'));
}
it.each(['light', 'dark'])('mostra o vazio em %s', async (theme) => {
  mount([], theme);
  expect(await screen.findByText('Nenhuma mesa aberta')).toBeTruthy();
});
it('navega entre mesas e bloqueia Pix pendente', async () => {
  mount([bill, { ...bill, id: 'b', pending: true, label: '8' }]);
  await screen.findByText('Conta pedida');
  const search = screen.getByLabelText('Buscar por número ou nome');
  fireEvent.keyDown(search, { key: 'ArrowDown' });
  fireEvent.keyDown(document.activeElement!, { key: 'ArrowRight' });
  expect(document.activeElement?.textContent).toContain('Pix pendente');
  fireEvent.click(document.activeElement!);
  expect(screen.getByText(/^Receber/).hasAttribute('disabled')).toBe(true);
});
it('confere rodadas, soma, troco e comprovante', async () => {
  mount([bill]);
  fireEvent.click(await screen.findByText('Mesa 7'));
  expect(screen.getByText('Rodada 1')).toBeTruthy();
  fireEvent.click(screen.getByText(/^Receber/));
  expect(screen.getByText('PIX').hasAttribute('disabled')).toBe(true);
  const amount = screen.getByLabelText('Valor a pagar');
  fireEvent.change(amount, { target: { value: '10' } });
  expect(
    screen.getByText(/Confirmar recebimento/).hasAttribute('disabled'),
  ).toBe(true);
  fireEvent.change(amount, { target: { value: '11' } });
  fireEvent.change(screen.getByLabelText('Valor recebido'), {
    target: { value: '20' },
  });
  expect(screen.getByText(/Troco/).textContent).toContain('9,00');
  vi.mocked(receive).mockResolvedValue({
    id: 'r',
    created_at: bill.opened_at,
    total: 11,
    label: 'Comanda',
    service_fee: 1,
    payments: [{ method: 'CASH', amount_cents: 1100, change_given_cents: 900 }],
  });
  fireEvent.click(screen.getByText(/Confirmar recebimento/));
  await screen.findByText('Imprimir');
  expect(document.querySelector('.pdv-receipt')?.textContent).toContain('9,00');
  fireEvent.click(screen.getByText('Voltar à lista'));
  expect(await screen.findByText('Mesa 7')).toBeTruthy();
});
it('divide a conta e conserva a chave ao repetir uma confirmação incerta', async () => {
  mount([bill]);
  fireEvent.click(await screen.findByText('Mesa 7'));
  fireEvent.click(screen.getByText(/^Receber/));
  fireEvent.change(screen.getByLabelText('Valor a pagar'), {
    target: { value: '6' },
  });
  fireEvent.click(screen.getByText('Adicionar outra forma'));
  fireEvent.click(screen.getByText('Cartão de débito'));
  const send = vi
    .mocked(receive)
    .mockClear()
    .mockRejectedValue(new Error('timeout'));
  fireEvent.click(screen.getByText(/Confirmar recebimento/));
  await screen.findByText(/Recebimento não confirmado/);
  expect(send.mock.calls[0][2]).toEqual([
    { method: 'CASH', amount: 600 },
    { method: 'DEBIT_CARD', amount: 500 },
  ]);
  fireEvent.click(screen.getByText(/Confirmar recebimento/));
  await screen.findByText(/Recebimento não confirmado/);
  expect(send.mock.calls[1]).toEqual(send.mock.calls[0]);
  fireEvent.keyDown(window, { key: 'Escape' });
  expect(screen.getByText(/^Receber/)).toBeTruthy();
});
it('aceita apenas o Pix existente pelo valor integral', async () => {
  mount([{ ...bill, paid_pix: true }]);
  const input = screen.getByLabelText('Buscar por número ou nome');
  await screen.findByText('Pix confirmado');
  fireEvent.keyDown(input, { key: 'Enter' });
  fireEvent.click(screen.getByText(/^Receber/));
  fireEvent.click(screen.getByText('PIX'));
  expect(screen.getByText('Pagamento integral via PIX')).toBeTruthy();
  expect(screen.queryByText('Adicionar outra forma')).toBeNull();
  expect(screen.queryByText(/Gerar PIX/)).toBeNull();
});
