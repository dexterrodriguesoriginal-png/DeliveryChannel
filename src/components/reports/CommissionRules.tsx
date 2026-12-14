import React, { useEffect, useState } from 'react';
import { useAuth } from '../../context/AuthContext';
import {
  listRules,
  saveRule,
  endRule,
  pct,
  type Rules,
  type Draft,
  type Target,
  type Rule,
} from '../../repositories/commission';
export function Avatar({ name, avatar }: Target) {
  const style =
    'size-11 shrink-0 rounded-full object-cover grid place-items-center bg-teal-100 font-bold text-teal-900';
  return avatar ? (
    <img src={avatar} alt="" className={style} />
  ) : (
    <span aria-hidden className={style}>
      {name
        .trim()
        .split(/\s+/)
        .slice(0, 2)
        .map((w) => w[0])
        .join('')
        .toUpperCase()}
    </span>
  );
}
export function CommissionRules() {
  const { activeRole, activeTenant } = useAuth();
  return activeRole === 'OWNER' && activeTenant ? (
    <Editor key={activeTenant.id} tenant={activeTenant.id} />
  ) : null;
}
const br = (date: string) => date.split('-').reverse().join('/');
const field =
  'block w-full min-h-11 rounded-xl border bg-white dark:bg-slate-900 dark:border-slate-600 px-3';
const button =
  'min-h-11 rounded-xl px-4 font-semibold bg-teal-700 text-white disabled:opacity-50';
