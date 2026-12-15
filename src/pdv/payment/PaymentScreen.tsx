import {pixApi} from './pixRepository';
import {validDocument,maskDocument} from './pix';
import type {PixAttempt} from './PixPanel';
import { MoneyPad } from './MoneyPad';
import './payment.css';
import React, { useLayoutEffect, useRef, useState } from 'react';
import { ArrowLeft, Banknote, CreditCard, Landmark, LoaderCircle, Plus, QrCode, Trash2, Wallet } from 'lucide-react';
import { createPdvSale, type PdvSaleInput, type PdvSaleSummary } from '../../repositories/pdvSaleRepository';
import { pdvClient } from '../device/pdvDeviceApi';
import type { Cart } from '../sale/cart';
import { buildSaleInput } from '../sale/saleInput';
import { paymentError } from './errors';
import { money, parseMoney, quickCash, remaining, toPayload, totalChange, validate, type PaymentLine } from './payment';
import { useCheckoutDialog } from './useCheckoutDialog';

export const labels = {
  CASH: 'Dinheiro', CREDIT_CARD: 'Cartão de crédito', DEBIT_CARD: 'Cartão de débito', OTHER: 'Outro', PIX: 'PIX',
};
const saleMethods = ['CASH', 'CREDIT_CARD', 'DEBIT_CARD', 'OTHER'] as const;
const icons = [Banknote, CreditCard, Landmark, Wallet];
type Field = 'amount' | 'received';
// A mesma promessa pode ser observada de novo após o desbloqueio do caixa.
export type Attempt = {
  input: PdvSaleInput;
  lines: PaymentLine[];
  total: number;
  request: Promise<PdvSaleSummary>;
};
type Props = {
  collection?: {paidPix:boolean;send:(lines:PaymentLine[])=>Promise<void>};
  phone?: boolean;
  slug: string; startPix:(a:PixAttempt)=>void; renew?:boolean;
  attempt: React.RefObject<Attempt | null>;
  cart: Cart;
  deviceToken: string;
  online: boolean;
  total: number;
  coupon: { discount: number; message: string };
  removeCoupon: () => void;
  back: (message?: string, refresh?: boolean) => void;
  closed: () => void;
  done: (sale: PdvSaleSummary) => void;
};

const decimal = (value: number) => (value / 100).toFixed(2).replace('.', ',');

