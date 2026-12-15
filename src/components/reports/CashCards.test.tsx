import React from 'react';
import { renderToStaticMarkup as render } from 'react-dom/server';
import { expect, it } from 'vitest';
import { CashCards } from './CashCards';
import type { CashReport } from '../../repositories/cashReport';
it.each([0, 1, 50])('renders %i session cards', (count) => {
  const data = {
    count,
    sessions: Array.from({ length: count }, (_, id) => ({
      id,
      operator_name: 'Ana',
      opened_at: '2026-01-01',
      status: 'CLOSED',
      difference: { CASH: -1 },
      total: 0,
    })),
    series: Array.from({ length: count }, () => ({
      stamp: '2026-01-01',
      balance: -1,
    })),
    by_method: [],
    kpis: {
      balance: -1,
      inflow: 0,
      outflow: 0,
      opening: 0,
      closing_difference: -1,
      shortage: count ? -1 : 0,
      overage: 0,
      cash_balance: 0,
      sessions_pending: count,
    },
    delta: {},
  } as unknown as CashReport;
  const html = render(<CashCards data={data} open={() => {}} />);
  if (!count) return expect(html).toContain('Nenhum movimento');
  expect(html.match(/<button/g)).toHaveLength(count);
  expect(html).toContain('aria-label="Saldo acumulado');
  expect(html).toContain('text-rose');
  expect(html).toContain('0,00');
});
