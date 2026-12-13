import { it, expect } from 'vitest';
import { derive } from './state';
import type { Cart } from '../sale/cart';
it('projeta apenas campos públicos, inclusive em PIX', () => {
  const product = { name: 'Café', priceCents: 500, groups: [], unit: 'un', cost: 10, photo: 'data:private' };
  const cart = {
    selected: 'a',
    lines: ['a', 'b'].map((key) => ({ key, product, qty: 2, options: [], operator: 'secret' })),
    customer: 'secret',
  } as unknown as Cart;
  const row = { name: 'Café', quantity: 2, unit: 'un', unit_price: 5, total: 10, photo: null };
  expect(derive(cart, 150)).toEqual({
    mode: 'SALE',
    items: [row, row],
    current: 0,
    total: 18.5,
    subtotal: 20,
    discount: 1.5,
  });
  const pix = { brcode: 'payment', amount: 18.5, expires_at: null, status: 'PENDING' as const };
  const extra = { ...pix, taxId: 'secret' };
  expect(derive(cart, 150, extra)).toEqual({ mode: 'PIX', pix });
  expect(derive(cart, 150, { ...pix, status: 'PAID' })).toEqual({ mode: 'PAID' });
});
