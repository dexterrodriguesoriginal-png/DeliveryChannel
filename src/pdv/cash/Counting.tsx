import React from 'react';
import type { Count, Method } from '../../repositories/pdvCashRepository';
import { money, parseMoney } from '../payment/payment';
export const methods: Record<Method, string> = {
  CASH: 'Dinheiro',
  CREDIT: 'Cartão de crédito',
  DEBIT: 'Cartão de débito',
  PIX: 'PIX',
  VOUCHER: 'Vale',
  OTHER: 'Outro',
};
export const keys = Object.keys(methods) as Method[];
const units = [20000, 10000, 5000, 2000, 1000, 500, 200, 100, 50, 25, 10, 5];
export type Draft = {
  notes: string;
  values: Partial<Record<Method, string>>;
  pieces: Record<number, number>;
  helper: boolean;
};
export const initial: Draft = { notes: '', values: {}, pieces: {}, helper: false };
export function totalPieces(pieces: Draft['pieces']) {
  return units.reduce((sum, n) => sum + n * (pieces[n] ?? 0), 0);
}
export function readCount(d: Draft): Count | null {
  const result: Count = { CASH: 0 };
  for (const key of keys) {
    const cents =
      key === 'CASH' && d.helper
        ? totalPieces(d.pieces)
        : parseMoney(d.values[key] || (key === 'CASH' ? '' : '0'));
    if (cents === null || cents > 999999999999) return null;
    result[key] = cents;
  }
  return result;
}
export function Counting({ d, set, blind }: { d: Draft; set: (d: Draft) => void; blind: boolean }) {
  function field(k: Method) {
    return (
      <label key={k}>
        {methods[k]}
        <input
          inputMode="decimal"
          placeholder="0,00"
          value={d.values[k] ?? ''}
          onChange={(e) => set({ ...d, values: { ...d.values, [k]: e.target.value } })}
        />
      </label>
    );
  }
  function adjust(n: number, delta: number) {
    set({ ...d, pieces: { ...d.pieces, [n]: Math.max(0, (d.pieces[n] ?? 0) + delta) } });
  }
  return (
    <>
      <p>{blind ? 'Fechamento cego · ' : ''}Conte o dinheiro da gaveta, incluindo o fundo de troco.</p>
      <div className="cash-pair">
        <button aria-pressed={!d.helper} onClick={() => set({ ...d, helper: false })}>
          Valor direto
        </button>
        <button aria-pressed={d.helper} onClick={() => set({ ...d, helper: true })}>
          Cédulas e moedas
        </button>
      </div>
      {d.helper ? (
        <>
          <strong aria-live="polite">Dinheiro contado · {money(totalPieces(d.pieces))}</strong>
          <div className="cash-units">
            {units.map((n) => (
              <div key={n}>
                <b>{money(n)}</b>
                <button
                  aria-label={'Remover ' + money(n)}
                  disabled={!d.pieces[n]}
                  onClick={() => adjust(n, -1)}
                >
                  −
                </button>
                {d.pieces[n] ?? 0}
                <button aria-label={'Adicionar ' + money(n)} onClick={() => adjust(n, 1)}>
                  +
                </button>
              </div>
            ))}
          </div>
        </>
      ) : (
        field('CASH')
      )}
      <h3>Conferido na maquininha</h3>
      <div className="cash-pair">{keys.slice(1).map(field)}</div>
      <label>
        Observação (opcional)
        <input maxLength={1000} value={d.notes} onChange={(e) => set({ ...d, notes: e.target.value })} />
      </label>
    </>
  );
}
