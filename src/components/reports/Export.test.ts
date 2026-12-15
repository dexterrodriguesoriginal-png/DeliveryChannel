import { expect, it } from 'vitest';
import { csv } from './Export';
it('exports Excel pt-BR with escaped quotes and inert formulas', () => {
  const s = csv([
    {
      order_number: 3,
      created_at: '2026-04-01T00:00Z',
      channel: 'MESA',
      operator: '=Ana;"A"',
      methods: ['CASH', 'PIX'],
      total_amount: 1234.5,
      items: null,
    },
  ]);
  expect(s.startsWith('\uFEFFPedido;')).toBe(true);
  expect(s).toContain('31/03/2026');
  expect(s).toContain(`"'=Ana;""A""";"Dinheiro + PIX";1234,50`);
});
