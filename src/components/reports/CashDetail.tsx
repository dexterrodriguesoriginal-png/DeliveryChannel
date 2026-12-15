import React, { useEffect, useRef, useState } from 'react';
import {
  cashAdmin,
  type CashDetail,
} from '../../repositories/pdvCashAdminRepository';
import {
  cashMethods,
  signedAmount,
  type Session,
} from '../../repositories/cashReport';
import { money, dateTime } from '../../repositories/salesReport';
import { SessionSummary } from './CashCards';
import { toPdvError } from '../../pdv/pdvErrors';
const outcomes: Record<string, string> = {
  GRANTED: 'Aprovado',
  DENIED: 'Negado',
  BAD_CREDENTIALS: 'Credenciais inválidas',
  LOCKED: 'Bloqueado',
  RATE_LIMITED: 'Limite de tentativas',
};
const kinds: Record<string, string> = {
  OPENING: 'Abertura',
  SALE: 'Venda',
  SUPPLY: 'Suprimento',
  WITHDRAWAL: 'Sangria',
  ADJUSTMENT: 'Ajuste',
  REFUND: 'Devolução',
  RETURN: 'Devolução',
  CLOSE_DIFFERENCE: 'Diferença',
};
export function CashDialog({
  tenant,
  s,
  close,
  changed,
}: {
  tenant: string;
  s: Session;
  close: () => void;
  changed: () => void;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  const [detail, set] = useState<CashDetail>();
  const [can, allow] = useState(false);
  const [failed, fail] = useState(false);
  const [note, write] = useState('');
  const [confirm, ask] = useState(false);
  const [busy, save] = useState(false);
  const [error, warn] = useState(false);
  useEffect(() => {
    const dialog = ref.current!;
    dialog.showModal();
    let current = true;
    cashAdmin.access(tenant).then(
      (a) => {
        if (current) allow(a.view && a.reconcile);
      },
      () => {},
    );
    cashAdmin.detail(tenant, s.id).then(
      (d) => {
        if (current) set(d);
      },
      () => {
        if (current) fail(true);
      },
    );
    return () => {
      current = false;
      dialog.close();
    };
  }, [tenant, s.id]);
  const required = Object.values(detail?.difference ?? {}).some((n) => n !== 0);
  async function reconcile() {
    if (!confirm) {
      ask(true);
      return;
    }
    save(true);
    try {
      await cashAdmin.reconcile(tenant, s.id, note);
      changed();
    } catch (e) {
      if (toPdvError(e).code === 'ALREADY_RECONCILED') changed();
      else {
        warn(true);
        save(false);
        ask(false);
      }
    }
  }
  const values = detail ?? s;
  return (
    <dialog
      aria-label="Detalhe da sessão"
      ref={ref}
      onCancel={(e) => {
        e.preventDefault();
        if (!busy) close();
      }}
      className="m-auto max-h-[90dvh] w-[95vw] max-w-xl space-y-4 overflow-auto break-words rounded-2xl p-5 backdrop:bg-black/50 dark:bg-slate-900 dark:text-white"
    >
      <header className="flex items-center justify-between">
        <h2 className="font-bold">Detalhe da sessão</h2>
        <button className="min-h-11 px-2" disabled={busy} onClick={close}>
          Fechar
        </button>
      </header>
      <SessionSummary s={s} />
      <p className="text-sm">
        Fundo {money(s.opening_float)} · Suprimentos {money(s.supply)} ·
        Sangrias {money(s.withdrawal)} · Devoluções {money(s.return_total)}
      </p>
      <h3 className="font-semibold">Contagem do turno completo</h3>
      {Object.entries(values.expected ?? {}).map(([m, v]) => (
        <p className="text-sm" key={m}>
          <b>{cashMethods[m as keyof typeof cashMethods]}</b> · Esperado{' '}
          {money(v)}
          {values.counted && ' · Contado ' + money(values.counted[m] ?? 0)}
          {values.difference &&
            ' · Diferença ' + money(values.difference[m] ?? 0)}
        </p>
      ))}
      {values.reconciler && <p>Conciliado por {values.reconciler}</p>}
      {failed ? (
        <p role="alert">
          Detalhes indisponíveis. Confira o acesso aos outros caixas e se o PDV
          está ativo. O resumo continua disponível.
        </p>
      ) : !detail ? (
        <p role="status">Carregando turno…</p>
      ) : (
        <>
          {detail.receipts && <>
            <p>Recebimentos de mesas/comandas ({detail.receipts.tabs}) · {money(detail.receipts.tab_total ?? 0)}</p>
            <p>Recebimentos de pedidos ({detail.receipts.orders}) · {money(detail.receipts.order_total ?? 0)}</p>
          </>}
          {detail.pix_reviews && (
            <p role="alert">
              Confira PIX de venda cancelada ({detail.pix_reviews})
            </p>
          )}
          <h3 className="font-semibold">Movimentos do turno</h3>
          <ol>
            {detail.events.map((e, i) => (
              <li
                key={i}
                className="border-l-2 border-teal-500 py-2 pl-3 text-sm"
              >
                <strong>
                  {e.result
                    ? 'Autorização · ' +
                      (outcomes[e.result] ?? e.result) +
                      ' · '
                    : ''}
                  {kinds[e.kind] ?? e.kind} {e.number && 'Nº ' + e.number}{' '}
                  {e.amount != null &&
                    money(e.result ? e.amount : signedAmount(e.kind, e.amount))}
                </strong>
                <p>
                  {[
                    dateTime(e.at_time),
                    e.methods
                      ?.split(',')
                      .map(
                        (m) => cashMethods[m as keyof typeof cashMethods] ?? m,
                      )
                      .join(' + '),
                    e.reason?.replaceAll('_', ' '),
                    e.actor,
                    e.approver && 'Aprovador ' + e.approver,
                  ]
                    .filter(Boolean)
                    .join(' · ')}
                </p>
              </li>
            ))}
          </ol>
          {detail.returns?.map((r) => (
            <p key={r.id}>
              Devolução #{r.number} · {dateTime(r.created_at)} · {r.reason} ·{' '}
              {money(r.total)} · Aprovador {r.approver}
            </p>
          ))}
          {can &&
            s.status === 'CLOSED' &&
            !s.reconciled &&
            detail.status === 'CLOSED' && (
              <>
                <label className="block">
                  Nota da conciliação{' '}
                  {required ? '(mínimo de 3 caracteres)' : '(opcional)'}
                  <textarea
                    className="block w-full rounded-lg border bg-transparent p-2"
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
                <button
                  className="min-h-11 rounded-xl bg-teal-700 px-4 text-white disabled:opacity-50"
                  disabled={busy || (required && note.trim().length < 3)}
                  onClick={reconcile}
                >
                  {confirm ? 'Confirmar conciliação' : 'Conciliar'}
                </button>
                {error && (
                  <p role="alert">
                    Não foi possível conciliar. Atualize e tente novamente.
                  </p>
                )}
              </>
            )}
        </>
      )}
    </dialog>
  );
}
