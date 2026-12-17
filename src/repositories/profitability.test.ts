import { expect, it, vi } from 'vitest';
vi.mock('../lib/supabase', () => ({
  supabase: { rpc: vi.fn(async () => ({ data: {} })) },
}));
import { supabase } from '../lib/supabase';
import { money } from './salesReport';
import {
  origins,
  percentage,
  partialCoverage,
  fetchProfit,
} from './profitability';
it('formats Brazilian revenue, coverage and origin labels', () => {
  expect(money(1234.56)).toMatch(/R\$\s1\.234,56/);
  expect(percentage(32.54)).toBe('32,5%');
  expect(percentage(null)).toBe('—');
  expect(Object.values(origins)).toEqual([
    'Custo da venda',
    'Histórico',
    'Estimado',
    'Sem custo',
  ]);
  expect([79.9, 80].map(partialCoverage)).toEqual([true, false]);
});
it('sends a numeric threshold including zero', async () => {
  const filters = { channel: 'MESA', low_margin: '0' };
  await fetchProfit('t', { from: 'a', to: 'b', filters }, 2);
  expect(supabase.rpc).toHaveBeenCalledWith(
    'report_profitability',
    expect.objectContaining({
      p_filters: { channel: 'MESA', low_margin: 0, page: 2 },
    }),
  );
});
