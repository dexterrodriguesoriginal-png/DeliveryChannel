import { it, expect, vi } from 'vitest';
import { receive, listBills, type Bill } from './api';
import { money } from '../payment/payment';
const rpc = vi.hoisted(() => vi.fn().mockResolvedValue({ data: [] }));
vi.mock('../device/pdvDeviceApi', () => ({ pdvClient: () => ({ rpc }) }));
const bill = { guests: 2, total: 1250, id: 'a' } as Bill;
it('sends net cents and cash change separately', async () => {
  await receive(
    'test',
    bill,
    [
      { method: 'CASH', amount: 250, received: 500 },
      { method: 'CREDIT_CARD', amount: 1000 },
    ],
    'k',
  );
  expect(rpc).toHaveBeenCalledWith('pdv_receive_tab', {
    p_device_token: 'test',
    p_tab: 'a',
    p_client_key: 'k',
    p_payments: [
      { method: 'CASH', amount_cents: 250, change_given_cents: 250 },
      { method: 'CREDIT', amount_cents: 1000, change_given_cents: 0 },
    ],
  });
  expect(money(1250)).toContain('12,50');
});
it('rejects mismatches and unconfirmed Pix', () => {
  expect(() =>
    receive('', bill, [{ method: 'CASH', amount: 1249 }], 'k'),
  ).toThrow(/Faltam/);
  expect(() =>
    receive('', bill, [{ method: 'PIX', amount: 1250 }], 'k'),
  ).toThrow(/indisponível/);
});
it('searches on the server and maps debit for pickup', async () => {
  await listBills('test', 'ORDER', ' 12 ');
  expect(rpc).toHaveBeenLastCalledWith('pdv_list_receivables', {
    p_device_token: 'test',
    p_mode: 'ORDER',
    p_query: '12',
  });
  await receive(
    'test',
    { ...bill, guests: null },
    [{ method: 'DEBIT_CARD', amount: 1250 }],
    'k',
  );
  expect(rpc).toHaveBeenLastCalledWith(
    'pdv_receive_order',
    expect.objectContaining({
      p_order: 'a',
      p_payments: [
        { method: 'DEBIT', amount_cents: 1250, change_given_cents: 0 },
      ],
    }),
  );
});
