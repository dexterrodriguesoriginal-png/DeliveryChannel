import React from 'react';
import { createPortal } from 'react-dom';
import type { Summary, Movement, Closed, Count } from '../../repositories/pdvCashRepository';
import { formatBRL } from '../pdvErrors';
import { money } from '../payment/payment';
import { keys, methods } from './Counting';
import '../payment/receipt.css';
export function Proof({
  summary,
  movement,
  closed,
  count,
}: {
  summary: Summary;
  movement?: Movement;
  closed?: Closed;
  count: Count | null;
}) {
  const date = new Date(movement?.created_at ?? closed!.closed_at);
  return (
    <>
      <button onClick={() => window.print()}>Imprimir comprovante</button>
      {createPortal(
        <section className="pdv-receipt">
          <h2>{summary.register}</h2>
          <div>{date.toLocaleString('pt-BR')}</div>
          <div>Operador · {summary.operator}</div>
          <hr />
          {movement ? (
            <>
              <h3>{movement.kind === 'SUPPLY' ? 'Suprimento' : 'Sangria'}</h3>
              <p>
                {movement.reason} <b>{formatBRL(movement.amount)}</b>
              </p>
              {movement.approver && <div>Autorizado por {movement.approver}</div>}
            </>
          ) : (
            closed &&
            count && (
              <>
                <h3>Caixa fechado · Contagem</h3>
                {keys.map((k) => (
                  <div key={k}>
                    <p>
                      {methods[k]} <b>{money(count[k] ?? 0)}</b>
                    </p>
                    {closed.close_mode === 'OPEN' && (
                      <div>
                        Esperado {formatBRL(closed.expected[k] ?? 0)} · Diferença{' '}
                        {formatBRL(closed.difference[k] ?? 0)}
                      </div>
                    )}
                  </div>
                ))}
              </>
            )
          )}
        </section>,
        document.body,
      )}
    </>
  );
}
