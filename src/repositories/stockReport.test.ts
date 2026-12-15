import { expect, it, vi } from 'vitest';
vi.mock('../lib/supabase', () => ({ supabase: {} }));
import { movementGroups as map, movementLabels, quantity } from './stockReport';
import { money } from './salesReport';
it('maps all ledger types and formats units', () => {
  expect(Object.keys(map)).toHaveLength(20);
  expect(map.VENDA).toBe(map.SALE);
  expect(map.ESTORNO).toBe(map.CANCEL_RELEASE);
  expect(movementLabels[map.DAMAGE]).toBe('Perda');
  expect(quantity(1.234)).toBe('1,234');
  expect(quantity(1.2, 'un')).toBe('1');
  expect(money(1234.56)).toMatch(/1\.234,56/);
});
