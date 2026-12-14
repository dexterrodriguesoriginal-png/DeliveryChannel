import { expect, it, vi } from 'vitest';
import { pct, fetchCommission, fetchDetail } from './commission';
import { money } from './salesReport';
const rpc = vi.hoisted(() => vi.fn());
vi.mock('../lib/supabase', () => ({ supabase: { rpc } }));
it('formata valores brasileiros e mantém o período nas duas consultas', async () => {
  expect(pct(5.5)).toBe('5,5%');
  expect(money(-2)).toMatch(/-R\$\s2,00/);
  rpc.mockResolvedValue({ data: {} });
  const q = { from: 'a', to: 'b', filters: { channel: 'MESA' } };
  await fetchCommission('t', q, 2);
  expect(rpc).toHaveBeenCalledWith('report_commission', {
    p_tenant: 't',
    p_from: 'a',
    p_to: 'b',
    p_filters: { channel: 'MESA', page: 2 },
  });
  await fetchDetail('t', q, 's');
  expect(rpc).toHaveBeenCalledWith('report_commission_detail', {
    p_tenant: 't',
    p_from: 'a',
    p_to: 'b',
    p_staff: 's',
    p_page: 1,
  });
});
