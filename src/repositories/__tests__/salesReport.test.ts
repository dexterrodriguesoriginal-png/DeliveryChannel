import { it, expect, vi } from 'vitest';
import { salesChannel, money, decimal, fetchSales } from '../salesReport';
const rpc = vi.hoisted(() => vi.fn());
vi.mock('../../lib/supabase', () => ({ supabase: { rpc } }));
it('matches SQL precedence', () => {
  const pos = { origin: 'pos', fulfillment_type: 'DELIVERY' };
  expect(
    [
      { ...pos, waiter_id: 'w', totem_device_id: 't' },
      { ...pos, waiter_id: 'w' },
      { ...pos, tab_id: 't' },
      { ...pos, fulfillment_type: 'DINE_IN' },
      pos,
      { fulfillment_type: 'DELIVERY' },
      { fulfillment_type: 'PICKUP' },
      {},
    ].map(salesChannel),
  ).toEqual([
    'TOTEM',
    'MESA',
    'MESA',
    'MESA',
    'BALCAO_PDV',
    'DELIVERY',
    'RETIRADA',
    'OUTROS',
  ]);
});
it('formats pt-BR', () => {
  expect(money(1234.56)).toMatch(/R\$\s1\.234,56/);
  expect(decimal(2.5)).toBe('2,5');
});
it('passes the full query and propagates RPC failure', async () => {
  rpc.mockResolvedValue({ error: new Error('FORBIDDEN') });
  await expect(
    fetchSales('t', { from: 'a', to: 'b', filters: { channel: 'TOTEM' } }, 2),
  ).rejects.toThrow('FORBIDDEN');
  expect(rpc).toHaveBeenCalledWith('report_sales', {
    p_tenant: 't',
    p_from: 'a',
    p_to: 'b',
    p_filters: { channel: 'TOTEM', page: 2 },
  });
});
