import { it, expect } from 'vitest';
import { readFilters, updateParams, switchReport } from './Filters';
it('round trips filters and keeps unrelated params', () => {
  const p = updateParams(new URLSearchParams('a=1'), {
    channel: 'MESA',
    period: 'custom',
    from: '2026-05-01',
    to: '2026-05-02',
  });
  expect(readFilters(new URLSearchParams(p.toString())).query).toEqual({
    filters: { channel: 'MESA' },
    from: '2026-05-01T03:00:00.000Z',
    to: '2026-05-03T03:00:00.000Z',
  });
  expect(updateParams(p, { channel: '' }).get('a')).toBe('1');
});
it('uses São Paulo calendar boundaries', () => {
  for (const [period, start] of Object.entries({
    today: '2026-03-31',
    yesterday: '2026-03-30',
    week: '2026-03-25',
    month: '2026-03-01',
    last: '2026-02-01',
  }))
    expect(
      readFilters(
        new URLSearchParams({ period }),
        new Date('2026-04-01T01:00Z'),
      ).start,
    ).toBe(start);
});
it('round trips cash status without leaking sales-only keys', () => {
  const p = updateParams(new URLSearchParams('channel=MESA'), {
    report: 'cash',
    status: 'PENDING',
    payment_method: 'DEBIT',
  });
  expect(readFilters(new URLSearchParams(p.toString())).query.filters).toEqual({
    status: 'PENDING',
    payment_method: 'DEBIT',
  });
  expect(
    readFilters(updateParams(p, { report: 'sales', payment_method: '' })).query
      .filters,
  ).toEqual({ channel: 'MESA' });
});

it('preserves the selected payment across tabs', () => {
  const p = new URLSearchParams('report=sales&payment_method=CREDIT_CARD');
  const cash = updateParams(p, switchReport(p, 'cash'));
  expect(cash.get('payment_method')).toBe('CREDIT');
  expect(updateParams(cash, switchReport(cash, 'sales')).toString()).toBe(
    p.toString(),
  );
});
it('preserva a URL de comissão e restringe os filtros por aba', () => {
  const params = new URLSearchParams(
    'report=commission&role=MANAGER&channel=MESA&status=OPEN',
  );
  expect(readFilters(params).query.filters).toEqual({
    role: 'MANAGER',
    channel: 'MESA',
  });
  params.set('report', 'sales');
  expect(readFilters(params).query.filters).toEqual({ channel: 'MESA' });
  params.set('report', 'commission');
  expect(readFilters(params).query.filters).toEqual({
    role: 'MANAGER',
    channel: 'MESA',
  });
});
