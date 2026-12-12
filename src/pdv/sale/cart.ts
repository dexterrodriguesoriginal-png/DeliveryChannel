import type { SelectedProductOption } from '../../types';
import type { Product } from './pdvCatalogApi';
import { optionPriceCents } from '../../lib/addons';
import { quantity } from './quantity';

export type Line = { key: string; product: Product; qty: number; options: SelectedProductOption[] };
export type Cart = { lines: Line[]; idempotencyKey?: string; couponCode?: string; selected?: string };
export const emptyCart: Cart = { lines: [] };
export const unitCents = (line: Line) =>
  line.product.priceCents + optionPriceCents(line.product.groups, line.options);
export const lineCents = (line: Line) => Math.round((unitCents(line) * Math.round(line.qty * 1000)) / 1000);
export const subtotal = (cart: Cart) => cart.lines.reduce((sum, line) => sum + lineCents(line), 0);

export function edit(cart: Cart, key: string, text: string): Cart {
  return {
    ...cart,
    lines: cart.lines.map((l) => (l.key === key ? { ...l, qty: quantity(text, l.product.soldByWeight) } : l)),
  };
}
export function remove(cart: Cart, key: string): Cart {
  const lines = cart.lines.filter((l) => l.key !== key);
  return lines.length ? { ...cart, lines, selected: lines[lines.length - 1].key } : emptyCart;
}
export function add(
  cart: Cart,
  product: Product,
  qty: number,
  newKey: string,
  options: SelectedProductOption[] = [],
): Cart {
  quantity(String(qty), product.soldByWeight);
  const key = JSON.stringify([
    product.id,
    options.map((o) => [o.groupId, o.optionId, o.qty, o.fraction ?? null]).sort(),
  ]);
  const existing = cart.lines.find((l) => l.key === key);
  const next = { ...cart, selected: key, idempotencyKey: cart.idempotencyKey ?? newKey };
  if (existing) return edit(next, key, String(Math.round((existing.qty + qty) * 1000) / 1000));
  if (cart.lines.length >= 100) throw new Error('O pedido aceita até 100 linhas.');
  return { ...next, lines: [...cart.lines, { key, product, qty, options }] };
}
