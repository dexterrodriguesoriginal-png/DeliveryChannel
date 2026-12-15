import { StockExport } from './StockExport';
import React, { useEffect, useRef, useState } from 'react';
import {
  fetchBook,
  quantity,
  movementLabels,
  type Balance,
  type Book,
} from '../../repositories/stockReport';
import { dateTime, type Query } from '../../repositories/salesReport';
export function StockDetail({
  tenant,
  query,
  product,
  onInventory,
  close,
}: {
  tenant: string;
  query: Query;
  product: Balance;
  onInventory?: () => void;
  close: () => void;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  const [page, go] = useState(1);
  const [data, set] = useState<Book>();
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
    fetchBook(tenant, query, product.id, page).then(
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
      <p className="mb-4 text-sm">
        Todos os locais e movimentos do período · São Paulo
      </p>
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
          <StockExport
            tenant={tenant}
            count={data.count}
            query={query}
            product={product.id}
          />
          {onInventory && (
            <button onClick={onInventory} className="min-h-11 underline">
              Abrir no Estoque
            </button>
          )}
          {!data.count && <p>Sem movimentos no período.</p>}
          <div className="flex flex-wrap gap-2">
            {Object.entries(data.totals).map(([group, value]) => (
              <span
                key={group}
                className="rounded-lg bg-teal-50 p-2 text-sm text-teal-900"
              >
                {movementLabels[group as keyof typeof movementLabels]} ·{' '}
                {quantity(value, product.unit)}
              </span>
            ))}
          </div>
          {data.rows.map((r) => (
            <article
              key={r.id}
              className="space-y-1 break-words border-b py-4 text-sm dark:border-slate-700"
            >
              <h3 className="font-bold">
                {r.type === 'OPENING_BALANCE' ? 'Saldo inicial' : r.label} ·{' '}
                {r.quantity > 0 ? '+' : ''}
                {quantity(r.quantity, r.unit)} {r.unit}
              </h3>
              <p>
                {dateTime(r.created_at)} · {r.type} · {r.location}{' '}
                {r.lot_code && '· Lote ' + r.lot_code}
              </p>
              <p>
                {quantity(r.previous_stock, r.unit)} →{' '}
                {quantity(r.new_stock, r.unit)} · {r.created_by_name}{' '}
                {r.order_number != null && '· Pedido #' + r.order_number}
              </p>
              <p>{r.reason}</p>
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
