import { ProfitExport } from './ProfitExport';
import React, { useEffect, useRef, useState } from 'react';
import {
  fetchProfitDetail,
  percentage,
  type Detail,
  type ProfitRow,
} from '../../repositories/profitability';
import {
  money,
  decimal,
  channels,
  dateTime,
  type Query,
} from '../../repositories/salesReport';
export function ProfitDetail({
  tenant,
  query,
  product,

  close,
}: {
  tenant: string;
  query: Query;
  product: ProfitRow;

  close: () => void;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  const [page, go] = useState(1);
  const [data, set] = useState<Detail>();
  const [error, fail] = useState(false);
  const [revision, retry] = useState(0);
  useEffect(() => {
    const dialog = ref.current!;
    dialog.showModal();
    return () => dialog.close();
  }, []);
  useEffect(() => {
    let current = true;
    fail(false);
    set(undefined);
    fetchProfitDetail(tenant, query, product.product_id!, page).then(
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
  }, [tenant, query, product, page, revision]);
  return (
    <dialog
      ref={ref}
      aria-labelledby="product-name"
      onCancel={close}
      onKeyDown={(event) => {
        if (event.key === 'Escape') close();
      }}
      className="m-auto max-h-[90dvh] w-[94vw] max-w-xl rounded-3xl bg-white p-5 text-slate-900 shadow-xl backdrop:bg-black/50 dark:bg-slate-900 dark:text-white"
    >
      <header className="flex items-center justify-between gap-2">
        <h2 className="text-lg font-bold" id="product-name">
          {product.name}
        </h2>
        <button className="min-h-11 px-2" onClick={close}>
          Fechar
        </button>
      </header>
      <p className="mb-4 text-sm">Todos os canais do período · São Paulo</p>
      {error ? (
        <button
          className="min-h-11 underline"
          onClick={() => retry((v) => v + 1)}
        >
          Tentar de novo
        </button>
      ) : !data ? (
        <p role="status">Carregando lançamentos…</p>
      ) : (
        <>
          <ProfitExport
            tenant={tenant}
            count={data.count}
            query={query}
            product={product.product_id!}
          />
          <p className="my-3">
            Receita {money(data.totals.revenue ?? 0)} · Lucro{' '}
            {data.totals.profit == null ? '—' : money(data.totals.profit)} ·
            Margem {percentage(data.totals.margin_percent)}
          </p>
          {!data.count && <p>Sem movimentos no período.</p>}
          {data.rows.map((line, i) => (
            <article
              key={i}
              className="my-3 space-y-2 rounded-2xl border p-4 text-sm"
            >
              <h3 className="font-bold">
                Pedido #{line.order_number} · {channels[line.channel]}
              </h3>
              <p>{dateTime(line.created_at)}</p>
              {line.restocked != null && (
                <b>Devolução · {line.restocked ? 'Reposto' : 'Avariado'}</b>
              )}
              <p>
                Quantidade {decimal(line.quantity)} · Receita{' '}
                {money(line.revenue)}
              </p>
              <p>
                {line.origin_label}{' '}
                {line.unit_cost != null &&
                  ' · ' + money(line.unit_cost) + '/un.'}
              </p>
              <p>
                Lucro {line.profit == null ? '—' : money(line.profit)} · Margem{' '}
                {percentage(line.margin_percent)}
              </p>
            </article>
          ))}
          {data.count > 50 && (
            <footer className="flex items-center justify-between">
              <button
                className="min-h-11 disabled:opacity-50"
                disabled={page === 1}
                onClick={() => go(page - 1)}
              >
                Anterior
              </button>
              {page} / {Math.ceil(data.count / 50)}
              <button
                className="min-h-11 disabled:opacity-50"
                disabled={page * 50 >= data.count}
                onClick={() => go(page + 1)}
              >
                Próxima
              </button>
            </footer>
          )}
        </>
      )}
    </dialog>
  );
}
