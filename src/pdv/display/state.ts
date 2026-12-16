import { lineCents, subtotal, unitCents, type Cart } from '../sale/cart';
import type { Item } from '../screensaver/pdvScreensaverApi';
import type { PdvDesignResolved } from '../design/types';

export type Branding = {
  name: string;
  logo: string | null;
  design: Pick<PdvDesignResolved, 'brand' | 'colors' | 'screensaver' | 'type'>;
  items: Item[];
};
export type Pix = {
  brcode: string;
  amount: number;
  expires_at: string | null;
  status: 'PENDING' | 'EXPIRED' | 'PAID';
};
type ProductRow = {
  name: string;
  quantity: number;
  unit: string;
  unit_price: number;
  total: number;
  photo: string | null;
};
export type DisplayState =
  | { mode: 'IDLE' | 'PAID' | 'THANKS' }
  | { mode: 'SALE'; items: ProductRow[]; current: number; subtotal: number; discount: number; total: number }
  | { mode: 'PIX'; pix: Pix };
export const idle: DisplayState = { mode: 'IDLE' };
export function derive(cart: Cart, discount: number, pix?: Pix): DisplayState {
  if (pix) {
    const { brcode, amount, expires_at, status } = pix;
    if (status === 'PAID') return { mode: 'PAID' };
    if (brcode && brcode.length <= 512) return { mode: 'PIX', pix: { brcode, amount, expires_at, status } };
  }
  if (!cart.lines.length) return idle;
  const selected = cart.lines.findIndex((l) => l.key === cart.selected);
  const index = selected < 0 ? cart.lines.length - 1 : selected;
  const start = Math.min(index, Math.max(0, cart.lines.length - 60));
  const items = cart.lines.slice(start, start + 60).map((l) => {
    const { name, unit, photo } = l.product;
    return {
      name: Array.from(name).slice(0, 80).join(''),
      quantity: Number(l.qty.toFixed(3)),
      unit: unit.slice(0, 10),
      unit_price: unitCents(l) / 100,
      total: lineCents(l) / 100,
      photo: photo && photo.length <= 500 && /^https:\/\/[^\s/]+(\/\S*)?$/.test(photo) ? photo : null,
    };
  });
  // Reserva espaço para a representação jsonb do servidor.
  if (new TextEncoder().encode(JSON.stringify(items)).length > 14500)
    for (const item of items) item.photo = null;
  let current = index - start;
  // Nomes multibyte podem exceder o limite mesmo sem fotos. Preserve o item atual.
  const bytes = new TextEncoder();
  while (items.length > 1 && bytes.encode(JSON.stringify(items)).length > 14500) {
    if (current > 0) {
      items.shift();
      current--;
    } else items.pop();
  }
  const cents = subtotal(cart);
  return {
    mode: 'SALE',
    items,
    current,
    subtotal: cents / 100,
    discount: discount / 100,
    total: (cents - discount) / 100,
  };
}
