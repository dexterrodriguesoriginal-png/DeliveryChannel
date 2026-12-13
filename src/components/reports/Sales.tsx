import { Export } from './Export';
import React, { useState, useMemo, useEffect, useRef } from 'react';
import { Package, ChartNoAxesCombined, X } from 'lucide-react';
import {
  fetchSales,
  metrics,
  channels,
  methods,
  dateTime,
  paymentNames,
  money,
  decimal,
  type SalesReport,
  type Metric,
  type Query,
} from '../../repositories/salesReport';
import { Line, Bar, Donut, Sparkline, Indicator } from '../charts/SalesCharts';
import { FilterBar, readFilters, type ReportUrl } from './Filters';

const action =
  'min-h-11 rounded-xl bg-teal-700 px-4 text-sm font-semibold text-white hover:bg-teal-800 disabled:opacity-50';
function Panel({
  title,
  children,
}: {
  title: string;
  children: React.ReactNode;
}) {
  return (
    <section className="min-w-0 space-y-4 rounded-2xl border border-slate-200 bg-white p-5 shadow-sm dark:border-slate-700 dark:bg-slate-900">
      <h3 className="font-semibold">{title}</h3>
      {children}
    </section>
  );
}
function Details({
  tenant,
  query,
  data,
  close,
}: {
  tenant: string;
  query: Query;
  data: SalesReport;
  close: () => void;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  const [page, setPage] = useState(1);
  const [rows, setRows] = useState(data.detail);
  const [failed, setFailed] = useState(false);
  const [busy, setBusy] = useState(false);
  useEffect(() => {
    ref.current?.showModal();
  }, []);
  async function load(n: number) {
    setBusy(true);
    setFailed(false);
    try {
      setRows((await fetchSales(tenant, query, n)).detail);
      setPage(n);
    } catch {
      setFailed(true);
    } finally {
      setBusy(false);
    }
  }
  return (
    <dialog
      ref={ref}
      onClose={close}
      aria-label="Detalhes das vendas"
      className="m-auto w-[95vw] max-w-5xl rounded-2xl p-5 backdrop:bg-black/50 dark:bg-slate-900 dark:text-white"
    >
      <div className="flex items-center justify-between">
        <h3 className="font-bold">
          Pedidos · {page} / {Math.ceil(data.kpis.orders / 50)}
        </h3>
        <button className="size-11" aria-label="Fechar" onClick={close}>
          <X />
        </button>
      </div>
      <div className="overflow-auto">
        <table className="w-full text-left text-sm">
          <thead>
            <tr>
              {[
                'Pedido',
                'Data',
                'Canal',
                'Operador',
                'Pagamento',
                'Total',
              ].map((h) => (
                <th key={h} className="p-3">
                  {h}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {rows.map((s, i) => (
              <tr key={i} className="border-t *:p-3">
                <td>
                  #{s.order_number}
                  {s.items?.map((item, j) => (
                    <small key={j} className="block">
                      {decimal(item.quantity)} × {item.name}
                    </small>
                  ))}
                </td>
                <td>{dateTime(s.created_at)}</td>
                <td>{channels[s.channel]}</td>
                <td>{s.operator || '—'}</td>
                <td>{paymentNames(s)}</td>
                <td>{money(s.total_amount)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {failed && <p role="alert">Falha ao abrir a página. Tente novamente.</p>}
      <div className="mt-4 flex justify-between">
        <button
          className={action}
          disabled={busy || page === 1}
          onClick={() => load(page - 1)}
        >
          Anterior
        </button>
        <button
          className={action}
          disabled={busy || page * 50 >= data.kpis.orders}
          onClick={() => load(page + 1)}
        >
          Próxima
        </button>
      </div>
    </dialog>
  );
}
function Portrait({ src, name }: { src?: string | null; name?: string }) {
  const [broken, setBroken] = useState(false);
  return (
    <span className="grid size-11 shrink-0 place-items-center overflow-hidden rounded-2xl bg-teal-50 text-teal-800">
      {src && !broken ? (
        <img
          src={src}
          alt=""
          className="size-full object-cover"
          onError={() => setBroken(true)}
        />
      ) : name ? (
        name
          .split(' ')
          .slice(0, 2)
          .map((w) => w[0])
          .join('')
          .toUpperCase()
      ) : (
        <Package />
      )}
    </span>
  );
}
function Dashboard({
  data,
  tenant,
  query,
}: {
  data: SalesReport;
  tenant: string;
  query: Query;
}) {
  const [open, setOpen] = useState(false);
  const points = data.series.map(({ stamp, revenue }) => ({
    name:
      stamp.slice(8, 10) +
      '/' +
      stamp.slice(5, 7) +
      (data.grain === 'hour' ? ' · ' + stamp.slice(11, 13) + 'h' : ''),
    value: revenue,
  }));
  return (
    <>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <p className="text-sm">
          Variação em relação ao período anterior de mesma duração
        </p>
        {data.kpis.orders > 0 && (
          <button
            className={action + ' print:hidden'}
            onClick={() => setOpen(true)}
          >
            Ver detalhes
          </button>
        )}
      </div>
      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
        {(Object.keys(metrics) as Metric[]).map((k) => (
          <Indicator
            key={k}
            metric={k}
            value={data.kpis[k]}
            delta={data.delta[k]}
          >
            {k === 'revenue' && <Sparkline label="Tendência" points={points} />}
          </Indicator>
        ))}
      </div>
      <div className="grid gap-4 lg:grid-cols-2">
        <Panel
          title={'Receita por ' + (data.grain === 'hour' ? 'hora' : 'dia')}
        >
          <p>Pico · {money(Math.max(0, ...points.map((p) => p.value)))}</p>
          <Line label="Receita" points={points} />
        </Panel>
        <Panel title="Canais de venda">
          <Bar
            label="Canais"
            points={data.by_channel.map((x) => ({
              name: channels[x.channel],
              value: x.revenue,
            }))}
          />
        </Panel>
        <Panel title="Formas de pagamento">
          <Donut
            label="Pagamentos"
            points={data.by_payment.map((x) => ({
              name: methods[x.method] || methods.OTHER,
              value: x.revenue,
            }))}
          />
        </Panel>
        <Panel title="Categorias">
          {!data.by_category.length && 'Sem itens no período'}
          {data.by_category.map((x, i) => (
            <div key={i} className="flex justify-between gap-2">
              <span className="break-words">{x.name}</span>
              <b>{money(x.revenue)}</b>
            </div>
          ))}
        </Panel>
        <Panel title="Produtos em destaque">
          {!data.top_products.length && 'Sem produtos no período'}
          {data.top_products.map((x, i) => (
            <div key={i} className="flex items-center gap-3 text-sm">
              <Portrait src={x.photo} />
              <div className="min-w-0 flex-1 break-words">
                {x.name}
                <small className="block">
                  {x.category} · {decimal(x.quantity)} un.
                </small>
              </div>
              <b>{money(x.revenue)}</b>
            </div>
          ))}
        </Panel>
        <Panel title="Equipe por receita">
          {!data.operators.length &&
            'Nenhuma venda vinculada à equipe neste período.'}
          {data.operators.map((x) => (
            <div key={x.staff} className="flex items-center gap-3 text-sm">
              <Portrait src={x.avatar} name={x.name} />
              <div className="min-w-0 flex-1 break-words">
                {x.name}
                <small className="block">
                  {decimal(x.orders)} vendas · Ticket {money(x.average_ticket)}
                </small>
              </div>
              <b>{money(x.revenue)}</b>
            </div>
          ))}
        </Panel>
      </div>
      {open && (
        <Details {...{ tenant, query, data }} close={() => setOpen(false)} />
      )}
    </>
  );
}
export default function Sales({
  tenant,
  store,
  logo,
  params,
  change,
}: ReportUrl & { tenant: string; store: string; logo?: string }) {
  const state = useMemo(() => readFilters(params), [params]);
  const [response, set] = useState<{
    state: typeof state;
    data?: SalesReport;
  }>();
  const [retry, reload] = useState(0);
  useEffect(() => {
    let live = true;
    if (!state.invalid)
      fetchSales(tenant, state.query)
        .then((data) => {
          if (live) set({ state, data });
        })
        .catch(() => {
          if (live) set({ state });
        });
    return () => {
      live = false;
    };
  }, [state, retry, tenant]);
  const data = response?.state === state ? response.data : null;
  return (
    <main className="sales-sheet space-y-5 text-slate-900 dark:text-slate-100">
      <div className="hidden items-center gap-3 print:flex">
        {logo && <img alt="" src={logo} className="size-12 object-contain" />}
        <strong>{store}</strong>
      </div>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h2 className="text-2xl font-bold">Vendas</h2>
        {data && <Export tenant={tenant} query={state.query} data={data} />}
      </div>
      <FilterBar
        state={state}
        change={change}
        options={response?.data?.options}
      />
      {state.invalid ? (
        <p role="alert">Escolha um período válido de até 366 dias.</p>
      ) : response?.state !== state ? (
        <div
          role="status"
          aria-label="Carregando vendas"
          className="grid animate-pulse grid-cols-2 gap-4"
        >
          {Array.from({ length: 6 }, (_, i) => (
            <div
              className="h-36 rounded-2xl bg-slate-200 dark:bg-slate-800"
              key={i}
            />
          ))}
        </div>
      ) : !data ? (
        <div role="alert">
          Não foi possível carregar as vendas.{' '}
          <button
            className={action}
            onClick={() => {
              set(undefined);
              reload((n) => n + 1);
            }}
          >
            Tentar de novo
          </button>
        </div>
      ) : !data.kpis.orders && !data.kpis.returns ? (
        <div className="py-16 text-center">
          <ChartNoAxesCombined className="mx-auto mb-4 size-16 text-teal-600" />
          <h3 className="text-lg font-bold">Nenhuma venda neste período</h3>
          <p>Experimente outro período ou remova um filtro.</p>
        </div>
      ) : (
        <Dashboard data={data} tenant={tenant} query={state.query} />
      )}
    </main>
  );
}
