import { CommissionExport } from './CommissionExport';
import React, { useRef, useEffect, useState } from 'react';
import {
  fetchDetail,
  pct,
  type Member,
  type Detail,
} from '../../repositories/commission';
import {
  dateTime,
  channels,
  money,
  type Query,
} from '../../repositories/salesReport';
export function CommissionDetail({
  tenant,
  query,
  member,
  close,
}: {
  tenant: string;
  query: Query;
  member: Member;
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
    fetchDetail(tenant, query, member.user_id, page).then(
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
  }, [tenant, query, member, page, revision]);
  return (
    <dialog
      ref={ref}
      aria-labelledby="member-name"
      onCancel={close}
      className="m-auto max-h-[90dvh] w-[94vw] max-w-xl rounded-3xl bg-white p-5 text-slate-900 shadow-xl backdrop:bg-black/50 dark:bg-slate-900 dark:text-white"
    >
      <header className="flex items-center justify-between gap-2">
        <h2 className="text-lg font-bold" id="member-name">
          {member.name}
        </h2>
        <button className="min-h-11 px-2" onClick={close}>
          Fechar
        </button>
      </header>
      <p className="mb-4 text-sm">
        Todos os canais e caixas do período · São Paulo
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
          <CommissionExport
            tenant={tenant}
            query={query}
            count={data.count}
            staff={member.user_id}
          />
          {data.rows.map((r, i) => (
            <article
              key={i}
              className="space-y-1 border-b py-4 text-sm dark:border-slate-700"
            >
              <div className="flex flex-wrap justify-between gap-2 font-bold">
                <h3>
                  {r.type === 'RETURN' ? 'Devolução' : 'Venda'} #
                  {r.order_number}
                </h3>
                <span className={r.type === 'RETURN' ? 'text-rose-600' : ''}>
                  {money(r.commission)}
                </span>
              </div>
              <p>
                {dateTime(r.created_at)} · {channels[r.channel]}
              </p>
              <p>
                Base {money(r.base)} × {pct(r.percent)}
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
