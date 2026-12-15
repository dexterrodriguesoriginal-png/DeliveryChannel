import { ProfitExport } from './ProfitExport';
import { ProfitDetail } from './ProfitDetail';
import {
  fetchProfit,
  origins,
  views,
  percentage,
  partialCoverage,
  type ProfitReport,
  type ProfitRow,
} from '../../repositories/profitability';
import { money, decimal } from '../../repositories/salesReport';
import { Package } from 'lucide-react';
import React, { useMemo, useEffect, useState } from 'react';
import { Bar, Line, Donut, Indicator } from '../charts/SalesCharts';
import './print.css';
import { readFilters, FilterBar, type ReportUrl } from './Filters';
type Props = ReportUrl & {
  tenant: string;
  store: string;
  logo?: string;
};
export default function Profit(props: Props) {
  return <ProfitPage key={props.tenant + props.params.toString()} {...props} />;
}
function ProfitPage({ tenant, params, change, store, logo }: Props) {
  const state = useMemo(() => readFilters(params), [params]);
  const [product, open] = useState<ProfitRow>();
  const [page, setPage] = useState(1);
  const [revision, reload] = useState(0);
  const [data, set] = useState<ProfitReport>();
  const [failed, fail] = useState(false);

  useEffect(() => {
    if (state.invalid) return;
    let current = true;
    set(undefined);
    fail(false);
    fetchProfit(tenant, state.query, page).then(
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
      aria-label="Relatório de rentabilidade"
      className="sales-sheet cash-sheet min-w-0 space-y-5 text-slate-900 dark:text-slate-100"
    >
      <header className="hidden items-center gap-3 print:flex">
        {logo && <img alt="" className="size-12 object-contain" src={logo} />}
        <h2>{store} · Relatório de rentabilidade</h2>
      </header>
      <FilterBar state={state} change={change} options={data?.options} />
      {state.invalid ? (
        <p role="alert">Escolha um período válido de até 366 dias.</p>
      ) : failed ? (
        <div role="alert">
          Não foi possível carregar o rentabilidade.{' '}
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
          aria-label="Carregando rentabilidade"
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
          {data.count > 50 && (
            <p className="hidden print:block">
              Itens na página {page} de {Math.ceil(data.count / 50)} ·
              Indicadores do período completo
            </p>
          )}
          {product?.product_id && (
            <ProfitDetail
              tenant={tenant}
              query={state.query}
              product={product}
              close={() => open(undefined)}
            />
          )}
          <ProfitExport
            tenant={tenant}
            count={data.count}
            query={state.query}
          />
          <p className="hidden print:block">
            Visão ·{' '}
            {views[state.query.filters.view as keyof typeof views] ?? 'Produto'}{' '}
            · Margem baixa abaixo de{' '}
            {percentage(Number(state.query.filters.low_margin ?? 20))}
          </p>
          <ProfitCards
            open={open}
            data={data}
            view={state.query.filters.view}
          />
          {data.count > 50 && (
            <div className="flex items-center justify-between print:hidden">
              <button
                className="min-h-11 px-3 disabled:opacity-50"
                disabled={page === 1}
                onClick={() => setPage(page - 1)}
              >
                Anterior
              </button>
              {page} / {Math.ceil(data.count / 50)}
              <button
                className="min-h-11 px-3 disabled:opacity-50"
                disabled={page * 50 >= data.count}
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
const amount = (v: number | null) => (v == null ? '—' : money(v));
function ProfitCards({
  data,
  view,
  open,
}: {
  open: (r: ProfitRow) => void;
  data: ProfitReport;
  view?: string;
}) {
  const { kpis: k, delta, rows, series, low_margin } = data;
  if (!data.count)
    return (
      <p className={panel}>Sem vendas ou devoluções para estes filtros.</p>
    );
  const title = views[view as keyof typeof views] ?? 'Produto';
  const points = Object.entries(origins).map(([key, name]) => ({
    name,
    value: k.coverage_by_origin[key as keyof typeof origins],
  }));
  function cards(items: ProfitRow[]) {
    return (
      <div className="grid gap-3 md:grid-cols-2 xl:grid-cols-3">
        {items.map((r, i) => (
          <article className={panel} key={i}>
            <div className="flex items-center gap-3">
              {r.photo ? (
                <img
                  src={r.photo}
                  loading="lazy"
                  alt=""
                  className="size-12 rounded-xl object-cover"
                />
              ) : r.product_id ? (
                <Package aria-hidden />
              ) : null}
              <h4 className="min-w-0 break-words font-semibold">
                {r.product_id ? (
                  <button
                    className="min-h-11 text-left underline decoration-teal-500 underline-offset-4"
                    aria-label={'Ver detalhes de ' + r.name}
                    onClick={() => open(r)}
                  >
                    {r.name}
                  </button>
                ) : (
                  r.name
                )}
              </h4>
            </div>
            <div className="my-3 flex flex-wrap items-baseline justify-between gap-2">
              <strong
                className={
                  'text-xl ' +
                  ((r.profit ?? 0) < 0
                    ? 'text-rose-600 dark:text-rose-300'
                    : '')
                }
              >
                Lucro {amount(r.profit)}
              </strong>
              <span>Margem {percentage(r.margin_percent)}</span>
            </div>
            <div className="space-y-2 text-sm">
              <p>
                {decimal(r.quantity)} un. · Receita {money(r.revenue)} · Custo{' '}
                {amount(r.cost)}
              </p>
              <p>
                Cobertura {percentage(r.cost_coverage_percent)} ·{' '}
                <span
                  className={
                    'inline-block rounded-full px-2 py-1 ' +
                    (r.origin === 'ESTIMATED'
                      ? 'bg-amber-100 text-amber-900'
                      : r.origin === 'NONE'
                        ? 'bg-slate-100 text-slate-700'
                        : 'bg-teal-100 text-teal-900')
                  }
                >
                  {origins[r.origin]}
                </span>
              </p>
              {r.origin === 'NONE' && <p>Cadastre o custo em Estoque</p>}
            </div>
          </article>
        ))}
      </div>
    );
  }
  return (
    <>
      {partialCoverage(k.cost_coverage_percent) && (
        <p role="note" className="rounded-xl bg-amber-100 p-4 text-amber-950">
          Parte das vendas não tem custo registrado; lucro e margem consideram
          só o que tem custo.
        </p>
      )}
      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
        <Indicator
          title="Lucro"
          value={k.profit ?? 0}
          delta={delta.profit}
          tone={(k.profit ?? 0) < 0 ? 'text-rose-600' : 'text-teal-600'}
        />
        <Indicator
          title="Margem"
          display={percentage(k.margin_percent)}
          value={k.margin_percent ?? 0}
          delta={delta.margin_percent}
        />
        <Indicator
          title="Receita líquida"
          value={k.revenue}
          delta={delta.revenue}
        >
          <p className="mt-2 text-sm">
            Devoluções · {money(k.returns_revenue)}
          </p>
        </Indicator>
        <Indicator title="Custo" value={k.cost ?? 0} delta={delta.cost} inverse>
          <p className="mt-2 text-sm">Avarias · {money(k.damaged_cost)}</p>
        </Indicator>
        <Indicator
          title="Cobertura de custo"
          value={k.cost_coverage_percent}
          display={percentage(k.cost_coverage_percent)}
          delta={delta.cost_coverage_percent}
        >
          <Donut label="Receita por origem do custo" points={points} />
        </Indicator>
        <Indicator
          title="Margem baixa"
          count
          inverse
          value={k.low_margin_count}
          delta={delta.low_margin_count}
        >
          <p className="mt-2 text-sm">
            Produtos com custo zero ou ausente ·{' '}
            {k.zero_or_missing_cost_products}
          </p>
        </Indicator>
      </div>
      <div className="grid gap-4 lg:grid-cols-2">
        <article className={panel}>
          <h3 className="mb-3 font-semibold">Receita × custo × lucro</h3>
          <p className="mb-2 flex flex-wrap gap-3 text-sm">
            <span className="text-teal-600">● Receita</span>
            <span className="text-indigo-500">● Custo</span>
            <span className="text-amber-600">● Lucro</span>
          </p>
          <Line
            label="Receita"
            points={series.map((s) => ({ name: s.name, value: s.revenue }))}
            overlays={[
              { name: 'Custo', values: series.map((s) => s.cost ?? 0) },
              { name: 'Lucro', values: series.map((s) => s.profit ?? 0) },
            ]}
          />
        </article>
        <article className={panel}>
          <h3 className="mb-3 font-semibold">
            Lucro por {title.toLowerCase()}
          </h3>
          <Bar
            label={'Lucro por ' + title}
            points={rows
              .filter((r) => r.profit != null)
              .slice(0, 8)
              .map((r) => ({ name: r.name, value: r.profit! }))}
          />
        </article>
      </div>
      <h3 className="font-semibold">Produtos com margem baixa</h3>
      {low_margin.length ? (
        cards(low_margin)
      ) : (
        <p>Nenhum produto abaixo do limite.</p>
      )}
      <h3 className="font-semibold">Por {title.toLowerCase()}</h3>
      {cards(rows)}
    </>
  );
}
