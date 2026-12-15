import { StockExport } from './StockExport';
import { StockDetail } from './StockDetail';
import React, { useMemo, useState, useEffect } from 'react';
import { Package } from 'lucide-react';
import {
  fetchStock,
  quantity,
  situations,
  movementLabels,
  type StockReport,
  type Balance,
} from '../../repositories/stockReport';
import { dateTime } from '../../repositories/salesReport';

import { Indicator, Line, Donut } from '../charts/SalesCharts';
import './print.css';
import { readFilters, FilterBar, type ReportUrl } from './Filters';
type Props = ReportUrl & {
  tenant: string;
  store: string;
  logo?: string;
  onInventory?: () => void;
};
export default function Stock(props: Props) {
  return <StockPage key={props.tenant + props.params.toString()} {...props} />;
}
function StockPage({
  tenant,
  params,
  change,
  store,
  logo,
  onInventory,
}: Props) {
  const state = useMemo(() => readFilters(params), [params]);
  const [page, setPage] = useState(1);
  const [revision, reload] = useState(0);
  const [data, set] = useState<StockReport>();
  const [failed, fail] = useState(false);
  const [product, open] = useState<Balance>();
  useEffect(() => {
    if (state.invalid) return;
    let current = true;
    set(undefined);
    fail(false);
    fetchStock(tenant, state.query, page).then(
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
      aria-label="Relatório de estoque"
      className="sales-sheet cash-sheet min-w-0 space-y-5 text-slate-900 dark:text-slate-100"
    >
      <header className="hidden items-center gap-3 print:flex">
        {logo && <img alt="" className="size-12 object-contain" src={logo} />}
        <h2>{store} · Relatório de estoque</h2>
      </header>
      <FilterBar state={state} change={change} options={data?.options} />
      {state.invalid ? (
        <p role="alert">Escolha um período válido de até 366 dias.</p>
      ) : failed ? (
        <div role="alert">
          Não foi possível carregar o estoque.{' '}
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
          aria-label="Carregando estoque"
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
              Produtos na página {page} de {Math.ceil(data.count / 50)} ·
              Indicadores do período completo
            </p>
          )}
          <StockExport tenant={tenant} count={data.count} query={state.query} />
          <StockCards data={data} open={open} />
          {product && (
            <StockDetail
              product={product}
              tenant={tenant}
              query={state.query}
              onInventory={onInventory}
              close={() => open(undefined)}
            />
          )}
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
function Item({
  p,
  open,
  compact = false,
}: {
  p: Balance;
  open: (p: Balance) => void;
  compact?: boolean;
}) {
  const [failed, fail] = useState(false);
  const ratio =
    p.min_stock > 0
      ? Math.min(100, Math.max(0, (p.available / p.min_stock) * 100))
      : p.available > 0
        ? 100
        : 0;
  const tone =
    p.status === 'OK'
      ? 'bg-teal-100 text-teal-900'
      : p.status === 'OUT_OF_STOCK'
        ? 'bg-rose-100 text-rose-900'
        : 'bg-amber-100 text-amber-950';
  return (
    <button
      className={
        panel +
        ' w-full space-y-3 text-left hover:border-teal-500 focus-visible:ring-2'
      }
      onClick={() => open(p)}
      aria-label={'Ver movimentos de ' + p.name + ' em ' + p.location}
    >
      <span className="flex items-center gap-3">
        <span className="grid size-12 shrink-0 place-items-center overflow-hidden rounded-xl bg-teal-50 text-teal-800">
          {p.image_url && !failed ? (
            <img
              src={p.image_url}
              alt=""
              loading="lazy"
              onError={() => fail(true)}
              className="size-12 object-cover"
            />
          ) : (
            <Package />
          )}
        </span>
        <span className="min-w-0 break-words">
          <b>{p.name}</b>
          <small className="block">
            {p.category} · {p.location}
          </small>
        </span>
      </span>
      <span className="flex flex-wrap items-center justify-between gap-2">
        <strong>
          {quantity(p.available, p.unit)} {p.unit}
        </strong>
        <span
          className={'rounded-full px-2 py-1 text-xs font-semibold ' + tone}
        >
          {situations[p.status]}
        </span>
      </span>
      <span className="block h-2 rounded-full bg-slate-200">
        <span
          className={
            'block h-full rounded-full ' +
            (p.status === 'OK' ? 'bg-teal-600' : 'bg-rose-500')
          }
          style={{ width: ratio + '%' }}
        />
      </span>
      <small className="block">
        Disponível · mínimo {quantity(p.min_stock, p.unit)} {p.unit}
      </small>
      {!compact && (
        <span className="block text-sm">
          Cobertura{' '}
          {p.coverage_days == null ? '—' : quantity(p.coverage_days) + ' dias'}
          <small className="block">
            Último movimento ·{' '}
            {p.last_movement_at ? dateTime(p.last_movement_at) : '—'}
          </small>
        </span>
      )}
    </button>
  );
}
function StockCards({
  data,
  open,
}: {
  data: StockReport;
  open: (p: Balance) => void;
}) {
  const k = data.kpis;
  if (!data.count) return <p role="status">Nenhum produto encontrado.</p>;
  const label = (key: string) =>
    movementLabels[key as keyof typeof movementLabels];
  const flows = {
    entries_qty: 'Entradas',
    sales_qty: 'Saídas',
    losses_qty: 'Perdas',
    returns_qty: 'Devoluções',
    adjustments_qty: 'Ajustes',
  };
  return (
    <>
      <h2 className="font-semibold">Saldo atual · Movimentos do período</h2>
      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
        <Indicator
          title="Valor em estoque"
          value={k.inventory_value}
          delta={null}
        />
        <Indicator
          title="Abaixo do mínimo"
          tone="text-rose-700 dark:text-rose-300"
          count
          value={k.below_minimum}
          delta={null}
        >
          Inclui esgotados
        </Indicator>
        <Indicator
          title="Esgotados"
          count
          value={k.out_of_stock}
          delta={null}
        />
        <Indicator
          title="Perdas no período · a custo atual"
          value={k.losses_value}
          delta={null}
        />
        <Indicator
          title="Cobertura média em dias"
          count
          value={k.coverage_days ?? 0}
          display={k.coverage_days == null ? '—' : undefined}
          delta={null}
        />
        <Indicator
          title="SKUs ativos"
          count
          value={k.active_skus}
          delta={null}
        />
      </div>
      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-5">
        {(Object.keys(flows) as (keyof typeof flows)[]).map((key) => (
          <Indicator
            key={key}
            title={flows[key]}
            value={k[key]}
            display={quantity(k[key])}
            delta={data.delta[key]}
            inverse={key === 'losses_qty'}
          />
        ))}
      </div>
      <div className="grid gap-4 lg:grid-cols-2">
        <article className={panel}>
          <h3 className="font-semibold">
            Movimentos por {data.grain === 'hour' ? 'hora' : 'dia'}
          </h3>
          <p className="my-4 text-sm">
            <span className="text-teal-700 dark:text-teal-300">● Entradas</span>
            　
            <span className="text-indigo-600 dark:text-indigo-300">
              ● Saídas
            </span>
            　
            <span className="text-amber-700 dark:text-amber-300">● Perdas</span>
          </p>
          <Line
            label="Entradas, saídas e perdas"
            format={quantity}
            points={data.series.map((s) => ({
              name:
                s.stamp.slice(5, 10).split('-').reverse().join('/') +
                (data.grain === 'hour' ? ' ' + s.stamp.slice(11, 16) : '') +
                ' · Entradas',
              value: s.entries,
            }))}
            overlays={[
              { name: 'Saídas', values: data.series.map((s) => s.sales) },
              { name: 'Perdas', values: data.series.map((s) => s.losses) },
            ]}
          />
        </article>
        <article className={panel}>
          <h3 className="font-semibold">Volume por movimento</h3>
          <Donut
            label="Volume por movimento"
            format={quantity}
            points={Object.entries(data.by_group).map(([key, value]) => ({
              name: label(key),
              value,
            }))}
          />
        </article>
      </div>
      {[data.critical, data.products].map(
        (list, i) =>
          list.length > 0 && (
            <React.Fragment key={i}>
              <h3 className="font-semibold">
                {i ? 'Produtos por local' : 'Produtos críticos'}
              </h3>
              <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
                {list.map((p) => (
                  <Item
                    p={p}
                    key={p.id + p.location_id}
                    open={open}
                    compact={!i}
                  />
                ))}
              </div>
            </React.Fragment>
          ),
      )}
    </>
  );
}
