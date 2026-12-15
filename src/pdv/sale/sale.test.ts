// @vitest-environment happy-dom
import { heroData } from './hero';
import { expect, it, vi, beforeEach } from 'vitest';
import { add, edit, remove, emptyCart, subtotal } from './cart';
import { newSaleKey, buildSaleInput } from './saleInput';
import { quantity } from './quantity';
import { indexCatalog } from './search';
import { createPdvSale } from '../../repositories/pdvSaleRepository';
import { loadCatalog, loadOptionGroups, previewCoupon, type Product } from './pdvCatalogApi';
import { mapGroup } from '../../repositories/productOptionRepository';
import { pdvClient } from '../device/pdvDeviceApi';

const { panel, operator } = vi.hoisted(() => ({
  panel: { from: vi.fn(), rpc: vi.fn() },
  operator: { auth: { getSession: vi.fn() }, from: vi.fn(), rpc: vi.fn() },
}));
vi.mock('../../lib/supabase', () => ({ supabase: panel, isSupabaseConfigured: true }));
vi.mock('../device/pdvDeviceApi', () => ({ pdvClient: () => operator }));
beforeEach(() => {
  vi.clearAllMocks();
  operator.auth.getSession.mockResolvedValue({ data: { session: {} } });
});
const product: Product = {
  id: 'p',
  name: 'Pão',
  category: 'Padaria',
  listPriceCents: 1010,
  priceCents: 1010,
  sku: 'ABC',
  codes: ['789', '987'],
  categoryId: '1',
  categoryOrder: 0,
  categoryImage: null,
  categoryColor: null,
  photo: null,
  soldByWeight: true,
  groups: [],
  unit: 'kg',
};
const choices = ['a', 'b'].map((optionId) => ({ groupId: 'g', optionId, qty: 1, fraction: 0.5 }));
it('mescla opções em qualquer ordem, preserva chave e arredonda por linha', () => {
  const group = mapGroup({ id: 'g', type: 'FLAVOR_SPLIT', pricing_rule: 'AVERAGE' }, [
    { id: 'a', extra_price_cents: 9 },
    { id: 'b', extra_price_cents: 10 },
  ]);
  const weighted = { ...product, groups: [group] };
  const cart = add(emptyCart, weighted, 0.35, newSaleKey());
  expect(subtotal(cart)).toBe(354);
  const extra = add(cart, weighted, 0.1, newSaleKey(), choices);
  const merged = add(extra, weighted, 0.25, newSaleKey(), [...choices].reverse());
  expect(merged.lines).toHaveLength(2);
  expect(subtotal(merged)).toBe(354 + 357);
  expect(merged.idempotencyKey).toBe(cart.idempotencyKey);
  expect(edit(merged, merged.selected!, '0,001').lines[1].qty).toBe(0.001);
  expect(() => add(merged, weighted, 9999.999, newSaleKey())).toThrow();
  expect(remove(cart, cart.selected!)).toEqual(emptyCart);
  expect(add(emptyCart, product, 1, newSaleKey()).idempotencyKey).not.toBe(cart.idempotencyKey);
});
it('valida limites de peso e unidade', () => {
  expect(quantity('0,350', true)).toBe(0.35);
  expect(quantity('9999,999', true)).toBe(9999.999);
  expect(quantity('999', false)).toBe(999);
  for (const s of ['0', '10000', '0,1111', '-1', '1e2', '']) expect(() => quantity(s, true)).toThrow();
  for (const s of ['0', '1000', '1,2', '1.0']) expect(() => quantity(s, false)).toThrow();
});
it('prioriza barras sobre SKU e resolve prefixos e nomes sem acento', () => {
  const other = { ...product, id: 'x', codes: [], sku: '789', name: 'Leite' };
  const search = indexCatalog([other, product]);
  expect(search('3*789')).toMatchObject({ prefix: '3', exact: product });
  expect(search('0,350*987')).toMatchObject({ prefix: '0,350', exact: product });
  expect(search('abc').exact).toBe(product);
  expect(search('pao').matches).toEqual([product]);
  expect(search('nada').matches).toEqual([]);
});
it('passa pelo serializador da E6 sem chamar o painel e preserva peso no cupom', async () => {
  const cart = add(emptyCart, product, 0.35, newSaleKey(), choices);
  const input = buildSaleInput(cart, {
    deviceToken: 'device',
    idempotencyKey: cart.idempotencyKey!,
    couponCode: 'TESTE',
  });
  expect(input.items[0]).toMatchObject({ soldByWeight: true, options: choices });
  expect(input.payments).toEqual([]);
  operator.rpc.mockResolvedValue({ data: { valid: true, discount: 1 } });
  await createPdvSale(input, pdvClient());
  await previewCoupon('t', 'teste', [
    { productId: 'p', quantity: 0.35, soldByWeight: true, options: choices },
  ]);
  for (const fn of ['validate_coupon_pos', 'pos_sale_v3'])
    expect(operator.rpc).toHaveBeenCalledWith(
      fn,
      expect.objectContaining({
        p_items: [
          expect.objectContaining({
            quantity: 0.35,
            options: choices.map((o) => ({ option_id: o.optionId, group_id: 'g', qty: 1, fraction: 0.5 })),
          }),
        ],
      }),
    );
  expect(panel.rpc).not.toHaveBeenCalled();
});
it('lê produtos sem custo e respeita adicionais desligados', async () => {
  const q = {
    select: vi.fn().mockReturnThis(),
    eq: vi.fn().mockReturnThis(),
    order: vi.fn().mockReturnThis(),
    range: vi.fn().mockResolvedValue({ data: [null, 8, 10, 12].map(promotional_price => ({
      price: 10, promotional_price, product_barcodes: [{ code: '123' }],
    }))  }),
  };
  operator.from.mockReturnValue(q);
  operator.rpc.mockResolvedValue({ data: false });
  expect(await loadCatalog('t')).toMatchObject([1000, 800, 1000, 1000].map(priceCents => ({
    codes: ['123'], priceCents, listPriceCents: 1000, groups: [],
  })));
  expect(q.select.mock.calls[0][0]).not.toMatch(/cost|\*/);
  expect(operator.from).toHaveBeenCalledTimes(1);
  expect(panel.from).not.toHaveBeenCalled();
});
it('exige sessão em todas as consultas', async () => {
  operator.auth.getSession.mockResolvedValue({ data: { session: null } });
  for (const call of [
    () => loadCatalog('t'),
    () => loadOptionGroups('t', []),
    () => previewCoupon('t', 'x', []),
  ])
    await expect(call()).rejects.toThrow(/Sessão do operador/);
  expect(operator.from).not.toHaveBeenCalled();
  expect(operator.rpc).not.toHaveBeenCalled();
});
it('exige escolha entre SKUs repetidos e prioriza o código de barras', () => {
  const other = { ...product, id: 'x', codes: [] };
  expect(indexCatalog([other, product])('abc').ambiguous).toBe(true);
  expect(indexCatalog([other, product])('789').exact).toBe(product);
});
it('respeita o limite de linhas da E6 e ainda permite mesclar', () => {
  const cart = Array.from({ length: 100 }, (_, i) => String(i)).reduce(
    (current, id) => add(current, { ...product, id }, 1, 'venda'),
    emptyCart,
  );
  expect(() => add(cart, product, 1, 'venda')).toThrow(/100 linhas/);
  expect(add(cart, { ...product, id: '0' }, 1, 'venda').lines[0].qty).toBe(2);
});

it('mostra preço com adicionais e desconta só o produto por peso', () => {
  const group = mapGroup({ id: 'g', type: 'FLAVOR_SPLIT', pricing_rule: 'AVERAGE' }, [
    { id: 'a', extra_price_cents: 10 }, { id: 'b', extra_price_cents: 10 },
  ]);
  const promo = { ...product, sku: '', groups: [group], listPriceCents: 1500 };
  expect(heroData(add(emptyCart, promo, 0.35, 'k', choices).lines[0])).toMatchObject({
    qty: '0,350', unit: 'kg', referencia: '789', unitCents: 1020, listUnitCents: 1510,
    discountPercent: 33, discountCents: 172, subtotalCents: 357,
  });
});

it('omite referência ausente e zera desconto sem promoção', () => {
  const plain = { ...product, sku: '', codes: [], soldByWeight: false };
  expect(heroData(add(emptyCart, plain, 2, 'k').lines[0])).toMatchObject({
    qty: '2', referencia: '', discountPercent: 0, discountCents: 0, subtotalCents: 2020,
  });
});
