import { expect, it } from 'vitest';
import { transition } from './steps';
it('only advances on request, requires items and returns to products after checkout', () => {
  expect(transition('Produtos', 'add', 1)).toBe('Produtos');
  expect(transition('Produtos', 'next', 0)).toBe('Carrinho');
  expect(transition('Carrinho', 'next', 0)).toBe('Carrinho');
  expect(transition('Carrinho', 'next', 1)).toBe('Pagamento');
  expect(transition('Pagamento', 'back', 1)).toBe('Carrinho');
  expect(transition('Carrinho', 'back', 1)).toBe('Produtos');
  expect(transition('Pagamento', 'done', 1)).toBe('Produtos');
});
