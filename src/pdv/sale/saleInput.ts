import type { PdvCatalogItem, PdvSaleInput } from '../../repositories/pdvSaleRepository';
import type { Cart } from './cart';
export const newSaleKey = () => crypto.randomUUID();
export const catalogItems = (cart: Cart): PdvCatalogItem[] =>
  cart.lines.filter(line => !line.product.custom).map(({ product, qty, options }) => ({
    productId: product.id,
    soldByWeight: product.soldByWeight,
    quantity: qty,
    options,
  }));
export function buildSaleInput(
  cart: Cart,
  context: Pick<PdvSaleInput, 'deviceToken' | 'idempotencyKey' | 'couponCode'>,
): PdvSaleInput {
  const items = cart.lines.map((line): PdvSaleInput['items'][number] =>
    line.product.custom
      ? { kind: 'CUSTOM', name: line.product.name, unitPrice: line.product.priceCents / 100, quantity: line.qty }
      : catalogItems({ lines: [line] })[0],
  );
  return { ...context, items, payments: [] };
}
