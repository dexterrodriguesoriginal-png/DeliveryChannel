import React from 'react';
import { Wallet } from 'lucide-react';
import { money, dateTime } from '../../repositories/salesReport';
import {
  statuses,
  indicators,
  sumAmounts,
  type CashMetric,
  type CashReport,
  type Session,
} from '../../repositories/cashReport';
import { Indicator, Line, Bar, Donut } from '../charts/SalesCharts';
const tone = (n: number) =>
  n < 0
    ? 'text-rose-700 dark:text-rose-400'
    : n > 0
      ? 'text-amber-700 dark:text-amber-400'
      : 'text-emerald-700 dark:text-emerald-400';
const panel =
  'min-w-0 space-y-3 rounded-2xl border border-slate-200 bg-white p-4 shadow-sm dark:border-slate-700 dark:bg-slate-900';
export function SessionSummary({ s }: { s: Session }) {
  const diff = sumAmounts(s.difference);
  return (
    <>
      <span className="flex items-center gap-3">
        {s.avatar ? (
          <img
            className="size-11 rounded-full object-cover"
            alt=""
            src={s.avatar}
          />
        ) : (
          <span
            aria-hidden
            className="grid size-11 shrink-0 place-items-center rounded-full bg-teal-100 font-semibold text-teal-900"
          >
            {s.operator_name
              .split(' ')
              .slice(0, 2)
              .map((x) => x[0])
              .join('')
              .toUpperCase()}
          </span>
        )}
        <span className="min-w-0 flex-1">
          <strong>{s.operator_name}</strong>
          <span className="block text-sm">{s.register}</span>
        </span>
        <span className="rounded-full bg-teal-50 px-2 py-1 text-xs font-semibold text-teal-900">
          {statuses[s.status]}
        </span>
      </span>
      <span className="block text-sm">
        Abertura · {dateTime(s.opened_at)}
        <br />
        {s.closed_at ? 'Fechamento · ' + dateTime(s.closed_at) : 'Em andamento'}
      </span>
      <span className="flex flex-wrap justify-between gap-2 border-t pt-3 text-sm">
        Vendas · {money(s.total)}
        {diff != null && (
          <strong className={tone(diff)}>Diferença · {money(diff)}</strong>
        )}
      </span>
    </>
  );
}
export function CashCards({
  data,
  open,
}: {
  data: CashReport;
  open: (s: Session) => void;
}) {
  const { kpis: k, series, sessions } = data;
  if (!data.count && !series.length && !k.shortage && !k.overage)
    return (
      <div className="py-14 text-center">
        <Wallet className="mx-auto mb-4 size-16 text-teal-600" />
        Nenhum movimento de caixa neste período
      </div>
    );
  return (
    <>
      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
        {(Object.keys(indicators) as CashMetric[]).map((m) => (
          <Indicator
            key={m}
            title={indicators[m]}
            value={k[m]}
            delta={data.delta[m]}
            count={m === 'sessions_pending'}
            inverse={m === 'sessions_pending' || m === 'outflow'}
            tone={m === 'closing_difference' ? tone(k[m]) : undefined}
          >
            {m === 'closing_difference' && (
              <p className="mt-2 text-xs">
                Faltas {money(k.shortage)} · Sobras {money(k.overage)}
              </p>
            )}
            {m === 'balance' && (
              <p className="mt-2 text-xs">Fundo de troco {money(k.opening)}</p>
            )}
          </Indicator>
        ))}
      </div>
      <div className="grid gap-4 lg:grid-cols-2">
        <article className={panel + ' lg:col-span-2'}>
          <h3 className="font-semibold">
            Saldo acumulado por {data.grain === 'hour' ? 'hora' : 'dia'}
          </h3>
          <Line
            label="Saldo acumulado"
            points={series.map(({ stamp, balance }) => ({
              name:
                stamp.slice(5, 10).split('-').reverse().join('/') +
                (data.grain === 'hour' ? ' ' + stamp.slice(11, 16) : ''),
              value: balance,
            }))}
          />
        </article>
        <article className={panel}>
          <h3 className="font-semibold">Entradas × saídas</h3>
          <Bar
            label="Entradas e saídas"
            points={[
              { name: 'Entradas', value: k.inflow },
              { name: 'Saídas', value: k.outflow },
            ]}
          />
        </article>
        <article className={panel}>
          <h3 className="font-semibold">Entradas por forma</h3>
          <Donut
            label="Entradas por forma"
            points={data.by_method
              .filter((m) => m.inflow > 0)
              .map((m) => ({ name: m.label, value: m.inflow }))}
          />
        </article>
      </div>
      <h3 className="text-lg font-semibold">Sessões · {data.count}</h3>
      <div className="grid gap-3 lg:grid-cols-2">
        {sessions.map((s) => (
          <button
            key={s.id}
            className={panel + ' break-words text-left hover:border-teal-500'}
            onClick={() => open(s)}
          >
            <SessionSummary s={s} />
          </button>
        ))}
      </div>
    </>
  );
}
