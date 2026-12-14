import { it, expect } from 'vitest';
import { methods, money, dateTime } from './salesReport';
import { cashMethods, signedAmount, sumAmounts } from './cashReport';
it('normalizes register and sales codes', () => {
  expect(Object.values(cashMethods)).toEqual(Object.values(methods));
  expect(cashMethods.VOUCHER).toBe('Vale-refeição');
});
it('keeps signed adjustments and subtracts refunds and withdrawals', () => {
  expect(
    sumAmounts({
      opening: 10,
      sale: 5,
      withdrawal: signedAmount('WITHDRAWAL', 3),
      refund: signedAmount('REFUND', 4),
      adjustment: signedAmount('ADJUSTMENT', -1),
    }),
  ).toBe(7);
  expect(sumAmounts(null)).toBeNull();
  expect(money(1234.56)).toMatch(/R\$\s1\.234,56/);
  expect(dateTime('2026-05-01T02:59Z')).toContain('30/04/2026');
});
