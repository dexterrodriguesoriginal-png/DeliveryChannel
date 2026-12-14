import { CashExport } from './CashExport';
import { CashDialog } from './CashDetail';
import React, { useEffect, useMemo, useState } from 'react';
import {
  fetchCash,
  type CashReport,
  type Session,
} from '../../repositories/cashReport';
import { CashCards } from './CashCards';
import { readFilters, FilterBar, type ReportUrl } from './Filters';
type Props = ReportUrl & { tenant: string; store: string; logo?: string };
export default function Cash(props: Props) {
  return <CashPage key={props.tenant + props.params.toString()} {...props} />;
}
function CashPage({ tenant, params, change, store, logo }: Props) {
  const state = useMemo(() => readFilters(params), [params]);
  const [page, setPage] = useState(1);
  const [revision, reload] = useState(0);
  const [data, set] = useState<CashReport>();
  const [failed, fail] = useState(false);
  const [session, open] = useState<Session>();
  useEffect(() => {
    if (state.invalid) return;
    let current = true;
    set(undefined);
    fail(false);
    fetchCash(tenant, state.query, page).then(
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
      aria-label="Relatório de caixa"
      className="sales-sheet cash-sheet min-w-0 space-y-5 text-slate-900 dark:text-slate-100"
    >
      <header className="hidden items-center gap-3 print:flex">
        {logo && <img alt="" className="size-12 object-contain" src={logo} />}
        <h2>{store} · Relatório de caixa</h2>
      </header>
      <FilterBar state={state} change={change} options={data?.options} />
      {state.invalid ? (
        <p role="alert">Escolha um período válido de até 366 dias.</p>
      ) : failed ? (
        <div role="alert">
          Não foi possível carregar o caixa.{' '}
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
          aria-label="Carregando caixa"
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
          <CashExport
            tenant={tenant}
            query={state.query}
            data={data}
            page={page}
          />
          {data.count > 50 && (
            <p className="hidden print:block">
              Sessões na página {page} de {Math.ceil(data.count / 50)} ·
              Indicadores do período completo
            </p>
          )}
          <CashCards data={data} open={open} />
          {session && (
            <CashDialog
              tenant={tenant}
              s={session}
              close={() => open(undefined)}
              changed={() => {
                open(undefined);
                setPage(1);
                reload((v) => v + 1);
              }}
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
