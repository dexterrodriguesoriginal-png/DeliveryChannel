import type { Line } from './cart';
import { heroData } from './hero';
import { ProductPhoto } from './ProductGrid';

type Props = { line: Line; orderSubtotal: number; money: (cents: number) => string };

export function CurrentItem({ line, orderSubtotal, money }: Props) {
  const item = heroData(line);
  const promo = item.listUnitCents > item.unitCents;
  const extras = line.options.map(o => {
    const group = line.product.groups.find(g => g.id === o.groupId);
    const option = group?.options.find(opt => opt.id === o.optionId);
    return option && `${o.qty} × ${option.name}`;
  }).filter(Boolean).join(' · ');
  return (
    <section className="sale-current" aria-label="Item atual">
      <div className="sr-only" aria-live="polite" aria-atomic="true">
        {item.name}, {item.qty} {item.soldByWeight ? "kg" : item.unit}, subtotal {money(item.subtotalCents)}
      </div>
      <header>
        <b>Item atual</b>
        {item.referencia && <span>Ref. {item.referencia}</span>}
      </header>
      <div className="sale-current-body">
        <ProductPhoto key={line.product.id} product={line.product} />
        <div>
          <h1>{item.name}</h1>
          {extras && <p title={extras}>{extras}</p>}
          <div className="sale-current-price">
            <span><small>Quantidade</small>{item.qty} {item.soldByWeight ? "kg" : item.unit}</span>
            <span><small>Preço unitário {promo && <s>{money(item.listUnitCents)}</s>}</small>
              {money(item.unitCents)}{item.soldByWeight && "/kg"}
            </span>
          </div>
          {promo && <div className="sale-saving">
            <b>−{item.discountPercent}%</b> Economia de {money(item.discountCents)}
          </div>}
        </div>
      </div>
      <div className="sale-current-sum">Subtotal do item <strong>{money(item.subtotalCents)}</strong></div>
      <footer>Subtotal do pedido <b>{money(orderSubtotal)}</b></footer>
    </section>
  );
}
