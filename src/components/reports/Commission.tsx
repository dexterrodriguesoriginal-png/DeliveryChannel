import { CommissionExport } from './CommissionExport';
import { CommissionDetail } from './CommissionDetail';
import React, { useEffect, useMemo, useState } from 'react';
import {
  cards,
  fetchCommission,
  pct,
  type CommissionReport,
  type Member,
} from '../../repositories/commission';
import { money } from '../../repositories/salesReport';
import { Avatar } from './CommissionRules';
import { Indicator, Line, Bar } from '../charts/SalesCharts';
import './print.css';
import { readFilters, FilterBar, type ReportUrl } from './Filters';
type Props = ReportUrl & {
  tenant: string;
  store: string;
  logo?: string;
  onConfigure?: () => void;
};
export default function Commission(props: Props) {
  return (
    <CommissionPage key={props.tenant + props.params.toString()} {...props} />
  );
}
function CommissionPage({
  tenant,
  params,
  change,
  store,
  logo,
  onConfigure,
}: Props) {
  const state = useMemo(() => readFilters(params), [params]);
  const [page, setPage] = useState(1);
  const [revision, reload] = useState(0);
  const [data, set] = useState<CommissionReport>();
  const [failed, fail] = useState(false);
  const [member, open] = useState<Member>();
  useEffect(() => {
    if (state.invalid) return;
    let current = true;
    set(undefined);
    fail(false);
    fetchCommission(tenant, state.query, page).then(
      (r) => {
        if (current) set(r);
      },
      () => {
        if (current) fail(true);
      },
    );
    return () => {
      current = false;
    };
  }, [tenant, state, page, revision]);
  return (
    <section
      aria-label="Relatório de comissão"
      className="sales-sheet cash-sheet min-w-0 space-y-5 text-slate-900 dark:text-slate-100"
    >
      <header className="hidden items-center gap-3 print:flex">
        {logo && <img alt="" className="size-12 object-contain" src={logo} />}
        <h2>{store} · Relatório de comissão</h2>
      </header>
      {onConfigure && (
        <button
          className="min-h-11 rounded-xl bg-teal-700 px-4 font-semibold text-white print:hidden"
          onClick={onConfigure}
        >
          Configurar regras
        </button>
      )}
      <FilterBar state={state} change={change} options={data?.options} />
      {state.invalid ? (
        <p role="alert">Escolha um período válido de até 366 dias.</p>
      ) : failed ? (
        <div role="alert">
          Não foi possível carregar a comissão.{' '}
          <button
            className="min-h-11 px-3 underline"
            onClick={() => reload((v) => v + 1)}
          >
            Tentar de novo
          </button>
        </div>
      ) : !data ? (
        <div
          role="status"
          aria-label="Carregando comissão"
          className="grid gap-4 sm:grid-cols-3"
        >
          {[1, 2, 3, 4, 5, 6].map((i) => (
            <div
              key={i}
              className="h-32 animate-pulse rounded-2xl bg-slate-100 dark:bg-slate-800"
            />
          ))}
        </div>
      ) : (
        <>
          {data.kpis.staff_count > 50 && (
            <p className="hidden print:block">
              Funcionários na página {page} de{' '}
              {Math.ceil(data.kpis.staff_count / 50)} · Indicadores do período
              completo
            </p>
          )}
          <CommissionExport
            tenant={tenant}
            query={state.query}
            count={data.kpis.staff_count}
          />
          <CommissionCards data={data} open={open} />
          {member && (
            <CommissionDetail
              member={member}
              tenant={tenant}
              query={state.query}
              close={() => open(undefined)}
            />
          )}
          {data.kpis.staff_count > 50 && (
            <div className="flex items-center justify-between print:hidden">
              <button
                className="min-h-11 px-3 disabled:opacity-50"
                disabled={page === 1}
                onClick={() => setPage(page - 1)}
              >
                Anterior
              </button>
              {page} / {Math.ceil(data.kpis.staff_count / 50)}
              <button
                className="min-h-11 px-3 disabled:opacity-50"
                disabled={page * 50 >= data.kpis.staff_count}
                onClick={() => setPage(page + 1)}
              >
                Próxima
              </button>
            </div>
          )}
        </>
      )}
    </section>
  );
}
const panel =
  'min-w-0 rounded-2xl border border-slate-200 bg-white p-4 shadow-sm dark:border-slate-700 dark:bg-slate-900';
