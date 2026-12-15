import { breakdown, type Breakdown } from '../modes/api';
import './cash.css';
import { Counting, initial, readCount, keys, methods } from './Counting';
import { Proof } from './Proof';
import { closeCashSession, type Closed } from '../../repositories/pdvCashRepository';
import { money } from '../payment/payment';
import { ApprovalCard } from './ApprovalCard';
import React, { useEffect, useState, useLayoutEffect, useRef } from 'react';
import { ArrowDownLeft, ArrowUpRight, ArrowLeft, X, Wallet, CheckCircle2 } from 'lucide-react';
import {
  createCashMovement,
  getMyCashSummary,
  type Summary,
  type Movement,
  type Kind,
  type Reason,
} from '../../repositories/pdvCashRepository';
import { formatBRL, toPdvError } from '../pdvErrors';
import { parseMoney } from '../payment/payment';
import { MoneyPad } from '../payment/MoneyPad';
import { useCheckoutDialog } from '../payment/useCheckoutDialog';
import { newSaleKey } from '../sale/saleInput';

const labels = { SUPPLY: 'Suprimento', WITHDRAWAL: 'Sangria' };
const reasons: Record<Reason, string> = {
  COFRE: 'Cofre',
  DEPOSITO_BANCO: 'Depósito bancário',
  PAGAMENTO_FORNECEDOR: 'Pagamento de fornecedor',
  TROCO_OUTRO_CAIXA: 'Troco para outro caixa',
  REFORCO_TROCO: 'Reforço de troco',
  OUTRO: 'Outro',
};
const time = (iso: string) =>
  new Date(iso).toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' });

function Overview({ summary: s, receipts, choose }: { summary: Summary; receipts?: Breakdown; choose: (kind: Kind) => void }) {
  return (
    <>
      <div className="cash-hero">
        <Wallet />
        <div>
          <strong>{s.register}</strong>
          <p>
            {s.operator} · Desde {time(s.opened_at)}
          </p>
        </div>
      </div>
      <div className="cash-pair">
        <article>
          Fundo de abertura<strong>{formatBRL(s.opening_float)}</strong>
        </article>
        <article>
          Vendas no turno<strong>{Math.max(0,s.sale_count-(receipts?.orders ?? 0))}</strong>
        </article>
      </div>
      {receipts && <div className="cash-pair">
        <article>Recebimentos de mesas/comandas<strong>{receipts.tabs}{!s.pdv_blind_close && receipts.tab_total != null && ' · ' + formatBRL(receipts.tab_total)}</strong></article>
        <article>Recebimentos de pedidos<strong>{receipts.orders}{!s.pdv_blind_close && receipts.order_total != null && ' · ' + formatBRL(receipts.order_total)}</strong></article>
      </div>}
      <div className="cash-pair">
        <button onClick={() => choose('SUPPLY')}>
          <ArrowDownLeft />
          Suprimento
        </button>
        <button onClick={() => choose('WITHDRAWAL')}>
          <ArrowUpRight />
          Sangria
        </button>
      </div>
      <h3>Últimas vendas</h3>
      {!s.sales.length && <p>Nenhuma venda neste turno.</p>}
      {s.sales.map((v, i) => (
        <div className="cash-line" key={i}>
          <b>Venda #{v.number}</b>
          {!s.pdv_blind_close && v.amount != null && formatBRL(v.amount)}
          <time>{time(v.created_at)}</time>
        </div>
      ))}
      <h3>Movimentos</h3>
      {!s.movements.length && <p>Nenhuma entrada ou retirada manual.</p>}
      {s.movements.map((m, i) => (
        <div className="cash-line" key={i}>
          <div>
            <b>
              {labels[m.kind]} · {time(m.created_at)}
            </b>
            <p>{m.reason}</p>
          </div>
          <strong>
            {m.kind === 'SUPPLY' ? '+' : '−'} {formatBRL(m.amount)}
          </strong>
        </div>
      ))}
    </>
  );
}