function Editor({ tenant }: { tenant: string }) {
  const today = new Date().toLocaleDateString('sv-SE', {
    timeZone: 'America/Sao_Paulo',
  });
  const [data, set] = useState<Rules>();
  const [revision, reload] = useState(0);
  const [error, fail] = useState(false);
  const [busy, wait] = useState(false);
  const [edit, choose] = useState<(Target & Draft) | null>(null);
  const [value, type] = useState('');
  useEffect(() => {
    let current = true;
    listRules(tenant).then(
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
  }, [revision, tenant]);
  async function submit(message: string, action: () => Promise<unknown>) {
    if (busy || !window.confirm(message)) return;
    wait(true);
    fail(false);
    try {
      await action();
      choose(null);
      set(undefined);
      reload((x) => x + 1);
    } catch {
      fail(true);
    } finally {
      wait(false);
    }
  }
  const num = Number(value.replace(',', '.'));
  const valid = /^\d{1,3}([,.]\d{1,2})?$/.test(value) && num <= 100;
  function target(scope: Draft['scope'], ref: string | null, person: Target) {
    const current = data?.rules.find(
      (r) => r.scope === scope && r.scope_ref === ref && r.valid_from <= today,
    );
    const active = edit?.scope === scope && edit.scope_ref === ref;
    return (
      <button
        key={ref ?? 'default'}
        type="button"
        aria-pressed={active}
        className={
          'flex min-h-11 items-center gap-3 rounded-2xl border p-3 text-left dark:border-slate-700 aria-pressed:ring-2 ring-teal-500 ' +
          (scope === 'DEFAULT' ? 'w-full bg-teal-50 dark:bg-teal-950' : '')
        }
        onClick={() => {
          choose({
            ...person,
            scope,
            scope_ref: ref,
            valid_from: today,
            base: current?.base ?? 'NET_SALES',
            include_delivery_fee: current?.include_delivery_fee ?? false,
            percent: current?.percent ?? 0,
          });
          type(current ? String(current.percent).replace('.', ',') : '');
          document
            .getElementById('commission-editor')
            ?.scrollIntoView?.({ block: 'nearest' });
        }}
      >
        {scope === 'STAFF' && <Avatar {...person} />}
        <span className="flex-1 break-words">{person.name}</span>
        <strong className={scope === 'DEFAULT' ? 'text-2xl' : 'text-sm'}>
          {current ? pct(current.percent) : 'Definir'}
        </strong>
      </button>
    );
  }
  function row(r: Rule, history = false) {
    const future = r.valid_from > today;
    const label = future ? 'Remover' : 'Encerrar hoje';
    return (
      <div
        key={r.id}
        className="flex flex-wrap items-center justify-between gap-2 border-b py-2 text-sm dark:border-slate-700"
      >
        <div>
          <b>
            {r.name} · {pct(r.percent)}
          </b>
          <p>
            {br(r.valid_from)} {r.valid_to && ' – ' + br(r.valid_to)} ·{' '}
            {r.base === 'GROSS' ? 'Bruto' : 'Líquido'}{' '}
            {r.include_delivery_fee && '+ entrega'}
          </p>
        </div>
        {!history && (
          <button
            type="button"
            disabled={busy}
            className="min-h-11 px-2 text-rose-700 dark:text-rose-300"
            onClick={() =>
              submit(label + ' a regra de ' + r.name + '?', () =>
                endRule(tenant, r.id, today),
              )
            }
          >
            {label}
          </button>
        )}
      </div>
    );
  }
  return (
    <section
      id="commissions"
      aria-label="Comissões da equipe"
      className="space-y-4 rounded-3xl border bg-white p-4 text-slate-900 shadow-sm sm:p-6 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-100"
    >
      <h2 className="text-xl font-bold">Comissões da equipe</h2>
      <p className="text-sm">
        Mudar o percentual não altera comissões passadas. A regra por pessoa tem
        prioridade sobre a função e o padrão da loja.
      </p>
      {!data && !error && <p role="status">Carregando regras…</p>}
      {data && (
        <>
          {!data.rules.length && <p>Nenhuma regra ativa ou agendada.</p>}
          <div className="grid gap-5 lg:grid-cols-2">
            <div className="space-y-3">
              {target('DEFAULT', null, { name: 'Padrão da loja' })}
              <h3 className="font-semibold">Por função</h3>
              <div className="flex flex-wrap gap-2">
                {data.roles.map((r) => target('ROLE', r.id, r))}
              </div>
              <h3 className="font-semibold">Por pessoa</h3>
              <div className="grid max-h-72 gap-2 overflow-auto p-1">
                {data.staff.map((s) => target('STAFF', s.user_id, s))}
              </div>
            </div>
            <div
              id="commission-editor"
              className="self-start rounded-2xl bg-slate-50 p-4 dark:bg-slate-800"
            >
              {edit ? (
                <form
                  className="grid gap-3"
                  onSubmit={(e) => {
                    e.preventDefault();
                    if (valid)
                      submit(
                        'Salvar ' +
                          pct(num) +
                          ' para ' +
                          edit.name +
                          ' a partir de ' +
                          br(edit.valid_from) +
                          '?',
                        () =>
                          saveRule(tenant, {
                            scope: edit.scope,
                            scope_ref: edit.scope_ref,
                            percent: num,
                            base: edit.base,
                            include_delivery_fee: edit.include_delivery_fee,
                            valid_from: edit.valid_from,
                          }),
                      );
                  }}
                >
                  <b>{edit.name}</b>
                  <label>
                    Percentual (%)
                    <input
                      required
                      className={field + ' text-xl'}
                      inputMode="decimal"
                      value={value}
                      onChange={(e) => type(e.target.value)}
                    />
                  </label>
                  {!valid && (
                    <small>
                      Informe de 0 a 100 com até duas casas decimais.
                    </small>
                  )}
                  <label>
                    Base
                    <select
                      className={field}
                      value={edit.base}
                      onChange={(e) =>
                        choose({
                          ...edit,
                          base: e.target.value as Draft['base'],
                        })
                      }
                    >
                      <option value="NET_SALES">
                        Valor líquido (recomendado)
                      </option>
                      <option value="GROSS">Valor bruto</option>
                    </select>
                  </label>
                  <label className="flex min-h-11 items-center gap-2">
                    <input
                      role="switch"
                      type="checkbox"
                      className="size-5 accent-teal-700"
                      checked={edit.include_delivery_fee}
                      onChange={(e) =>
                        choose({
                          ...edit,
                          include_delivery_fee: e.target.checked,
                        })
                      }
                    />
                    Incluir taxa de entrega
                  </label>
                  <label>
                    Vale a partir de
                    <input
                      required
                      className={field}
                      type="date"
                      min={today}
                      value={edit.valid_from}
                      onChange={(e) =>
                        choose({ ...edit, valid_from: e.target.value })
                      }
                    />
                  </label>
                  <button className={button} disabled={!valid || busy}>
                    Salvar regra
                  </button>
                </form>
              ) : (
                <p>
                  Selecione o padrão, uma função ou uma pessoa para definir o
                  percentual.
                </p>
              )}
            </div>
          </div>
          {data.rules.length > 0 && (
            <details>
              <summary className="min-h-11 cursor-pointer">
                Vigentes e agendadas ({data.rules.length})
              </summary>
              {data.rules.map((r) => row(r))}
            </details>
          )}
          <details>
            <summary className="min-h-11 cursor-pointer">
              Histórico ({data.history.length})
            </summary>
            {data.history.map((r) => row(r, true))}
          </details>
        </>
      )}
      {error && (
        <div role="alert">
          Não foi possível atualizar as regras. Confira os dados e tente
          novamente.{' '}
          <button
            className={button}
            onClick={() => {
              fail(false);
              reload((x) => x + 1);
            }}
          >
            Recarregar
          </button>
        </div>
      )}
    </section>
  );
}
