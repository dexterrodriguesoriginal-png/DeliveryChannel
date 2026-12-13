import { useLayoutEffect, useRef, useState } from 'react';
import { ApprovalCard } from '../cash/ApprovalCard';
import { formatBRL, toPdvError } from '../pdvErrors';
import { money, parseMoney } from '../payment/payment';
import { Locate, ReturnItems, selections, balance, type Draft } from './ReturnItems';
import { returnsApi, cents, distribute, lineCents, methods, type ReturnReceipt, type Sale } from './returns';

const steps = [
  'Localizar',
  'Itens',
  'Motivo e reembolso',
  'Autorização do gerente',
  'Concluída',
  'Reimprimir',
];
const reasons = ['Arrependimento', 'Defeito', 'Produto errado', 'Troca', 'Vencido', 'Outro'];
export const manual = 'Estorno manual pelo operador/maquininha/banco — confira';
type Props = { device: string; online: boolean; store: string; close: () => void };
export function ReturnDialog({ device, online, store, close }: Props) {
  const dialog = useRef<HTMLDialogElement>(null);
  const [step, go] = useState(0);
  const [sale, setSale] = useState<Sale>();
  const [draft, change] = useState<Draft>({});
  const [reason, setReason] = useState('');
  const [note, setNote] = useState('');
  const [amounts, setAmounts] = useState<Record<string, string>>({});
  const [receipt, setReceipt] = useState<ReturnReceipt>();
  const [history, setHistory] = useState<ReturnReceipt[]>([]);
  const [error, fail] = useState('');
  const [busy, setBusy] = useState(false);
  const key = useRef('');
  const selected = sale ? selections(sale, draft) : [];
  const valid =
    selected.length > 0 &&
    selected.every(
      (row) => row.quantity > 0 && row.quantity <= balance(sale!.items.find((i) => i.id === row.id)!),
    );
  const total = valid
    ? selected.reduce(
        (sum, row) =>
          sum +
          lineCents(
            sale!.items.find((i) => i.id === row.id)!,
            row.quantity,
          ),
        0,
      )
    : 0;
  const entries = Object.entries(amounts).map(
    ([method, value]) => [method, parseMoney(value || '0')] as const,
  );
  const refunds = Object.fromEntries(entries.filter(([, n]) => n).map(([method, n]) => [method, n! / 100]));
  const correct =
    entries.every(([method, n]) => n !== null && n <= cents(sale!.payments[method])) &&
    entries.reduce((sum, [, n]) => sum + (n ?? 0), 0) === total;
  const description = reason === 'Outro' ? 'Outro: ' + note.trim() : reason;
  useLayoutEffect(() => {
    const el = dialog.current!;
    el.showModal();
    return () => el.close();
  }, []);
  useLayoutEffect(() => {
    const el = dialog.current!;
    el.scrollTop = 0;
    el.querySelector<HTMLElement>('[data-start],input:not(:disabled),select')?.focus();
  }, [step, busy]);
  function back() {
    if (busy) return;
    fail('');
    if (step === 0 || step === 4) return close();
    go(step === 5 ? 0 : step - 1);
  }
  async function run(action: () => Promise<void>) {
    if (busy || !online) return;
    setBusy(true);
    fail('');
    try {
      await action();
    } catch (e) {
      const err = toPdvError(e);
      fail(
        err.code === 'CASH_SESSION_REQUIRED' || err.code === 'CASH_SESSION_CLOSED'
          ? 'Abra o caixa para devolver.'
          : err.message,
      );
    } finally {
      setBusy(false);
    }
  }
  function find(number: string) {
    return run(async () => {
      const next = await returnsApi.find(device, number);
      if (next.id !== sale?.id) {
        change({});
        setReason('');
        setNote('');
        setAmounts({});
        key.current = '';
      }
      setSale(next);
      go(1);
    });
  }
  function submit(token?: string) {
    return run(async () => {
      key.current ||= crypto.randomUUID();
      const result = await returnsApi.create(
        device,
        sale!.id,
        selected,
        description,
        refunds,
        key.current,
        token,
      );
      setReceipt(result);
      go(4);
    });
  }
  return (
    <dialog
      className="cash-drawer return-dialog"
      aria-label="Devolução"
      ref={dialog}
      onCancel={(e) => {
        e.preventDefault();
        back();
      }}
    >
      <header>
        <button disabled={busy} onClick={back}>
          {step === 0 || step === 4 ? 'Fechar' : 'Voltar'}
        </button>
        <h2 aria-live="polite">
          {step < 5 ? step + 1 + ' · ' : ''}
          {steps[step]}
        </h2>
      </header>
      {!online && <p role="alert">Sem conexão. Reconecte para continuar.</p>}
      <fieldset disabled={busy || (!online && step !== 4)}>
        {step === 0 && (
          <Locate
            find={find}
            reprint={() =>
              run(async () => {
                setHistory(await returnsApi.list(device));
                go(5);
              })
            }
          />
        )}
        {step === 5 &&
          (!history.length ? (
            <p>Nenhuma devolução neste turno.</p>
          ) : (
            history.map((r) => (
              <button
                key={r.id}
                onClick={() => {
                  setReceipt(r);
                  go(4);
                }}
              >
                #{r.number} · {new Date(r.created_at).toLocaleTimeString('pt-BR')} · {formatBRL(r.total)}
              </button>
            ))
          ))}
        {step === 1 && sale && (
          <>
            <ReturnItems
              sale={sale}
              draft={draft}
              change={(d) => {
                change(d);
                setAmounts({});
              }}
            />
            {!valid && selected.length > 0 && (
              <p role="alert">Confira o saldo e use até três casas decimais.</p>
            )}
            <button
              className="cash-primary"
              disabled={!valid}
              onClick={() => {
                if (!entries.length) setAmounts(distribute(total, sale.payments));
                fail('');
                go(2);
              }}
            >
              Continuar · {money(total)}
            </button>
          </>
        )}
        {step === 2 && sale && (
          <>
            <label>
              Motivo
              <select value={reason} onChange={(e) => setReason(e.target.value)}>
                <option value="">Selecione o motivo</option>
                {reasons.map((r) => (
                  <option key={r}>{r}</option>
                ))}
              </select>
            </label>
            {reason === 'Outro' && (
              <label>
                Descreva o motivo
                <input maxLength={150} value={note} onChange={(e) => setNote(e.target.value)} />
              </label>
            )}
            <p>Troca: devolva o item aqui e registre a nova venda normalmente</p>
            <strong className="cash-hero">Reembolso · {money(total)}</strong>
            {Object.entries(sale.payments).map(([m, limit]) => (
              <label key={m}>
                {methods[m]} · até {formatBRL(limit)}
                <input
                  inputMode="decimal"
                  value={amounts[m] ?? ''}
                  onChange={(e) => setAmounts({ ...amounts, [m]: e.target.value })}
                />
              </label>
            ))}
            {!correct && <p role="alert">Confira o total e os limites por forma.</p>}
            {Object.keys(refunds).some((m) => m !== 'CASH') && <p>{manual}</p>}
            <button
              className="cash-primary"
              disabled={!correct || !reason || (reason === 'Outro' && !note.trim())}
              onClick={() => {
                fail('');
                if (sale.self) void submit();
                else go(3);
              }}
            >
              {sale.self ? 'Confirmar devolução' : 'Solicitar autorização'}
            </button>
          </>
        )}
        {step === 3 && (
          <ApprovalCard returning closing={false} device={device} cents={total} authorize={submit} />
        )}
        {step === 4 && receipt && (
          <strong>
            {store} · #{receipt.number} · {formatBRL(receipt.total)}
          </strong>
        )}
        {busy && <p role="status">Processando…</p>}
        {error && <p role="alert">{error}</p>}
      </fieldset>
    </dialog>
  );
}
