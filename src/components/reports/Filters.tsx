import { views } from '../../repositories/profitability';
import { movementLabels, situations } from '../../repositories/stockReport';
const stockLabels = {
  category_id: 'Categoria',
  product_id: 'Produto',
  location_id: 'Local',
  status: 'Situação',
  movement_group: 'Movimento',
};
import { cashMethods, statuses } from '../../repositories/cashReport';
import React, { useState, useEffect } from 'react';
import {
  channels,
  methods,
  labels,
  type Filters,
  type SalesReport,
} from '../../repositories/salesReport';
const periods = {
  today: 'Hoje',
  yesterday: 'Ontem',
  week: '7 dias',
  month: 'Este mês',
  last: 'Mês passado',
  custom: 'Personalizado',
};
export function switchReport(
  params: URLSearchParams,
  report: string,
): Record<string, string> {
  if (params.get('report') === 'profit' && report !== 'profit')
    return { report, view: '', low_margin: '', status: '', payment_method: '' };
  if (report === 'stock' && params.get('report') === 'stock') return { report };
  if (report === 'stock' || params.get('report') === 'stock')
    return { report, status: '', payment_method: '' };
  const payment = params.get('payment_method');
  if (report === 'commission') return { report };
  if (!payment || !report) return { report };
  const aliases: Record<string, string> =
    report === 'cash'
      ? { CREDIT_CARD: 'CREDIT', DEBIT_CARD: 'DEBIT', MEAL_VOUCHER: 'VOUCHER' }
      : { CREDIT: 'CREDIT_CARD', DEBIT: 'DEBIT_CARD', VOUCHER: 'MEAL_VOUCHER' };
  return {
    report,
    payment_method: Object.hasOwn(aliases, payment)
      ? aliases[payment]
      : payment,
  };
}
const cashLabels = {
  register_id: labels.register_id,
  operator_id: labels.operator_id,
  cash_session_id: labels.cash_session_id,
  payment_method: labels.payment_method,
  status: 'Situação',
};
const commissionLabels = {
  operator_id: 'Funcionário',
  role: 'Função',
  channel: labels.channel,
  register_id: labels.register_id,
};
const profitLabels = {
  view: 'Visão',
  category_id: 'Categoria',
  product_id: 'Produto',
  channel: 'Canal',
  low_margin: 'Margem baixa (%)',
};
type Key =
  | keyof typeof profitLabels
  | keyof typeof stockLabels
  | keyof Filters
  | 'status'
  | 'role';
const filterKeys = (
  cash: boolean,
  commission: boolean,
  stock: boolean,
  profit: boolean,
) =>
  Object.keys(
    profit
      ? profitLabels
      : stock
        ? stockLabels
        : commission
          ? commissionLabels
          : cash
            ? cashLabels
            : labels,
  ) as Key[];
const iso = (d: Date) => d.toISOString().slice(0, 10);
const shift = (day: string, n: number) =>
  iso(new Date(Date.parse(day) + n * 86400000));
