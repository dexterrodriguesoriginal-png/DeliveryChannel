import React, { useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import { PaymentScreen, type Attempt } from '../payment/PaymentScreen';
import { money } from '../payment/payment';
import { receive, type Bill, type Receipt } from './api';
import '../payment/receipt.css';
const labels = {
  CASH: 'Dinheiro',
  CREDIT: 'Crédito',
  DEBIT: 'Débito',
  PIX: 'Pix',
};
export function Proof({ receipt: r }: { receipt: Receipt }) {
  return (
    <>
      <h2>Comprovante de recebimento</h2>
      <strong>{r.label}</strong>
      <p>
        {new Date(r.created_at).toLocaleString('pt-BR', {
          timeZone: 'America/Sao_Paulo',
        })}
      </p>
      <small>{r.id}</small>
      {r.service_fee > 0 && (
        <p>
          Serviço incluído <b>{money(Math.round(r.service_fee * 100))}</b>
        </p>
      )}
      {r.payments.map((p, i) => (
        <div key={i}>
          <p>
            {labels[p.method]} <b>{money(p.amount_cents)}</b>
          </p>
          {p.change_given_cents > 0 && (
            <p>
              Troco <b>{money(p.change_given_cents)}</b>
            </p>
          )}
        </div>
      ))}
      <p>
        Total recebido <b>{money(Math.round(r.total * 100))}</b>
      </p>
      <footer>Documento não fiscal</footer>
    </>
  );
}
export function Receive({
  bill,
  token,
  clientKey,
  online,
  back,
  finish,
}: {
  bill: Bill;
  token: string;
  clientKey: string;
  online: boolean;
  back: () => void;
  finish: () => void;
}) {
  const attempt = useRef<Attempt | null>(null);
  const [receipt, setReceipt] = useState<Receipt>();
  if (receipt)
    return (
      <article className="bill-detail">
        <Proof receipt={receipt} />
        {createPortal(
          <article className="pdv-receipt">
            <Proof receipt={receipt} />
          </article>,
          document.body,
        )}
        <button onClick={() => window.print()}>Imprimir</button>
        <button className="bill-confirm" onClick={finish}>
          Voltar à lista
        </button>
      </article>
    );
  return (
    <PaymentScreen
      attempt={attempt}
      cart={{ lines: [] }}
      total={bill.total}
      online={online}
      deviceToken={token}
      slug=""
      startPix={() => {}}
      coupon={{ discount: 0, message: '' }}
      removeCoupon={() => {}}
      done={() => {}}
      closed={finish}
      back={back}
      collection={{
        paidPix: bill.paid_pix,
        send: async (lines) =>
          setReceipt(await receive(token, bill, lines, clientKey)),
      }}
    />
  );
}
