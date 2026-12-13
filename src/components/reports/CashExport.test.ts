import { it, expect } from 'vitest';
import { cashCsv } from './CashExport';
import type { Session } from '../../repositories/cashReport';
it('escapes spreadsheet formulas, quotes and pt-BR amounts', () => {
  const text = cashCsv([
    {
      register: '="A";B',
      operator_name: ' +Ana',
      opened_at: '2026-05-01T02:59Z',
      status: 'CLOSED',
      total: 1200.45,
      difference: { CASH: -1 },
    } as unknown as Session,
  ]);
  expect(text.startsWith('\uFEFFCaixa;Operador;')).toBe(true);
  expect(text).toContain(`"'=""A"";B";"' +Ana"`);
  expect(text).toContain('30/04/2026');
  expect(text).toContain(';1200,45;');
  expect(text.endsWith(';-1,00')).toBe(true);
});
