// @vitest-environment happy-dom
import { scaleApi } from '../../../../repositories/pdvScaleRepository';
vi.mock('../../../../repositories/pdvScaleRepository', () => ({
  scaleApi: {
    get: vi.fn(async () => ({
      enabled: false,
      prefix: '2',
      pluDigits: 5,
      valueDigits: 6,
      valueKind: 'WEIGHT',
    })),
    save: vi.fn(async (_, f) => f),
    products: vi.fn(async () => [{ name: 'Queijo', scalePlu: '0123', soldByWeight: true, priceCents: 3990 }]),
  },
}));
import React from 'react';
import { it, expect, vi, beforeEach, afterEach } from 'vitest';
import { cleanup, render, screen, fireEvent, waitFor } from '@testing-library/react';
import { CashAdmin } from '../CashAdmin';
import { cashAdmin, type CashDetail } from '../../../../repositories/pdvCashAdminRepository';
vi.mock('../../../../repositories/pdvCashAdminRepository', () => ({
  cashAdmin: {
    access: vi.fn(),
    live: vi.fn(),
    history: vi.fn(),
    detail: vi.fn(),
    reconcile: vi.fn(),
    watch: vi.fn(),
    save: vi.fn(),
    settings: vi.fn(),
  },
}));
const repo = vi.mocked(cashAdmin);
const session = {
  id: 's',
  register: { name: 'Balcão', number: 2 },
  operator_name: 'Ana Lima',
  opened_at: '2026-12-11T12:00:00Z',
  closed_at: '2026-12-11T13:00:00Z',
  status: 'CLOSED',
  sale_count: 1,
  total: 56,
  expected: { CASH: 56 },
  counted: { CASH: 55 },
  difference: { CASH: -1 },
  events: [],
  delta: -1,
  approvals: 0,
} as unknown as CashDetail;
const mount = () => render(<CashAdmin tenant="t" />);
const click = async (name: string) => fireEvent.click(await screen.findByText(name));
beforeEach(() => {
  vi.resetAllMocks();
  repo.access.mockResolvedValue({ view: true, reconcile: true });
  repo.watch.mockImplementation((_, __, status) => {
    status(true);
    return vi.fn();
  });
  repo.live.mockResolvedValue([{ ...session, status: 'OPEN' }]);
  repo.history.mockResolvedValue({ items: [session], operators: { op: 'Ana' }, registers: { r: 'Balcão' } });
  repo.detail.mockResolvedValue(session);
});
afterEach(cleanup);
it('oculta o painel sem permissão', async () => {
  repo.access.mockResolvedValue({ view: false, reconcile: false });
  const { container } = mount();
  await waitFor(() => expect(container.childElementCount).toBe(0));
  expect(repo.live).not.toHaveBeenCalled();
});
it('mostra o saldo e omite regras sem permissão de conciliação', async () => {
  repo.access.mockResolvedValue({ view: true, reconcile: false });
  mount();
  expect(await screen.findByText('AL')).toBeTruthy();
  expect(screen.getByText('Dinheiro esperado').parentElement?.textContent).toContain('56,00');
  expect(screen.queryByText('Regras do caixa')).toBeNull();
  expect(screen.getAllByText('Ao vivo')).toHaveLength(2);
});
it('mostra a loja sem turnos', async () => {
  repo.live.mockResolvedValue([]);
  mount();
  expect(await screen.findByText('Nenhum caixa aberto agora')).toBeTruthy();
});
it('aplica período e filtros ao histórico', async () => {
  mount();
  await click('Histórico');
  await click('Hoje');
  await screen.findByText(/Balcão · Ana/);
  fireEvent.change(screen.getByLabelText('Caixa'), { target: { value: 'r' } });
  await waitFor(() =>
    expect(repo.history).toHaveBeenLastCalledWith('t', expect.objectContaining({ register: 'r' }), undefined),
  );
  const f = repo.history.mock.calls.at(-1)![1];
  expect(f.from).toEqual(f.to);
});
it('exige nota e confirmação, depois exibe a trava', async () => {
  repo.detail
    .mockResolvedValueOnce(session)
    .mockResolvedValue({
      ...session,
      status: 'RECONCILED',
      reconciled_at: session.closed_at,
      reconciler: 'Bia',
    });
  mount();
  await click('Histórico');
  await click('Balcão · Ana Lima');
  const button = await screen.findByText('Conciliar');
  expect(button.hasAttribute('disabled')).toBe(true);
  fireEvent.change(screen.getByRole('textbox'), { target: { value: 'Troco' } });
  fireEvent.click(button);
  expect(repo.reconcile).not.toHaveBeenCalled();
  await click('Confirmar conciliação');
  expect(await screen.findByText(/Caixa travado por Bia/)).toBeTruthy();
  expect(repo.reconcile).toHaveBeenCalledWith('t', 's', 'Troco');
  expect(screen.queryByText('Conciliar')).toBeNull();
});
it('valida limite e salva reais com máscara', async () => {
  const rules = {
    pdv_blind_close: true,
    pdv_show_difference: false,
    pdv_withdrawal_limit: 200,
    pdv_close_diff_limit: 5,
  };
  repo.settings.mockResolvedValue(rules);
  repo.save.mockResolvedValue({ ...rules, pdv_withdrawal_limit: 50 });
  mount();
  await click('Regras do caixa');
  const input = await screen.findByLabelText('Sangria acima de');
  fireEvent.change(input, { target: { value: '10000001' } });
  expect(screen.getByText('Salvar regras').hasAttribute('disabled')).toBe(true);
  fireEvent.change(input, { target: { value: '5000' } });
  expect((input as HTMLInputElement).value).toContain('50,00');
  await click('Salvar regras');
  expect(await screen.findByText('Regras salvas.')).toBeTruthy();
  expect(repo.save).toHaveBeenCalledWith('t', { ...rules, pdv_withdrawal_limit: 50 });
});

import { ScalePanel } from '../ScalePanel';
it('testa antes de ligar, impede formato curto e salva', async () => {
  render(<ScalePanel tenant="t" />);
  const input = await screen.findByLabelText('Testar etiqueta');
  fireEvent.change(input, { target: { value: '2001230003500' } });
  expect(await screen.findByText(/PLU 00123 · Queijo .*0,350 kg .*13,97/)).toBeTruthy();
  const digits = screen.getByLabelText('Dígitos do valor');
  fireEvent.change(digits, { target: { value: '5' } });
  const save = screen.getByText('Salvar formato') as HTMLButtonElement;
  expect(save.disabled).toBe(true);
  fireEvent.change(digits, { target: { value: '6' } });
  fireEvent.click(screen.getByRole('switch'));
  fireEvent.click(save);
  await screen.findByText(/Formato salvo/);
  expect(scaleApi.save).toHaveBeenCalledWith('t', expect.objectContaining({ enabled: true }));
});
it('separa devoluções da venda e mostra item, motivo e aprovador', async () => {
  repo.detail.mockResolvedValue({ ...session, return_count: 1, return_total: 2, returns: [{
    id: 'r', number: 44, reason: 'Defeito', total: 2, operator: 'Ana Lima', approver: 'Gil',
    created_at: session.opened_at, refunds: { CASH: 2 },
    items: [{ name: 'Copo', quantity: 1, amount: 2, restocked: false }],
  }] });
  mount();
  await click('Histórico');
  await click('Balcão · Ana Lima');
  expect(await screen.findByText('Venda #44 · Defeito')).toBeTruthy();
  expect(screen.getByText(/Copo \(avariado\)/)).toBeTruthy();
  expect(screen.getByText(/Aprovador Gil/)).toBeTruthy();
});