function CommissionCards({
  data,
  open,
}: {
  data: CommissionReport;
  open: (s: Member) => void;
}) {
  const k = data.kpis;
  return (
    <>
      {!data.has_rules && (
        <p className="rounded-xl bg-amber-50 p-4 text-amber-950">
          Ainda não há regras. O proprietário pode configurá-las em Financeiro &
          Taxas.
        </p>
      )}
      {!k.staff_count && (
        <h3 className="py-4 text-center font-semibold">
          Nenhuma comissão neste período
        </h3>
      )}
      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
        {(Object.keys(cards) as (keyof typeof cards)[]).map((key) => (
          <Indicator
            key={key}
            title={cards[key]}
            value={k[key]}
            delta={data.delta[key]}
            count={key === 'effective_percent'}
            inverse={key === 'returns_commission'}
          >
            {key === 'unassigned_sales' && <p>{k.unassigned_orders} pedidos</p>}
            {key === 'commission' && (
              <p>
                {k.orders} pedidos · {k.staff_count} funcionários
              </p>
            )}
          </Indicator>
        ))}
      </div>
      {!!k.staff_count && (
        <>
          <div className="grid gap-4 lg:grid-cols-2">
            <article className={panel}>
              <h3 className="font-semibold">
                Comissão por {data.grain === 'hour' ? 'hora' : 'dia'}
              </h3>
              <Line
                label="Comissão no período"
                points={data.series.map(({ stamp, commission }) => ({
                  name:
                    stamp.slice(5, 10).split('-').reverse().join('/') +
                    (data.grain === 'hour' ? ' ' + stamp.slice(11, 16) : ''),
                  value: commission,
                }))}
              />
            </article>
            <article className={panel}>
              <h3 className="font-semibold">Comissão por funcionário</h3>
              <Bar
                label="Comissão por funcionário"
                points={data.by_staff.map((s) => ({
                  name: s.name,
                  value: s.commission,
                }))}
              />
            </article>
          </div>
          <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-3">
            {data.by_staff.map((s) => (
              <button
                key={s.user_id}
                aria-label={'Ver detalhes de ' + s.name}
                onClick={() => open(s)}
                className={
                  panel +
                  ' space-y-3 break-words text-left hover:border-teal-500 focus-visible:ring-2'
                }
              >
                <span className="flex items-center gap-3">
                  <Avatar {...s} />
                  <span className="min-w-0">
                    <b>{s.name}</b>
                    <small className="block">
                      {(s.role && data.options.role?.[s.role]) ||
                        s.role ||
                        'Sem função'}
                    </small>
                  </span>
                </span>
                <span className="block text-sm text-teal-700 dark:text-teal-300">
                  {s.rule_label}
                </span>
                <strong
                  className={
                    'block text-2xl tabular-nums ' +
                    (s.commission < 0 ? 'text-rose-600' : '')
                  }
                >
                  {money(s.commission)}
                </strong>
                <span className="block text-sm">
                  {s.orders} pedidos · Base {money(s.base)} ·{' '}
                  {pct(s.effective_percent)}
                </span>
                {!!s.returns_commission && (
                  <span className="block text-sm text-rose-700 dark:text-rose-300">
                    Devoluções {money(-s.returns_commission)}
                  </span>
                )}
                <span className="block text-sm font-semibold print:hidden">
                  Ver detalhes →
                </span>
              </button>
            ))}
          </div>
        </>
      )}
    </>
  );
}
