import type { PdvCatalogItem, PdvSaleInput } from '../../repositories/pdvSaleRepository';
import type { Cart } from './cart';
export const newSaleKey = () => crypto.randomUUID();
export const catalogItems = (cart: Cart): PdvCatalogItem[] =>
  cart.lines.map(({ product, qty, options }) => ({
    productId: product.id,
    soldByWeight: product.soldByWeight,
    quantity: qty,
    options,
  }));
export function buildSaleInput(
  cart: Cart,
  context: Pick<PdvSaleInput, 'deviceToken' | 'idempotencyKey' | 'couponCode'>,
): PdvSaleInput {
  return { ...context, items: catalogItems(cart), payments: [] };
}
