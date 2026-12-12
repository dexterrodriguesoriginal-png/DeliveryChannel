import { lineCents, unitCents, type Line } from './cart';
import { displayQty } from './quantity';

export const HERO_REST_MS = 5000;

export function heroData(line: Line) {
  const { name, unit, soldByWeight, sku, codes, listPriceCents, priceCents } = line.product;
  const saving = Math.max(0, listPriceCents - priceCents);
  const unitPrice = unitCents(line);
  return {
    name, unit, soldByWeight,
    qty: displayQty(line.qty, soldByWeight),
    unitCents: unitPrice,
    listUnitCents: unitPrice + saving,
    discountPercent: saving ? Math.round(100 * saving / listPriceCents) : 0,
    discountCents: Math.round(saving * Math.round(line.qty * 1000) / 1000),
    referencia: sku || codes[0] || '',
    subtotalCents: lineCents(line),
  };
}