function valid(day: string | null) {
  return (
    day &&
    /^\d{4}-\d\d-\d\d$/.test(day) &&
    Number.isFinite(Date.parse(day)) &&
    iso(new Date(day)) === day
  );
}
// Resolve local midnight with Intl, including historical offset changes.
function midnight(day: string) {
  const utc = Date.parse(day);
  const local = new Intl.DateTimeFormat('sv-SE', {
    timeZone: 'America/Sao_Paulo',
    dateStyle: 'short',
    timeStyle: 'medium',
  });
  const offset = utc - Date.parse(local.format(utc).replace(' ', 'T') + 'Z');
  return new Date(utc + offset).toISOString();
}
export function readFilters(params: URLSearchParams, now = new Date()) {
  const today = now.toLocaleDateString('sv-SE', {
    timeZone: 'America/Sao_Paulo',
  });
  const key = params.get('period') as keyof typeof periods;
  const period = Object.hasOwn(periods, key) ? key : 'week';
  const first = today.slice(0, 8) + '01';
  let start = today,
    end = today;
  if (period === 'week') start = shift(today, -6);
  if (period === 'yesterday') start = end = shift(today, -1);
  if (period === 'month') start = first;
  if (period === 'last') {
    end = shift(first, -1);
    start = end.slice(0, 8) + '01';
  }
  if (period === 'custom') {
    const a = params.get('from'),
      b = params.get('to');
    if (a && valid(a)) start = a;
    if (b && valid(b)) end = b;
  }
  const cash = params.get('report') === 'cash';
  const commission = params.get('report') === 'commission';
  const stock = params.get('report') === 'stock';
  const profit = params.get('report') === 'profit';
  const keys = filterKeys(cash, commission, stock, profit);
  const filters: Partial<Record<Key, string>> = {};
  for (const k of keys) if (params.get(k)) filters[k] = params.get(k)!;
  const query = { from: midnight(start), to: midnight(shift(end, 1)), filters };
  return {
    profit,
    stock,
    cash,
    commission,
    start,
    end,
    period,
    query,
    invalid:
      start > end ||
      Date.parse(query.to) - Date.parse(query.from) > 366 * 86400000,
  };
}
export function updateParams(
  params: URLSearchParams,
  changes: Record<string, string>,
) {
  const next = new URLSearchParams(params);
  for (const [k, v] of Object.entries(changes))
    v ? next.set(k, v) : next.delete(k);
  return next;
}
export function useReportUrl() {
  const [params, set] = useState(() => new URLSearchParams(location.search));
  useEffect(() => {
    const sync = () => set(new URLSearchParams(location.search));
    window.addEventListener('popstate', sync);
    return () => window.removeEventListener('popstate', sync);
  }, []);
  function change(changes: Record<string, string>) {
    const next = updateParams(params, changes);
    const url = new URL(location.href);
    url.search = next.toString();
    history.pushState(history.state, '', url);
    set(next);
  }
  return { params, change };
}
export type ReportUrl = ReturnType<typeof useReportUrl>;
export function FilterBar({
  state,
  change,
  options,
}: {
  state: ReturnType<typeof readFilters>;
  change: ReportUrl['change'];
  options?:
    | SalesReport['options']
    | Partial<Record<Key, Record<string, string> | null>>;
}) {
  const {
    period,
    start,
    end,
    query: { filters },
  } = state;
  const keys = filterKeys(
    state.cash,
    state.commission,
    state.stock,
    state.profit,
  );
  const names = {
    ...profitLabels,
    ...stockLabels,
    ...labels,
    ...cashLabels,
    role: 'Função',
    ...(state.stock ? stockLabels : state.commission ? commissionLabels : {}),
  };
  const lists = {
    ...options,
    view: views,
    channel: channels,
    payment_method: state.cash ? cashMethods : methods,
    status: state.stock ? situations : statuses,
    movement_group: Object.fromEntries(
      Object.entries(movementLabels).filter(([key]) => key !== 'RESERVATION'),
    ),
  } as Partial<Record<Key, Record<string, string> | null>>;
  const control =
    'block w-full min-w-0 min-h-11 rounded-xl border border-slate-200 bg-white px-3 text-sm dark:bg-slate-900 dark:border-slate-700';
  return (
    <section aria-label="Filtros" className="space-y-3">
      <div className="grid grid-cols-1 gap-2 sm:grid-cols-2 lg:grid-cols-4 print:hidden">
        <label>
          Período
          <select
            className={control}
            value={period}
            onChange={(e) =>
              change({ period: e.target.value, from: '', to: '' })
            }
          >
            {Object.entries(periods).map(([v, name]) => (
              <option key={v} value={v}>
                {name}
              </option>
            ))}
          </select>
        </label>
        {period === 'custom' && (
          <>
            <label>
              De
              <input
                className={control}
                type="date"
                value={start}
                onChange={(e) => change({ from: e.target.value })}
              />
            </label>
            <label>
              Até
              <input
                className={control}
                type="date"
                value={end}
                onChange={(e) => change({ to: e.target.value })}
              />
            </label>
          </>
        )}
        {keys.map((k) => (
          <label key={k} className="min-w-0">
            {names[k]}
            {k === 'low_margin' ? (
              <input
                type="number"
                min="0"
                max="100"
                step="any"
                placeholder="20"
                className={control}
                defaultValue={filters[k] ?? ''}
                onBlur={(e) => {
                  if (
                    e.currentTarget.reportValidity() &&
                    e.target.value !== (filters[k] ?? '')
                  )
                    change({ [k]: e.target.value });
                }}
                onKeyDown={(e) => {
                  if (e.key === 'Enter') e.currentTarget.blur();
                }}
              />
            ) : (
              <select
                className={control}
                value={filters[k] || (k === 'view' ? 'PRODUCT' : '')}
                onChange={(e) => change({ [k]: e.target.value })}
              >
                {k !== 'view' && <option value="">Todos</option>}
                {filters[k] && !lists[k]?.[filters[k]] && (
                  <option value={filters[k]}>Selecionado</option>
                )}
                {Object.entries(lists[k] || {})
                  .sort((a, b) =>
                    a[1].localeCompare(b[1], 'pt-BR', { numeric: true }),
                  )
                  .map(([v, name]) => (
                    <option value={v} key={v}>
                      {name}
                    </option>
                  ))}
              </select>
            )}
          </label>
        ))}
      </div>
      <div className="flex flex-wrap items-center gap-2 text-sm">
        <span>
          {[start, end]
            .map((s) => s.split('-').reverse().join('/'))
            .join(' – ')}{' '}
          · São Paulo
        </span>
        {keys
          .filter((k) => filters[k])
          .map((k) => (
            <button
              key={k}
              className="min-h-11 max-w-full break-words rounded-full bg-teal-50 px-3 text-teal-900"
              onClick={() => change({ [k]: '' })}
            >
              {names[k]} · {lists[k]?.[filters[k]!] ?? filters[k]}{' '}
              <span className="print:hidden">×</span>
            </button>
          ))}
        {Object.keys(filters).length > 0 && (
          <button
            className="min-h-11 underline print:hidden"
            onClick={() => change(Object.fromEntries(keys.map((k) => [k, ''])))}
          >
            Limpar filtros
          </button>
        )}
      </div>
    </section>
  );
}
