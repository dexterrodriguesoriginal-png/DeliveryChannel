import { useState } from 'react';
import { CameraPanel } from '../camera/CameraPanel';
import { formatBRL } from '../pdvErrors';
import { methods, milli, type Sale, type Selection } from './returns';

export function Locate({ find, reprint }: { find: (query: string) => void; reprint: () => void }) {
  const [camera, setCamera] = useState(false);
  const [number, setNumber] = useState('');
  return (
    <>
      <form
        onSubmit={(e) => {
          e.preventDefault();
          find(number);
        }}
      >
        <label>
          Número do pedido ou cupom
          <input
            data-start
            required
            inputMode="numeric"
            maxLength={40}
            value={number}
            onChange={(e) => setNumber(e.target.value)}
          />
        </label>
        <button className="cash-primary">Localizar venda</button>
      </form>
      <button onClick={() => setCamera(!camera)}>Ler com câmera</button>
      {camera && (
        <CameraPanel
          close={() => setCamera(false)}
          read={(text) => {
            setCamera(false);
            setNumber(text);
            find(text);
          }}
        />
      )}
      <button onClick={reprint}>Reimprimir devolução deste turno</button>
    </>
  );
}
export type Draft = Record<string, { text: string; damaged: boolean }>;
export const balance = (item: Sale['items'][number]) => (milli(item.quantity) - milli(item.returned)) / 1000;
export function selections(sale: Sale, draft: Draft): Selection[] {
  return sale.items.flatMap((item) => {
    const row = draft[item.id];
    if (!row?.text) return [];
    const quantity = /^\d+([.,]\d{1,3})?$/.test(row.text) ? Number(row.text.replace(',', '.')) : NaN;
    return quantity === 0 ? [] : [{ id: item.id, quantity, damaged: row.damaged }];
  });
}
const display = (n: number) => String(n).replace('.', ',');
export function ReturnItems({
  sale,
  draft,
  change,
}: {
  sale: Sale;
  draft: Draft;
  change: (d: Draft) => void;
}) {
  const available = sale.items.filter((i) => i.allowed && balance(i) > 0);
  return (
    <>
      <section>
        <strong>
          Pedido #{sale.number} · {formatBRL(sale.total)}
        </strong>
        <p>
          {new Date(sale.created_at).toLocaleString('pt-BR')} · {sale.operator}
        </p>
        {Object.keys(sale.payments)
          .map((m) => methods[m])
          .join(' + ')}
      </section>
      {available.length ? (
        <button
          data-start
          onClick={() =>
            change(
              Object.fromEntries(
                available.map((i) => [i.id, { text: display(balance(i)), damaged: !!draft[i.id]?.damaged }]),
              ),
            )
          }
        >
          Devolver tudo
        </button>
      ) : (
        <p role="status">Nada a devolver nesta venda.</p>
      )}
      {sale.items.map((i) => {
        const row = draft[i.id] ?? { text: '', damaged: false };
        const set = (text: string, damaged = row.damaged) => change({ ...draft, [i.id]: { text, damaged } });
        const qty = Number(row.text.replace(',', '.')) || 0;
        const adjust = (by: number) =>
          set(display(Math.min(balance(i), Math.max(0, (milli(qty) + by * 1000) / 1000))));
        return (
          <section key={i.id}>
            {i.photo && <img src={i.photo} alt="" />}
            <b>{i.name}</b>
            <p>
              Vendido {display(i.quantity)} · Já devolvido {display(i.returned)}
            </p>
            {!i.allowed ? (
              <small>Item composto ou indisponível para devolução</small>
            ) : !balance(i) ? (
              <small>Devolvido</small>
            ) : (
              <>
                <div className="return-qty">
                  <button aria-label={'Diminuir ' + i.name} onClick={() => adjust(-1)}>
                    −
                  </button>
                  <input
                    aria-label={'A devolver ' + i.name}
                    inputMode="decimal"
                    placeholder="0"
                    value={row.text}
                    onChange={(e) => set(e.target.value)}
                  />
                  <button aria-label={'Aumentar ' + i.name} onClick={() => adjust(1)}>
                    +
                  </button>
                </div>
                <label className="damage">
                  <input
                    type="checkbox"
                    checked={row.damaged}
                    onChange={(e) => set(row.text, e.target.checked)}
                  />{' '}
                  Avariado — não voltar ao estoque
                </label>
              </>
            )}
          </section>
        );
      })}
    </>
  );
}
