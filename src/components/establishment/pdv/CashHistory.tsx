import React, { useState, useRef, useEffect } from 'react';
import { ChevronRight, X, LockKeyhole, Printer } from 'lucide-react';
import {
  cashAdmin,
  type CashCard,
  type CashDetail,
  type CashPage,
  type CashFilters,
} from '../../../repositories/pdvCashAdminRepository';
import { formatBRL as brl, toPdvError } from '../../../pdv/pdvErrors';
import { time, zone, labels, Loading, Failure } from './cashUi';
const words: Record<string, string> = {
  SALE: 'Venda',
  RETURN: 'Devolução',
  OPENING: 'Abertura',
  SUPPLY: 'Suprimento',
  WITHDRAWAL: 'Sangria',
  REFUND: 'Estorno',
  ADJUSTMENT: 'Ajuste',
  CLOSE_DIFFERENCE: 'Diferença no fechamento',
  GRANTED: 'Aprovado',
  DENIED: 'Negado',
  BAD_CREDENTIALS: 'Credenciais inválidas',
  LOCKED: 'Bloqueado',
  RATE_LIMITED: 'Limite de tentativas',
  COFRE: 'Cofre',
  OUTRO: 'Outro',
  REFORCO_TROCO: 'Reforço de troco',
};
function period(days: number) {
  const to = new Date().toLocaleDateString('sv-SE', { timeZone: zone });
  const from = new Date(to + 'T12:00Z');
  from.setUTCDate(from.getUTCDate() - days + 1);
  return { from: from.toISOString().slice(0, 10), to };
}
function Delta({ n }: { n: number }) {
  return (
    <strong className={n < 0 ? 'negative' : n > 0 ? 'positive' : ''}>
      {n > 0 ? '+' : ''}
      {brl(n)}
    </strong>
  );
}
function Status({ s }: { s: CashCard }) {
  return (
    <span className={'ca-chip ' + (s.status === 'RECONCILED' ? 'good' : 'pending')}>
      {s.status === 'RECONCILED' ? 'Conciliado' : s.status === 'OPEN' ? 'Aberto' : 'Não conciliado'}
    </span>
  );
}
type Props = { tenant: string; can: boolean };
export function CashHistory({ tenant, can }: Props) {
  const [f, filter] = useState<CashFilters>(() => ({ ...period(7), register: '', operator: '', status: '' }));
  const [page, set] = useState<CashPage>(),
    [busy, loading] = useState(true),
    [more, next] = useState(false),
    [error, fail] = useState<unknown>(),
    [id, open] = useState('');
  const request = useRef(0);
  async function load(cursor?: string) {
    const seq = ++request.current;
    loading(true);
    fail(null);
    try {
      const data = await cashAdmin.history(tenant, f, cursor);
      if (seq === request.current) {
        set((prev) => ({ ...data, items: cursor ? [...(prev?.items ?? []), ...data.items] : data.items }));
        next(data.items.length >= 50);
      }
    } catch (e) {
      if (seq === request.current) fail(e);
    } finally {
      if (seq === request.current) loading(false);
    }
  }
  useEffect(() => {
    set(undefined);
    void load();
    return () => {
      request.current++;
    };
  }, [tenant, f]);
  return (
    <>
      <div className="ca-row">
        <h3>Histórico</h3>
        <div className="ca-actions">
          {[1, 7, 30].map((n) => (
            <button
              key={n}
              aria-pressed={f.from === period(n).from && f.to === period(n).to}
              onClick={() => filter({ ...f, ...period(n), operator: '', register: '' })}
            >
              {n === 1 ? 'Hoje' : n + ' dias'}
            </button>
          ))}
        </div>
      </div>
      <div className="ca-filters">
        {(['from', 'to'] as const).map((k) => (
          <label key={k}>
            {k === 'from' ? 'Abertura de' : 'Até'}
            <input
              type="date"
              value={f[k]}
              onChange={(e) => filter({ ...f, [k]: e.target.value, operator: '', register: '' })}
            />
          </label>
        ))}
        {(['register', 'operator', 'status'] as const).map((k) => (
          <label key={k}>
            {{ register: 'Caixa', operator: 'Operador', status: 'Situação' }[k]}
            <select value={f[k]} onChange={(e) => filter({ ...f, [k]: e.target.value })}>
              <option value="">{k === 'status' ? 'Fechados' : 'Todos'}</option>
              {Object.entries(
                (k === 'register'
                  ? page?.registers
                  : k === 'operator'
                    ? page?.operators
                    : { OPEN: 'Aberto', CLOSED: 'Não conciliado', RECONCILED: 'Conciliado' }) ?? {},
              ).map(([key, v]) => (
                <option key={key} value={key}>
                  {v}
                </option>
              ))}
            </select>
          </label>
        ))}
      </div>
      {page?.items.map((s) => (
        <button key={s.id} className="ca-entry" onClick={() => open(s.id)}>
          <span>
            <strong>
              {s.register.name} · {s.operator_name}
            </strong>
            <small>{time(s.opened_at, true)}</small>
          </span>
          <Status s={s} />
          <span>
            <small>{s.sale_count} vendas</small>
            {brl(s.total)}
              <small>Devoluções ({s.return_count ?? 0}) · {brl(s.return_total ?? 0)}</small>
          </span>
          {s.difference && (
            <span>
              <small>Dinheiro / geral</small>
              <Delta n={s.difference.CASH} /> / <Delta n={s.delta ?? 0} />
            </span>
          )}
          <ChevronRight size={20} />
        </button>
      ))}
      {busy ? (
        <Loading />
      ) : error ? (
        <Failure error={error} />
      ) : !page?.items.length ? (
        <div className="ca-empty">Nenhum turno para estes filtros.</div>
      ) : null}
      {!busy && more && page && page.items.length > 0 && (
        <button onClick={() => load(page.items.at(-1)?.opened_at)}>Carregar mais</button>
      )}
      {id && <Drawer tenant={tenant} can={can} id={id} close={() => open('')} changed={() => load()} />}
    </>
  );
}
function Drawer({
  tenant,
  can,
  id,
  close,
  changed,
}: Props & { id: string; close: () => void; changed: () => void }) {
  const dialog = useRef<HTMLDialogElement>(null),
    summary = useRef<HTMLDivElement>(null);
  const [s, set] = useState<CashDetail>(),
    [error, fail] = useState<unknown>(),
    [note, write] = useState(''),
    [confirm, ask] = useState(false),
    [busy, saving] = useState(false);
  const reload = () => cashAdmin.detail(tenant, id).then(set, fail);
  useEffect(() => {
    const el = dialog.current;
    if (!el) return;
    el.showModal();
    void reload();
    return () => el.close();
  }, []);
  const required = Object.values(s?.difference ?? {}).some((v) => v !== 0);
  async function reconcile() {
    saving(true);
    fail(null);
    try {
      await cashAdmin.reconcile(tenant, id, note);
      set(undefined);
      changed();
      await reload();
    } catch (e) {
      fail(e);
      if (toPdvError(e).code === 'ALREADY_RECONCILED') {
        set(undefined);
        changed();
        await reload();
      }
    } finally {
      saving(false);
      ask(false);
    }
  }
  function print(width: string) {
    if (!summary.current) return;
    const w = window.open('', '_blank');
    if (!w) {
      fail({ message: 'INVALID_INPUT: Permita a abertura da janela de impressão.' });
      return;
    }
    const style = w.document.createElement('style');
    style.textContent =
      '@page{margin:4mm}body{width:' +
      width +
      ';max-width:100%;font:12px system-ui;overflow-wrap:anywhere}.ca-row,.ca-line{display:flex;justify-content:space-between;gap:4px;margin:10px 0}.ca-line>*{flex:1;text-align:right}.ca-line>:first-child{text-align:left}small{display:block}li{break-inside:avoid;margin:8px 0}';
    w.document.head.append(style);
    w.document.title = 'Resumo de caixa';
    w.document.body.append(summary.current.cloneNode(true));
    w.print();
  }
  return (
    <dialog
      ref={dialog}
      className="ca-drawer"
      aria-label="Detalhe da sessão"
      onCancel={(e) => {
        e.preventDefault();
        if (!busy) close();
      }}
    >
      <header className="ca-row">
        <h3>Detalhe da sessão</h3>
        <button aria-label="Fechar" disabled={busy} onClick={close}>
          <X />
        </button>
      </header>
      {!s && !error && <Loading />}
      {s && (
        <>
          <div ref={summary}>
            <div className="ca-row">
              <h3>
                {s.register.name} · {s.operator_name}
              </h3>
              <Status s={s} />
            </div>
            <small>
              {time(s.opened_at, true)} — {s.closed_at ? time(s.closed_at, true) : 'Em andamento'}
            </small>
            <div className="ca-balance">
              <small>{s.sale_count-(s.receipts?.orders ?? 0)} vendas</small>
              <strong>{brl(Math.round((s.total-(s.receipts?.tab_total ?? 0)-(s.receipts?.order_total ?? 0))*100)/100)}</strong>
              {s.receipts && <>
                <small>Recebimentos de mesas/comandas ({s.receipts.tabs}) · {brl(s.receipts.tab_total ?? 0)}</small>
                <small>Recebimentos de pedidos ({s.receipts.orders}) · {brl(s.receipts.order_total ?? 0)}</small>
              </>}
              <small>Devoluções ({s.return_count ?? 0}) · {brl(s.return_total ?? 0)}</small>
              <small>
                Fundo {brl(s.opening_float)} · Sangrias {brl(s.withdrawal)} · Suprimentos {brl(s.supply)}
              </small>
            </div>
            <div className="ca-line">
              <span>Forma</span>
              <span>Contado</span>
              <span>Esperado</span>
              <span>Diferença</span>
            </div>
            {Object.entries(labels).map(([k, label]) => (
              <div className="ca-line" key={k}>
                <span>{label}</span>
                <span>{s.counted ? brl(s.counted[k] ?? 0) : '—'}</span>
                <span>{brl(s.expected[k])}</span>
                {s.difference ? <Delta n={s.difference[k]} /> : <span>—</span>}
              </div>
            ))}
            {s.delta != null && (
              <div className="ca-row">
                Diferença geral <Delta n={s.delta} />
              </div>
            )}
            {s.notes && <p>Observação do operador · {s.notes}</p>}
            {s.reconciled_at && (
              <p className="ca-locked">
                <LockKeyhole size={18} /> Caixa travado por {s.reconciler} em {time(s.reconciled_at, true)}{' '}
                {s.reconcile_note}
              </p>
            )}
            {!!s.pix_reviews && <p role="alert" style={{fontWeight:700, border:"2px solid currentColor", padding:12}}>PIX recebido de venda cancelada — confira ({s.pix_reviews})</p>}
            <h3>Devoluções</h3>
            {!s.returns?.length && <small>Nenhuma devolução neste turno.</small>}
            <ol>
              {s.returns?.map(r => (
                <li key={r.id}>
                  <div className="ca-row">
                    <strong>Venda #{r.number} · {r.reason}</strong>
                    <strong>{brl(r.total)}</strong>
                  </div>
                  <small>{time(r.created_at, true)} · {r.operator} · Aprovador {r.approver}</small>
                  {r.items.map((item, index) => (
                    <div key={index}>{item.quantity.toLocaleString('pt-BR')} × {item.name}
                      {!item.restocked && ' (avariado)'} · {brl(item.amount)}</div>
                  ))}
                  <small>{Object.entries(r.refunds).map(([k,v]) => (labels[k] ?? k) + ' ' + brl(v)).join(' + ')}</small>
                </li>
              ))}
            </ol>
            <h3>Atividade do turno</h3>
            <ol>
              {s.events.map((e, i) => (
                <li key={i}>
                  <div className="ca-row">
                    <strong>
                      {e.result ? 'Autorização · ' + words[e.result] + ' · ' : ''}
                      {words[e.kind] ?? e.kind} {e.number && 'Nº ' + e.number}
                    </strong>
                    {e.amount != null && brl(e.amount)}
                  </div>
                  <small>
                    {[
                      time(e.at_time, true),
                      e.methods
                        ?.split(',')
                        .map((k) => labels[k])
                        .join(' + '),
                      words[e.reason ?? ''] ?? e.reason?.replaceAll('_', ' '),
                      e.actor,
                      e.approver && 'Gerente ' + e.approver,
                    ]
                      .filter(Boolean)
                      .join(' · ')}
                  </small>
                </li>
              ))}
            </ol>
          </div>
          <div className="ca-actions">
            <Printer size={18} /> Imprimir ou salvar PDF <button onClick={() => print('72mm')}>80 mm</button>
            <button onClick={() => print('190mm')}>A4</button>
          </div>
          {can && s.status === 'CLOSED' && (
            <div className="ca-confirm">
              <label>
                Nota da conciliação {required ? '(mínimo de 3 caracteres)' : '(opcional)'}
                <textarea
                  maxLength={1000}
                  disabled={busy}
                  value={note}
                  onChange={(e) => {
                    write(e.target.value);
                    ask(false);
                  }}
                />
              </label>
              {confirm && <p>Depois de conciliado, o caixa trava.</p>}
              <div className="ca-actions">
                {confirm && (
                  <button disabled={busy} onClick={() => ask(false)}>
                    Voltar
                  </button>
                )}
                <button
                  className="primary"
                  disabled={busy || (required && note.trim().length < 3)}
                  onClick={() => (confirm ? reconcile() : ask(true))}
                >
                  {busy ? 'Conciliando…' : confirm ? 'Confirmar conciliação' : 'Conciliar'}
                </button>
              </div>
            </div>
          )}
        </>
      )}
      {!!error && <Failure error={error} />}
    </dialog>
  );
}
