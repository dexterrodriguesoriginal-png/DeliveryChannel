import React, { useState } from 'react';
import { createPortal } from 'react-dom';
import { CircleCheck, Printer } from 'lucide-react';
import type { PdvSaleSummary } from '../../repositories/pdvSaleRepository';
import { formatBRL } from '../pdvErrors';
import { lineCents, unitCents, type Line } from '../sale/cart';
import { displayQty } from '../sale/quantity';
import { labels } from './PaymentScreen';
import { money } from './payment';
import { useCheckoutDialog } from './useCheckoutDialog';
import './receipt.css';

export type Receipt = {
  paymentId?: string;
  sale: PdvSaleSummary;
  lines: Line[];
  date: Date;
  store: string;
  device: string;
  operator: string;
};

export function SaleDone({ receipt, close }: { receipt: Receipt; close: () => void }) {
  const { sale, lines, date, store, device, operator } = receipt;
  const change = sale.payments.reduce((sum, payment) => sum + Math.round(payment.change * 100), 0);
  const [failure, setFailure] = useState(false);
  function print() {
    setFailure(false);
    try { window.print(); } catch { setFailure(true); }
  }
  const dialog = useCheckoutDialog(e => {
    if (e.key === 'F8') {
      if (!e.repeat) print();
      return true;
    }
    if (e.key === 'Enter' && e.target instanceof HTMLButtonElement && !e.repeat) return false;
    if (!['F2','Enter','Escape'].includes(e.key)) return false;
    if (!e.repeat) close();
    return true;
  });
  const payments = sale.payments.map((payment, i) => <div key={i}>
    <p>{labels[payment.method]} <b>{formatBRL(payment.amount)}</b></p>
    {payment.received != null && <p>Recebido <b>{formatBRL(payment.received)}</b></p>}
  </div>);

  return <dialog className="pdv-pay pay-done" role="dialog" ref={dialog} aria-modal="true"
    aria-label="Venda concluída" onCancel={e => e.preventDefault()}>
    <CircleCheck size={64}/>
    <h2>Venda concluída</h2>
    <span>Pedido nº {sale.order_number}</span>
    <strong>{formatBRL(sale.total_amount)}</strong>
    {sale.payment_status === 'PENDING' && <span>Pagamento pendente de confirmação.</span>}
    {payments}
      {receipt.paymentId && <p style={{overflowWrap:"anywhere"}}>PIX · {receipt.paymentId}</p>}
    {change > 0 && <strong className="pay-change">Troco {money(change)}</strong>}
    {failure && <span role="alert">Não foi possível abrir a impressão. Use Ctrl+P.</span>}
    <button data-start="" className="pay-main" onClick={close}>Nova venda <kbd>F2 / Enter</kbd></button>
    <button onClick={print}><Printer/> Imprimir comprovante <kbd>F8</kbd></button>
    {createPortal(<article className="pdv-receipt">
      <h2>{store}</h2>
      {device}<br/>Operador: {operator}
      <h3>Pedido nº {sale.order_number}</h3>
      {date.toLocaleString('pt-BR')}
      <hr/>
      {lines.map(line => <div key={line.key}>
        {line.product.name}
        {line.options.map(option => <div key={option.groupId + option.optionId}>
          + {option.qty} × {line.product.groups.find(group => group.id === option.groupId)
            ?.options.find(item => item.id === option.optionId)?.name}
        </div>)}
        <p>{displayQty(line.qty, line.product.soldByWeight)} {line.product.unit} × {money(unitCents(line))}
          <b>{money(lineCents(line))}</b></p>
      </div>)}
      <hr/>
      <p>Subtotal <b>{formatBRL(sale.subtotal)}</b></p>
      {!!sale.discount && <p>Desconto {sale.coupon?.code} <b>− {formatBRL(sale.discount)}</b></p>}
      <h3>Total {formatBRL(sale.total_amount)}</h3>
      {payments}
      {receipt.paymentId && <p style={{overflowWrap:"anywhere"}}>PIX · {receipt.paymentId}</p>}
      <p>Troco <b>{money(change)}</b></p>
      {sale.payment_status === 'PENDING' && 'Pagamento pendente de confirmação.'}
      <hr/>
      <footer>Obrigado pela preferência!<br/>Documento sem valor fiscal</footer>
    </article>, document.body)}
  </dialog>;
}
