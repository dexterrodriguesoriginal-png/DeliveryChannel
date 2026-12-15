import { MoneyPad } from '../payment/MoneyPad';
import { displayQty, quantity } from './quantity';
import { formatBRL } from '../pdvErrors';

export function kilos(value: string, grams: boolean) {
  if (!grams) return quantity(value, true);
  if (!/^\d+$/.test(value)) throw new Error('Informe o peso em gramas inteiras.');
  return quantity(String(Number(value) / 1000), true);
}

export function Reading({ grams, stable }: { grams?: number | null; stable?: number | null }) {
  return (
    <div className="scale-reading">
      <strong>{grams ? displayQty(grams / 1000, true) : '—'} kg</strong>
      <span data-ready={!!stable}>{stable ? 'Estável' : 'Estabilizando…'}</span>
    </div>
  );
}
type Props = {
  live?: boolean;
  reading?: number | null;
  stable?: number | null;
  offline?: boolean;
  manual?: () => void;
  name: string;
  price: number;
  value: string;
  grams: boolean;
  change: (value: string) => void;
  unit: (grams: boolean) => void;
};
export function WeightPanel({
  name,
  price,
  value,
  grams,
  change,
  unit,
  live,
  reading,
  stable,
  offline,
  manual,
}: Props) {
  let kg: number | undefined;
  try {
    kg = kilos(value, grams);
  } catch {
    /* A confirmação mostra o erro de validação. */
  }
  if (live) kg = (reading ?? 0) / 1000;
  function pad(key: string) {
    if (key === 'C') return change('');
    if (key === '⌫') return change(value.slice(0, -1));
    if (key === ',' && (grams || /[.,]/.test(value))) return;
    change(!value && key === ',' ? '0,' : value + key);
  }
  function toggle(next: boolean) {
    if (next === grams) return;
    change(kg === undefined ? '' : next ? String(Math.round(kg * 1000)) : displayQty(kg, true));
    unit(next);
  }
  return (
    <div className="sale-weight">
      <strong>{name}</strong>
      {offline && <small>Balança desconectada — digite o peso</small>}
      {live ? (
        <Reading grams={reading} stable={stable} />
      ) : (
        <div className="weight-entry">
          <input
            aria-label="Peso"
            autoFocus
            inputMode={grams ? 'numeric' : 'decimal'}
            placeholder={grams ? '350' : '0,350'}
            value={value}
            onChange={(e) => change(e.target.value)}
          />
          {['kg', 'g'].map((label, i) => (
            <button
              type="button"
              key={label}
              aria-pressed={grams === !!i}
              onMouseDown={(e) => e.preventDefault()}
              onClick={() => toggle(!!i)}
            >
              {label}
            </button>
          ))}
        </div>
      )}
      <output>
        {displayQty(kg ?? 0, true)} kg × {formatBRL(price / 100)}/kg ={' '}
        <b>{formatBRL(Math.round((Math.round((kg ?? 0) * 1000) * price) / 1000) / 100)}</b>
      </output>
      {live ? (
        <button className="tile" type="button" onClick={manual}>
          Digitar peso
        </button>
      ) : (
        <MoneyPad pad={pad} />
      )}
    </div>
  );
}
