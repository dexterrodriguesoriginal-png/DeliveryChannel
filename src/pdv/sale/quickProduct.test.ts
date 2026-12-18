import { expect, it } from 'vitest';
import { quickProduct } from './MobileSale';
import { buildSaleInput } from './saleInput';
import { add, emptyCart } from './cart';

it('envia somente os campos de CUSTOM, sem ID de estoque', () => {
  const cart = add(emptyCart, quickProduct(' Bala ', '0,01'), 999, 'key');
  expect(buildSaleInput(cart, {deviceToken:'token',idempotencyKey:'key'}).items)
    .toEqual([{kind:'CUSTOM',name:'Bala',unitPrice:0.01,quantity:999}]);
});
it.each([[' ', '2'], ['a'.repeat(81),'3'],['Dose','0'],['Dose','100000'],['Dose','2.345']])('rejeita %s a %s', (name, price) => {
  expect(() => quickProduct(name,price)).toThrow();
});
