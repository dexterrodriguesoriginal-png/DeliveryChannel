import { useEffect, useState } from 'react';
import { CheckCircle2, CircleDashed, TriangleAlert, RefreshCw, ChevronRight } from 'lucide-react';
import { migration, type Checklist, type StepId } from './cutover';
import { panelRouteHash } from '../lib/panelRoute';
import { toPdvError } from './pdvErrors';

const destinations: Record<StepId, string> = {
  register: 'registers',
  device: 'registers',
  operators: 'est-team',
  rules: 'rules',
  products: 'est-products',
  design: 'est-pdv-appearance',
  scale: 'rules',
  totem: 'est-orders',
  legacy: 'est-reports',
  fiscal: 'est-modules',
};

export function MigrationPanel({ tenant, owner }: { tenant: string; owner: boolean }) {
  const [data, setData] = useState<Checklist>();
  const [busy, setBusy] = useState(true);
  const [error, setError] = useState('');
  const [reload, refresh] = useState(0);
  useEffect(() => {
    let alive = true;
    setBusy(true);
    setError('');
    migration(tenant)
      .then(
        (d) => {
          if (alive) setData(d);
        },
        (e) => {
          if (alive) setError(toPdvError(e).message);
        },
      )
      .finally(() => {
        if (alive) setBusy(false);
      });
    return () => {
      alive = false;
    };
  }, [tenant, reload]);
  const required = data?.items.filter((i) => i.required) ?? [];
  const count = required.filter((i) => i.status === 'ok').length;
  const action = data?.enabled ? 'Voltar ao PDV antigo' : 'Ativar PDV novo';
  async function toggle() {
    if (!data || busy || !window.confirm(action + ' para toda a loja?')) return;
    setBusy(true);
    setError('');
    try {
      setData(await migration(tenant, !data.enabled));
    } catch (e) {
      setError(toPdvError(e).message);
    } finally {
      setBusy(false);
    }
  }
  return (
    <section
      aria-labelledby="migration-title"
      className="rounded-3xl border border-slate-200 bg-white p-5 text-sm text-slate-900 shadow-sm dark:border-slate-700 dark:bg-slate-900 dark:text-slate-100 sm:p-7"
    >
      <div className="flex items-center justify-between gap-3">
        <h3 className="text-xl font-bold" id="migration-title">
          Migrar para o PDV novo
        </h3>
        <button
          type="button"
          disabled={busy}
          aria-label="Atualizar checklist"
          onClick={() => refresh((x) => x + 1)}
          className="rounded-full border p-3"
        >
          <RefreshCw size={18} />
        </button>
      </div>
      {busy && <p role="status">Atualizando…</p>}
      {error && (
        <p role="alert" className="my-3 text-red-700 dark:text-red-300">
          {error}
        </p>
      )}
      {data && (
        <>
          <p className="mt-3">
            {data.enabled ? 'PDV novo ativo' : 'PDV antigo ativo'} · {count} de {required.length} passos
            obrigatórios concluídos
          </p>
          <progress
            aria-label="Passos obrigatórios"
            className="my-3 h-2 w-full accent-emerald-600"
            value={count}
            max={required.length || 1}
          />
          {!data.allowlisted && (
            <aside className="my-3 rounded-xl bg-slate-100 p-4 dark:bg-slate-800">
              <strong>Não liberado para sua loja</strong>
              <p>A plataforma libera o PDV novo por loja.</p>
            </aside>
          )}
          {!data.enabled && !data.ready && (
            <p className="mb-3">
              Se ainda não há caixa, aparelho ou regras, solicite o preparo à plataforma. O cadastro
              local exige o PDV novo ativo.
            </p>
          )}
          <ul className="space-y-1">
            {data.items.map((item) => {
              const Icon =
                item.status === 'ok' ? CheckCircle2 : item.required ? CircleDashed : TriangleAlert;
              const page = destinations[item.id];
              const local = page === 'rules' || page === 'registers';
              const body = (
                <>
                  <Icon
                    size={20}
                    className={
                      item.status === 'ok' ? 'shrink-0 text-emerald-600' : 'shrink-0 text-amber-600'
                    }
                  />
                  <span className="flex-1">
                    {item.label}
                    <span className="block text-sm opacity-80">
                      {item.required ? 'Obrigatório' : 'Informativo'} · {item.status}
                    </span>
                  </span>
                  <ChevronRight size={16} />
                </>
              );
              const style =
                'flex w-full items-center gap-3 rounded-xl p-3 text-left hover:bg-slate-100 dark:hover:bg-slate-800';
              return (
                <li key={item.id}>
                  {local ? (
                    <button
                      type="button"
                      className={style}
                      onClick={() => {
                        if (!data.enabled) {
                          setError(
                            'Solicite à plataforma o preparo dos caixas, aparelhos e regras antes da ativação.',
                          );
                          return;
                        }
                        const target = document.getElementById(
                          page === 'rules' ? 'pdv-rules' : 'pdv-registers-title',
                        );
                        if (!target) {
                          setError(
                            'Área indisponível. Verifique suas permissões e atualize o checklist.',
                          );
                          return;
                        }
                        if (page === 'rules') target.click();
                        target.focus();
                        target.scrollIntoView?.({ block: 'center' });
                      }}
                    >
                      {body}
                    </button>
                  ) : (
                    <a className={style} href={panelRouteHash({ page })}>
                      {body}
                    </a>
                  )}
                </li>
              );
            })}
          </ul>
          {data.enabled && data.open && <p className="my-3">Feche os caixas abertos antes de voltar.</p>}
          {owner && (data.enabled || data.allowlisted) && (
            <button
              type="button"
              disabled={busy || (data.enabled ? data.open : !data.ready)}
              onClick={toggle}
              className="mt-4 w-full rounded-xl bg-emerald-700 px-4 py-3 text-base font-semibold text-white disabled:opacity-50"
            >
              {action}
            </button>
          )}
        </>
      )}
    </section>
  );
}
