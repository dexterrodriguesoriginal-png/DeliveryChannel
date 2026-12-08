import { beforeEach, describe, expect, it, vi } from 'vitest';

const backend = vi.hoisted(() => ({ rpc: vi.fn(), insert: vi.fn(), update: vi.fn(), from: vi.fn(), selectArg: vi.fn() }));
vi.mock('../../lib/supabase', () => ({ isSupabaseConfigured: true, supabase: { from: backend.from, rpc: backend.rpc } }));

import { productRepository } from '../productRepository';

const TENANT = '20000000-0000-4000-8000-000000000001';
const PRODUCT = '20000000-0000-4000-8000-000000000002';
const row = { id: PRODUCT, tenant_id: TENANT, name: 'Queijo', price: '40', cost_price: '0', stock_quantity: '1', is_active: true, unit: 'kg' };

beforeEach(() => {
  vi.clearAllMocks();
  const query: any = {
    insert: (v: unknown) => { backend.insert(v); return query; },
    update: (v: unknown) => { backend.update(v); return query; },
    select: (v?: string) => { backend.selectArg(v); return query; },
    eq: () => query, order: () => query,
    single: async () => ({ data: row, error: null }),
    then: (resolve: (v: unknown) => void) => resolve({ data: [row], error: null }),
  };
  backend.from.mockReturnValue(query);
  backend.rpc.mockReturnValue({ single: async () => ({ data: row, error: null }) });
});

describe('productRepository — E3', () => {
  it('lista com os códigos adicionais só quando pedido', async () => {
    await productRepository.getProducts({} as any, TENANT, true);
    expect(backend.selectArg).toHaveBeenLastCalledWith('*, product_barcodes(code)');
    await productRepository.getProducts({} as any, TENANT);
    expect(backend.selectArg).toHaveBeenLastCalledWith('*');
  });

  it('salva produto, códigos e custo numa única chamada atômica', async () => {
    const saved = await productRepository.update({} as any, TENANT, PRODUCT, {
      name: 'Queijo', cost: 0, unit: 'kg', barcode: '789', extraBarcodes: ['111'], soldByWeight: true, scalePlu: '0123',
    });
    expect(backend.rpc).toHaveBeenCalledTimes(1);
    expect(backend.rpc).toHaveBeenCalledWith('pdv_save_catalog_product', {
      p_tenant_id: TENANT, p_product_id: PRODUCT,
      p_fields: expect.objectContaining({ cost_price: 0, sold_by_weight: true, scale_plu: '0123', barcode: '789' }),
      p_extra_codes: ['111'],
    });
    expect(backend.update).not.toHaveBeenCalled();
    expect(saved.cost).toBe(0);
    expect(saved.extraBarcodes).toEqual(['111']);
  });

  it('cria pelo mesmo caminho e manda p_product_id nulo', async () => {
    await productRepository.create({} as any, TENANT, { name: 'Queijo', price: 40, unit: 'kg', categoryId: '', extraBarcodes: [], barcode: null } as any);
    expect(backend.rpc).toHaveBeenCalledWith('pdv_save_catalog_product', expect.objectContaining({ p_product_id: null, p_extra_codes: [] }));
  });

  it('sem os campos do PDV usa o caminho antigo e custo zero continua sendo "sem custo"', async () => {
    await productRepository.update({} as any, TENANT, PRODUCT, { name: 'Coca', cost: 0 });
    expect(backend.rpc).not.toHaveBeenCalled();
    expect(backend.update).toHaveBeenCalledWith(expect.objectContaining({ cost_price: null }));
    await productRepository.create({} as any, TENANT, { name: 'Coca', price: 5, cost: 0, categoryId: '' } as any);
    expect(backend.insert).toHaveBeenCalledWith(expect.objectContaining({ cost_price: null }));
    expect(backend.rpc).not.toHaveBeenCalled();
  });

  it.each([
    ['23505', 'duplicate key value violates unique constraint "pdv_product_barcode_keys_pkey"', /código de barras já está cadastrado/],
    ['23505', 'duplicate key value violates unique constraint "product_barcodes_tenant_id_code_key"', /código de barras já está cadastrado/],
    ['23505', 'duplicate key value violates unique constraint "products_tenant_scale_plu_key"', /PLU da balança já está cadastrado/],
    ['23514', 'violates check constraint "products_pdv_weight_check"', /quilograma ou grama/],
    ['23514', 'violates check constraint "products_pdv_plu_check"', /quilograma ou grama/],
    ['23514', 'violates check constraint "products_pdv_unit_check"', /selecione unidade/],
  ])('traduz %s (%s)', async (code, message, expected) => {
    backend.rpc.mockReturnValue({ single: async () => ({ data: null, error: { code, message } }) });
    await expect(productRepository.update({} as any, TENANT, PRODUCT, { extraBarcodes: [], barcode: 'x' })).rejects.toThrow(expected);
  });
});
