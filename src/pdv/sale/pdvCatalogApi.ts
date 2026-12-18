import { pdvClient } from '../device/pdvDeviceApi';
import type { ProductOptionGroup } from '../../types';
import { mapGroup } from '../../repositories/productOptionRepository';
import { mapCouponPreview, toServerItems } from '../../repositories/orderMappers';
import type { PdvCatalogItem } from '../../repositories/pdvSaleRepository';

async function operatorClient() {
  const client = pdvClient();
  const { data, error } = await client.auth.getSession();
  if (error || !data.session) throw new Error('Sessão do operador indisponível. Entre novamente.');
  return client;
}

export type Product = {
  custom?: boolean;
  stock_quantity?: number; min_stock?: number;
  id: string;
  name: string;
  listPriceCents: number;
  priceCents: number;
  soldByWeight: boolean;
  scalePlu?: string | null;
  unit: string;
  sku: string;
  codes: string[];
  category: string;
  categoryId: string | null;
  categoryColor: string | null;
  categoryImage: string | null;
  categoryOrder: number;
  photo: string | null;
  groups: ProductOptionGroup[];
};

export async function loadOptionGroups(tenantId: string, productIds: string[]) {
  const client = await operatorClient();
  const result = new Map<string, ProductOptionGroup[]>();
  const enabled = await client.rpc('product_options_public_enabled', { p_tenant: tenantId });
  if (enabled.error) throw enabled.error;
  if (!enabled.data) return result;
  const ids = new Set(productIds);
  for (let start = 0; ; start += 500) {
    const { data, error } = await client
      .from('product_option_groups')
      .select(
        'id,tenant_id,name,type,min_select,max_select,allow_repeat,pricing_rule,active,sort,product_option_group_links(product_id),product_options(id,tenant_id,group_id,name,extra_price_cents,active,sold_out,sort)',
      )
      .eq('tenant_id', tenantId)
      .eq('active', true)
      .eq('product_options.active', true)
      .order('sort')
      .order('id')
      .order('sort', { referencedTable: 'product_options' })
      .range(start, start + 499);
    if (error) throw error;
    for (const row of data) {
      const group = mapGroup(row, row.product_options);
      for (const { product_id } of row.product_option_group_links)
        if (ids.has(product_id)) result.set(product_id, [...(result.get(product_id) ?? []), group]);
    }
    if (data.length < 500) return result;
  }
}

/** Só https ou caminho da própria loja (/demo/foto.svg); bloqueia http:, data:, javascript: e //host. */
function safeImage(value?: string | null) {
  const url = value?.trim();
  if (!url) return null;
  if (/^\/(?![\/\\])/.test(url)) return url;
  try {
    return new URL(url).protocol === 'https:' ? url : null;
  } catch {
    return null;
  }
}

export async function loadCatalog(tenantId: string) {
  const client = await operatorClient();
  const products: Product[] = [];
  for (let start = 0; ; start += 500) {
    const { data, error } = await client
      .from('products')
      .select(
        'id,name,price,promotional_price,sku,unit,stock_quantity,min_stock,sold_by_weight,scale_plu,image_url,barcode,product_barcodes(code),categories(id,name,color,image_url,display_order)',
      )
      .eq('tenant_id', tenantId)
      .eq('is_active', true)
      .eq('carousel_only', false)
      .order('name')
      .order('id')
      .range(start, start + 499);
    if (error) throw error;
    for (const row of data) {
      const category = Array.isArray(row.categories) ? row.categories[0] : row.categories;
      products.push({
        id: row.id,
        name: row.name,
        stock_quantity: row.stock_quantity, min_stock: row.min_stock,
        listPriceCents: Math.round(100 * row.price),
        priceCents: Math.round(
          100 *
            (row.promotional_price > 0 && row.promotional_price < row.price
              ? row.promotional_price
              : row.price),
        ),
        soldByWeight: !!row.sold_by_weight,
        unit: row.unit || 'un',
        sku: row.sku || '',
        scalePlu: row.scale_plu,
        codes: [row.barcode, ...row.product_barcodes.map((b) => b.code)].filter(Boolean),
        category: category?.name || 'Sem categoria',
        categoryId: category?.id ?? null,
        categoryColor: /^#[\da-f]{6}$/i.test(category?.color ?? '') ? category.color : null,
        categoryImage: safeImage(category?.image_url),
        categoryOrder: category?.display_order ?? Number.MAX_SAFE_INTEGER,
        photo: safeImage(row.image_url),
        groups: [],
      });
    }
    if (data.length < 500) break;
  }
  const groups = await loadOptionGroups(
    tenantId,
    products.map((p) => p.id),
  );
  for (const p of products) p.groups = groups.get(p.id) ?? [];
  return products;
}

export async function previewCoupon(
  tenantId: string,
  code: string,
  items: PdvCatalogItem[],
  customerId?: string,
) {
  const client = await operatorClient();
  // O mapeador legado trunca pesos. Preservar a quantidade decimal da E2.
  const lines = toServerItems(items).map((line, i) => ({ ...line, quantity: items[i].quantity }));
  const { data, error } = await client.rpc('validate_coupon_pos', {
    p_tenant_id: tenantId,
    p_code: code.trim().toUpperCase().replace(/\s+/g, ''),
    p_items: lines,
    p_customer_id: customerId ?? null,
  });
  if (error) throw error;
  return mapCouponPreview(data);
}
