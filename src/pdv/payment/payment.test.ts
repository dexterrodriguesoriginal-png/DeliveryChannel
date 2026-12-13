import { expect, it } from 'vitest';
import { mapGroup } from '../../repositories/productOptionRepository';
import { subtotal, type Line } from '../sale/cart';
import { parseMoney, quickCash, remaining, totalChange, validate, toPayload, type PaymentLine } from './payment';

const cash: PaymentLine = { method: 'CASH', amount: 1740, received: 2000 };
const card: PaymentLine = { method: 'DEBIT_CARD', amount: 2000, reference: ' ' };
it('fecha de duas a quatro parcelas e separa o troco', () => {
  for (const count of [1, 2, 3]) {
    const lines = [card, ...Array(count).fill(cash)];
    expect(validate(2000 + count * 1740, lines).ok).toBe(true);
    expect(totalChange(lines)).toBe(count * 260);
  }
  expect(remaining(3740, [card])).toBe(1740);
  expect(toPayload([card, cash])).toStrictEqual([{ method: 'DEBIT_CARD', amount: 20 },
    { method: 'CASH', amount: 17.4, received: 20 }]);
  expect(validate(10000, Array(5).fill(card)).ok).toBe(false);
  for (const line of [{ ...card, received: 2000 }, { ...card, reference: 'x'.repeat(121) },
    { ...cash, received: 10 }, { ...card, method: 'PIX' as const }])
    expect(validate(line.amount, [line]).ok).toBe(false);
  for (const amount of [0, -1, 1.1, 100000001]) expect(validate(amount, [{ ...card, amount }]).ok).toBe(false);
});
it('interpreta reais sem arredondar frações extras', () => {
  expect(['37,4','37.40','R$ 1.234,56','0.123'].map(parseMoney)).toEqual([3740,3740,123456,null]);
  expect(remaining(30, [10,20].map(amount => ({ ...card, amount })))).toBe(0);
  expect(quickCash(500)).toEqual([500,1000,2000,5000]);
  expect(quickCash(3740)).toEqual([3740,5000,10000,20000]);
});
it('respeita o arredondamento por linha, adicionais e cupom', () => {
  const group = mapGroup({ id:'g' }, [{id:'a', extra_price_cents:100}]);
  const lines = [{qty:0.333, product:{priceCents:999, groups:[]}, options:[]},
    {qty:1, product:{priceCents:500, groups:[group]}, options:[{groupId:'g',optionId:'a',qty:1}]}] as Line[];
  expect(validate(subtotal({lines}) - 50, [{ ...card, amount:883 }]).ok).toBe(true);
});