export function CashDrawer({
  device,
  dismiss,
  onClosed,
}: {
  device: string;
  dismiss: () => void;
  onClosed: () => void;
}) {
  const [receipts,setReceipts] = useState<Breakdown>();
  const [summary, setSummary] = useState<Summary>();
  const [version, reload] = useState(0);
  const [closing, setClosing] = useState(false);
  const [review, setReview] = useState(false);
  const [draft, setDraft] = useState(initial);
  const [closed, setClosed] = useState<Closed>();
  const count = readCount(draft);
  const [approval, setApproval] = useState(false);
  const [kind, setKind] = useState<Kind>();
  const [reason, setReason] = useState<Reason>('COFRE');
  const [detail, setDetail] = useState('');
  const [raw, setRaw] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [movement, setMovement] = useState<Movement>();
  const key = useRef('');
  const cents = parseMoney(raw);
  useEffect(() => {
    let active = true;
    void breakdown(device).then(value => { if(active) setReceipts(value); }).catch(() => { if(active) setReceipts(undefined); });
    getMyCashSummary(device)
      .then((s) => {
        if (active) setSummary(s);
      })
      .catch((e) => {
        if (active) setError(toPdvError(e).message);
      });
    return () => {
      active = false;
    };
  }, [device, version]);
  function choose(value: Kind) {
    try {
      key.current = newSaleKey();
    } catch {
      setError('Abra o PDV em uma conexão segura para registrar movimentos.');
      return;
    }
    setError('');
    setKind(value);
    setReason(value === 'SUPPLY' ? 'REFORCO_TROCO' : 'COFRE');
    setRaw('');
    setDetail('');
  }
  function back() {
    if (busy) return;
    setError('');
    if (closed) return onClosed();
    if (approval) return setApproval(false);
    if (review) return setReview(false);
    if (closing) {
      setDraft(initial);
      return setClosing(false);
    }
    if (movement) {
      setMovement(undefined);
      setSummary(undefined);
      reload((v) => v + 1);
    }
    if (kind) setKind(undefined);
    else dismiss();
  }
  async function submit(token?: string) {
    if (busy || movement || closed) return;
    if (closing) {
      if (!count) return setError('Confira o dinheiro e os valores informados.');
      if (!review) {
        setError('');
        return setReview(true);
      }
    } else {
      if (!kind) return;
      if (!cents || cents > 10000000) return setError('Informe de R$ 0,01 a R$ 100.000,00.');
      if (reason === 'OUTRO' && detail.trim().length < 3)
        return setError('Descreva o motivo em pelo menos 3 caracteres.');
    }
    setError('');
    setBusy(true);
    try {
      if (closing) setClosed(await closeCashSession(device, count!, draft.notes, token));
      else
        setMovement(
          await createCashMovement(
            device,
            kind!,
            cents!,
            reason,
            reason === 'OUTRO' ? detail : '',
            key.current,
            token,
          ),
        );
    } catch (e) {
      const err = toPdvError(e);
      if (err.code === 'APPROVAL_REQUIRED' || err.code === 'APPROVAL_INVALID') {
        setApproval(true);
        if (token) setError(err.message);
      } else setError(err.message);
    } finally {
      if (token) setApproval(false);
      setBusy(false);
    }
  }
  const ref = useCheckoutDialog((e) => {
    if (e.key === 'Escape') {
      back();
      return true;
    }
    if (approval) return false;
    if (e.key === 'Enter' && !(e.target instanceof HTMLButtonElement)) {
      if (!e.repeat) void submit();
      return true;
    }
    return false;
  });
  useLayoutEffect(() => {
    if (error) ref.current?.querySelector('[role=alert]')?.scrollIntoView?.({ block: 'nearest' });
  }, [error]);
  const title = approval
    ? 'Autorização do gerente'
    : closed
      ? 'Caixa fechado'
      : review
        ? 'Confirmar fechamento'
        : closing
          ? 'Fechar caixa'
          : movement
            ? 'Movimento registrado'
            : kind
              ? labels[kind]
              : 'Caixa';
  useLayoutEffect(() => {
    const dialog = ref.current!;
    dialog.scrollTop = 0;
    dialog.querySelector<HTMLElement>('input, [data-focus]')?.focus();
  }, [title, summary]);
  return (
    <dialog
      className="cash-drawer"
      ref={ref}
      aria-label={title}
      onCancel={(e) => {
        e.preventDefault();
        back();
      }}
    >
      <header>
        <button aria-label={kind || closing ? 'Voltar' : 'Sair do caixa'} disabled={busy} onClick={back}>
          {kind || closing ? <ArrowLeft /> : <X />}
        </button>
        <h2>{title}</h2>
      </header>
      <fieldset disabled={busy}>
        {approval ? (
          <ApprovalCard
            device={device}
            cents={closing ? count!.CASH : cents!}
            closing={closing}
            authorize={submit}
          />
        ) : closed ? (
          <>
            <CheckCircle2 />
            {closed.close_mode === 'BLIND' && closed.difference_registered && <p>Diferença registrada</p>}
            <p>Turno encerrado às {time(closed.closed_at)}.</p>
            <Proof summary={summary!} closed={closed} count={count} />
            <button data-focus className="cash-primary" onClick={back}>
              Voltar à abertura de caixa
            </button>
          </>
        ) : closing ? (
          <>
            {review ? (
              <>
                <h3>Valores contados</h3>
                {keys.map((k) => (
                  <div className="cash-line" key={k}>
                    {methods[k]}
                    <strong>{money(count![k] ?? 0)}</strong>
                  </div>
                ))}
                <strong>Depois de fechado, o caixa não reabre</strong>
                <button data-focus className="cash-primary" onClick={() => void submit()}>
                  Confirmar fechamento
                </button>
              </>
            ) : (
              <>
                <Counting d={draft} set={setDraft} blind={summary!.pdv_blind_close} />
                <button className="cash-primary" onClick={() => void submit()}>
                  Revisar contagem
                </button>
              </>
            )}
          </>
        ) : movement ? (
          <>
            <CheckCircle2 />
            <h3>
              {labels[movement.kind]} · {formatBRL(movement.amount)}
            </h3>
            <p>{movement.reason}</p>
            <Proof summary={summary!} movement={movement} count={null} />
            <button data-focus onClick={back}>
              Voltar ao caixa
            </button>
          </>
        ) : kind ? (
          <>
            <label>
              Valor (R$)
              <input inputMode="decimal" value={raw} onChange={(e) => setRaw(e.target.value)} />
            </label>
            <MoneyPad
              pad={(k) =>
                setRaw((v) =>
                  k === 'C' ? '' : k === '⌫' ? v.slice(0, -1) : v + (k === ',' && !v ? '0,' : k),
                )
              }
            />
            <h3>Motivo</h3>
            <div className="cash-chips">
              {(Object.keys(reasons) as Reason[])
                .filter((r) => r === 'OUTRO' || (r === 'REFORCO_TROCO') === (kind === 'SUPPLY'))
                .map((r) => (
                  <button key={r} aria-pressed={reason === r} onClick={() => setReason(r)}>
                    {reasons[r]}
                  </button>
                ))}
            </div>
            {reason === 'OUTRO' && (
              <label>
                Descreva o motivo
                <input maxLength={293} value={detail} onChange={(e) => setDetail(e.target.value)} />
              </label>
            )}
            <button className="cash-primary" onClick={() => void submit()}>
              Confirmar {labels[kind].toLowerCase()}
            </button>
          </>
        ) : summary ? (
          <>
            <Overview receipts={receipts} summary={summary} choose={choose} />
            <button
              className="cash-primary"
              onClick={() => {
                setError('');
                setClosing(true);
              }}
            >
              Fechar caixa
            </button>
          </>
        ) : error ? (
          <button
            onClick={() => {
              setError('');
              reload((v) => v + 1);
            }}
          >
            Tentar novamente
          </button>
        ) : (
          <p>Consultando o turno…</p>
        )}
        {error && <p role="alert">{error}</p>}
      </fieldset>
    </dialog>
  );
}