export function PaymentScreen({ collection, phone, slug, startPix, renew, attempt, cart, deviceToken, total: currentTotal, online, coupon, removeCoupon, back, closed, done }: Props) {
  const methods = collection ? saleMethods.slice(0,3) : saleMethods;
  const [collecting,setCollecting] = useState(false);
  const [collectionError,setCollectionError] = useState('');
  const [request, setRequest] = useState(() => attempt.current?.request);
  const [draft, setDraft] = useState<PaymentLine[] | undefined>(() => attempt.current?.lines ?? (renew ? [{method:'PIX',amount:currentTotal}] : undefined));
  const total = attempt.current?.total ?? currentTotal;
  const [index, select] = useState(0);
  const [field, setField] = useState<Field>('received');
  const [editing, edit] = useState<string>();
  const [error, setError] = useState<ReturnType<typeof paymentError>>();
  const busy = collecting || !!request;
  const sending = useRef(busy);
  const replaceValue = useRef(false);
  const lines: PaymentLine[] = draft ?? [{ method: 'CASH', amount: total }];
  const line = lines[index];
  const [provider,setProvider]=useState<PixAttempt['provider']>();
  const [taxId,setTaxId]=useState('');
  const pix=line.method==='PIX';
  React.useEffect(()=>{
    let live=true;
    if(online&&slug) void pixApi.provider(slug).then(p=>{
      if(live)setProvider(p);
    }).catch(()=>{});
    return ()=>{live=false;};
  },[slug,online]);
  const due = remaining(total, lines);
  const result = validate(total, lines);
  const retry = error?.action === 'retry';
  const locked = busy || retry || error?.action === 'conflict';
  const pending = !!cart.couponCode && coupon.message === 'Validando cupom…';
  const rejected = cart.couponCode && (!coupon.discount || error?.action === 'coupon');
  const reason = !online ? 'Sem conexão. A venda só é finalizada com internet.'
    : pix && !collection && !provider && !attempt.current ? 'Conecte uma conta PIX em Configurações → Pagamentos online'
    : pix && provider==='pagbank' && !validDocument(taxId) ? 'Para o PagBank, informe um CPF ou CNPJ válido.'
    : retry ? '' : pending ? 'Validando cupom…'
    : rejected ? error?.message || coupon.message || 'Cupom sem desconto.'
    : !result.ok ? result.message : '';
  const disabled = error?.action === 'session' || busy || !!reason || error?.action === 'conflict';

  function update(next: PaymentLine) {
    setDraft(lines.map((item, i) => i === index ? next : item));
    if (error?.action !== 'coupon') setError(undefined);
  }
  function activate(i: number, item: PaymentLine) {
    select(i);
    edit(undefined);
    setField(item.method === 'CASH' ? 'received' : 'amount');
  }
  function choose(i: number) {
    const method = methods[i];
    const next = { method, amount: line.amount, reference: line.reference };
    update(next);
    activate(index, next);
  }
  function enterValue(name: Field, raw: string) {
    if (!/^\d{0,10}([.,]\d{0,2})?$/.test(raw)) {
      const parsed = parseMoney(raw);
      if (parsed === null) return;
      raw = decimal(parsed);
    }
    replaceValue.current = false;
    edit(raw);
    update({ ...line, [name]: parseMoney(raw.replace(/[.,]$/, '')) ?? 0 });
  }
  function pad(key: string) {
    let raw = replaceValue.current ? '' : editing ?? '';
    if (key === 'C') raw = '';
    else if (key === '⌫') raw = raw.slice(0, -1);
    else raw += key === ',' && !raw ? '0,' : key;
    enterValue(field, raw);
  }
  function amountField(name: Field, label: string) {
    const value = line[name] ?? line.amount;
    return <label data-active={field === name}>{label}
      <input inputMode="decimal" autoComplete="off" value={field === name && editing !== undefined ? editing : money(value)}
        onFocus={e => { setField(name); replaceValue.current = true; edit(decimal(value)); e.currentTarget.select(); }}
        onClick={e => e.currentTarget.select()}
        onBlur={() => edit(undefined)}
        onChange={e => enterValue(name, e.target.value)} />
    </label>;
  }
  function finish() {
    if (sending.current || disabled || !deviceToken) return;
    if (collection) {
      sending.current = true;
      setCollecting(true);
      setCollectionError('');
      collection.send(lines).catch((e) => {
        const message = String(e?.message || '');
        setCollectionError(message.includes('PAYMENT_TOTAL_MISMATCH')
          ? 'O total mudou. Volte à lista e confira a conta.'
          : message.includes('PIX_NOT_CONFIRMED') ? 'Pix ainda não confirmado.'
          : /FORBIDDEN/.test(message) ? 'Sem permissão para receber esta conta.'
          : 'Recebimento não confirmado. Confira a conta antes de tentar novamente.');
        sending.current = false;
        setCollecting(false);
      });
      return;
    }
    if (!cart.idempotencyKey) return;
    sending.current = true;
    const input = attempt.current?.input ?? {
      ...buildSaleInput(cart, { deviceToken, idempotencyKey: cart.idempotencyKey, couponCode: cart.couponCode }),
      payments: toPayload(lines),
    };
    const request = createPdvSale(input, pdvClient());
    attempt.current = { input, lines, total, request };
    setDraft(lines);
    setRequest(request);
  }

  useLayoutEffect(() => {
    if (!request) return;
    let live = true;
    request.then(sale => {
      if (!live) return;
      attempt.current = null;
      if(sale.payments.some(p=>p.method==='PIX')) startPix({sale,provider,taxId:provider==='pagbank'?taxId:undefined});
      else done(sale);
    }, cause => {
      if (!live) return;
      sending.current = false;
      setRequest(undefined);
      const failure = paymentError(cause);
      setError(failure);
      if (failure.action !== 'retry' && failure.action !== 'conflict') attempt.current = null;
      if (failure.action === 'cart' || failure.action === 'refresh') back(failure.message, failure.action === 'refresh');
    });
    return () => { live = false; };
  }, [request, attempt, done, back]);
  const dialog = useCheckoutDialog(e => {
    if (e.key === 'Escape') {
      if (!locked) back();
      return true;
    }
    if(e.key==='F5'&&pix){if(!e.repeat)finish();return true;}
    if (e.key === 'Enter') {
      if (e.target instanceof HTMLButtonElement && !e.target.hasAttribute('data-method')) return false;
      if (!e.repeat) void finish();
      return true;
    }
    if (locked || pending || e.target instanceof HTMLInputElement) return false;
    const step = ['ArrowLeft','ArrowUp'].includes(e.key) ? -1 : ['ArrowRight','ArrowDown'].includes(e.key) ? 1 : 0;
    const i = step ? (methods.findIndex(m => m === line.method) + step + methods.length) % methods.length : Number(e.key) - 1;
    if (!(i >= 0 && i < methods.length)) return false;
    choose(i);
    dialog.current?.querySelectorAll<HTMLButtonElement>('[data-method]')[i].focus();
    return true;
  });

  const primaryAction = error?.action === 'session' ? <button className="pay-main" onClick={closed}>Abrir caixa</button> :
          <button className="pay-main" disabled={disabled} onClick={finish}>
            {busy ? <><LoaderCircle className="animate-spin"/> Finalizando…</> :
              collection ? <>Confirmar recebimento <kbd>Enter</kbd></> : retry ? 'Tentar de novo' : pix ? <>Gerar PIX <kbd>F5</kbd></> : pending && online ? 'Validando cupom…' : <>Finalizar venda <kbd>Enter</kbd></>}
          </button>;
  return <dialog ref={dialog} className="pdv-pay" role="dialog" aria-modal="true" aria-label="Pagamento"
    aria-busy={busy} onCancel={e => e.preventDefault()}>
    <header>
      <button disabled={locked} onClick={() => back()}><ArrowLeft/> Voltar · Esc</button>
      {phone ? <div>3 · Pagamento / 3</div> : <div>Total a pagar<strong>{money(total)}</strong></div>}
      <b aria-live="polite">{due > 0 ? 'Faltam ' + money(due) : 'Pago ' + money(total - due)}</b>
    </header>
    <div className="pay-layout">
      <fieldset disabled={locked || pending}>
        <legend>Forma de pagamento · {index + 1}</legend>
        <div className="pay-methods">
          {methods.map((method, i) => {
            const Icon = icons[i];
            return <button key={method} data-method="" data-start={line.method === method ? '' : undefined}
              aria-pressed={line.method === method} onClick={() => choose(i)}>
              <Icon/><span>{labels[method]}</span><kbd>{i + 1}</kbd>
            </button>;
          })}
          <button disabled={!(collection ? collection.paidPix : provider) || !online} data-start={pix ? '' : undefined} aria-pressed={pix} title={collection ? 'Somente Pix já confirmado' : provider?'PIX':'Conecte uma conta PIX em Configurações → Pagamentos online'}
           onClick={()=>{const item={method:'PIX' as const,amount:total};activate(0,item);setDraft([item]);setError(undefined);}}><QrCode/> PIX</button>
        </div>
        {pix?<div className="pay-fields"><p>Pagamento integral via PIX</p>
          {provider==='pagbank'&&<label>CPF/CNPJ do cliente<input autoComplete="off" inputMode="numeric" value={maskDocument(taxId)}
            onChange={e=>setTaxId(e.target.value.replace(/\D/g,'').slice(0,14))}/></label>}</div>:<>
        <div className="pay-fields">
          {amountField('amount', 'Valor a pagar')}
          {line.method === 'CASH' && amountField('received', 'Valor recebido')}
        </div>
        {line.method === 'CASH' && <div className="pay-quick">
          {quickCash(line.amount).map((value, i) => <button key={value}
            onClick={() => { activate(index, line); update({ ...line, received: value }); }}>
            {i ? money(value) : 'Exato'}
          </button>)}
        </div>}
        <MoneyPad pad={pad} />
        {!collection && <label>Observação do pagamento<input maxLength={120} placeholder="Opcional" value={line.reference ?? ''}
          onChange={e => update({ ...line, reference: e.target.value })}/></label>}
        </>}
      </fieldset>
      <aside>
        <h2>Resumo do pagamento</h2>
        {lines.map((item, i) => <div className="pay-row" key={i}>
          <button disabled={locked} aria-pressed={index === i} onClick={() => activate(i, item)}>
            {i + 1} · {labels[item.method]} <b>{money(item.amount)}</b>
          </button>
          {lines.length > 1 && <button disabled={locked} aria-label={'Remover pagamento ' + (i + 1)} onClick={() => {
            const rest = lines.filter((_, n) => n !== i);
            setDraft(rest);
            activate(0, rest[0]);
          }}><Trash2/></button>}
        </div>)}
        {!pix && lines.length < 4 && <button disabled={locked || pending} onClick={() => {
          const next: PaymentLine = { method: 'CASH', amount: Math.max(0, due) };
          setDraft([...lines, next]);
          activate(lines.length, next);
        }}><Plus/> Adicionar outra forma</button>}
        {!pix && !due && lines.length === 1 && <p>Para dividir, reduza o valor a pagar da primeira forma.</p>}
        {totalChange(lines) > 0 && <strong className="pay-change" aria-live="polite">Troco {money(totalChange(lines))}</strong>}
        {collectionError && <p role="alert">{collectionError}</p>}
        {reason && <p role="alert">{reason}</p>}
        {error && reason !== error.message && <p role="alert">{error.message}</p>}
        {error?.action === 'conflict' && <button onClick={() => {
          attempt.current = null;
          back(error.message);
        }}>Voltar ao pedido para conferir</button>}
        {online && rejected && !pending && !locked && <button onClick={() => {
          removeCoupon();
          setError(undefined);
          setDraft(undefined);
          activate(0, { method:'CASH', amount:0 });
        }}>Continuar sem cupom</button>}
        {!phone && primaryAction}
      </aside>
    </div>
    {phone && <footer className="phone-total">
      <div><small>{cart.lines.length} {cart.lines.length === 1 ? 'item' : 'itens'} · Total</small>
        <strong>{money(total)}</strong></div>
      {primaryAction}
    </footer>}
  </dialog>;
}
