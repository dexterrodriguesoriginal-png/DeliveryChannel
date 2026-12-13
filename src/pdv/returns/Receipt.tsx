import { createPortal } from 'react-dom';
import { formatBRL } from '../pdvErrors';
import { methods, type ReturnReceipt } from './returns';
import '../payment/receipt.css';

export const manual = 'Estorno manual pelo operador/maquininha/banco — confira';
export function Receipt({ store, receipt: r }: { store: string; receipt: ReturnReceipt }) {
  const body = (
    <>
      <h2>{store}</h2>
      <h3>Devolução · Pedido #{r.number}</h3>
      <div>
        {new Date(r.created_at).toLocaleString('pt-BR')} · {r.reason}
      </div>
      <hr />
      {r.items.map((i, index) => (
        <p key={index}>
          <span>
            {i.quantity.toLocaleString('pt-BR')} × {i.name}
            {!i.restocked ? ' (avariado)' : ''}
          </span>
          <b>{formatBRL(i.amount)}</b>
        </p>
      ))}
      <hr />
      <p>
        <strong>Total devolvido</strong>
        <strong>{formatBRL(r.total)}</strong>
      </p>
      {Object.entries(r.refunds).map(([m, v]) => (
        <p key={m}>
          {methods[m]}
          <b>{formatBRL(v)}</b>
        </p>
      ))}
      {Object.keys(r.refunds).some((m) => m !== 'CASH') && <div>{manual}</div>}
      <hr />
      <div>Operador · {r.operator}</div>
      <div>Aprovador · {r.approver}</div>
    </>
  );
  return (
    <>
      <section className="return-slip">{body}</section>
      <button data-start className="cash-primary" onClick={() => window.print()}>
        Imprimir
      </button>
      {createPortal(<article className="pdv-receipt">{body}</article>, document.body)}
    </>
  );
}
