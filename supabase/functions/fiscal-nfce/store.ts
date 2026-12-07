// Acesso ao banco da Edge Function `fiscal-nfce` (cliente service_role). Isolado para os testes usarem um dublê.
// deno-lint-ignore-file no-explicit-any
import type { FiscalDocument, FiscalEnvironment, FiscalSettingsRow, ProductFiscalData } from '../_shared/fiscal/types.ts';
import type { SaleItem, SaleOrder } from '../_shared/fiscal/nfce.ts';

export interface OrderRow extends SaleOrder { tenant_id: string; payment_status: string }
export interface FiscalStore {
  moduleEnabled(tenantId: string): Promise<boolean>;
  settings(tenantId: string): Promise<FiscalSettingsRow | null>;
  markTestOk(tenantId: string): Promise<void>;
  getCiphertext(tenantId: string, env: FiscalEnvironment): Promise<string | null>;
  putCredential(tenantId: string, env: FiscalEnvironment, ciphertext: string, hint: string): Promise<void>;
  deleteCredential(tenantId: string, env: FiscalEnvironment): Promise<void>;
  vaultKey(): Promise<string | null>;
  order(tenantId: string, orderId: string): Promise<OrderRow | null>;
  orderItems(orderId: string): Promise<SaleItem[]>;
  productFiscal(tenantId: string, productIds: string[]): Promise<Record<string, ProductFiscalData>>;
  testProduct(tenantId: string): Promise<{ id: string; name: string; price: number; sku?: string | null } | null>;
  activeDocForOrder(orderId: string): Promise<FiscalDocument | null>;
  insertDoc(row: Partial<FiscalDocument>): Promise<FiscalDocument>;
  updateDoc(id: string, patch: Partial<FiscalDocument> & { lease_until?: string | null }): Promise<FiscalDocument>;
  getDoc(tenantId: string, id: string): Promise<FiscalDocument | null>;
  claimQueue(tenantId: string | null, limit: number): Promise<FiscalDocument[]>;
}

export class StoreError extends Error { constructor(public code: string, message?: string) { super(message || code); } }
const must = <T>(r: { data: T; error: any }, code = 'STORAGE_ERROR'): T => {
  if (r.error) throw new StoreError(r.error.code === '23505' ? 'DUPLICATE' : code, String(r.error.message || code).slice(0, 120));
  return r.data;
};

export function supabaseFiscalStore(db: any): FiscalStore {
  return {
    async moduleEnabled(tenantId) {
      const r = await db.from('tenant_modules').select('enabled').eq('tenant_id', tenantId).eq('module_key', 'nota_fiscal').maybeSingle();
      return (must(r) as { enabled?: boolean } | null)?.enabled === true;
    },
    async settings(tenantId) {
      return must(await db.from('tenant_fiscal_settings').select('*').eq('tenant_id', tenantId).maybeSingle());
    },
    async markTestOk(tenantId) {
      must(await db.from('tenant_fiscal_settings').update({ test_invoice_ok_at: new Date().toISOString(), updated_at: new Date().toISOString() }).eq('tenant_id', tenantId));
    },
    async getCiphertext(tenantId, env) {
      return must(await db.rpc('fiscal_get_credential', { p_tenant: tenantId, p_env: env })) as string | null;
    },
    async putCredential(tenantId, env, ciphertext, hint) {
      must(await db.rpc('fiscal_put_credential', { p_tenant: tenantId, p_env: env, p_ciphertext: ciphertext, p_hint: hint }));
    },
    async deleteCredential(tenantId, env) {
      must(await db.rpc('fiscal_delete_credential', { p_tenant: tenantId, p_env: env }));
    },
    async vaultKey() {
      const r = await db.rpc('fiscal_vault_key');
      return r.error ? null : (r.data as string | null);
    },
    async order(tenantId, orderId) {
      return must(await db.from('orders').select('id,tenant_id,total_amount,discount,delivery_fee,payment_method,payment_status').eq('id', orderId).eq('tenant_id', tenantId).maybeSingle());
    },
    async orderItems(orderId) {
      const items = must(await db.from('order_items').select('product_id,product_name,quantity,unit_price,total_price,unit').eq('order_id', orderId)) as SaleItem[];
      const ids = [...new Set(items.map(i => i.product_id).filter(Boolean))] as string[];
      if (ids.length) {
        const skus = must(await db.from('products').select('id,sku').in('id', ids)) as Array<{ id: string; sku: string | null }>;
        const map = new Map(skus.map(s => [s.id, s.sku]));
        for (const i of items) if (i.product_id) i.sku = map.get(i.product_id) || null;
      }
      return items;
    },
    async productFiscal(tenantId, productIds) {
      if (!productIds.length) return {};
      const rows = must(await db.from('product_fiscal_data').select('*').eq('tenant_id', tenantId).in('product_id', productIds)) as Array<ProductFiscalData & { product_id: string }>;
      return Object.fromEntries(rows.map(r => [r.product_id, r]));
    },
    async testProduct(tenantId) {
      const rows = must(await db.from('product_fiscal_data').select('product_id').eq('tenant_id', tenantId).not('ncm', 'is', null).limit(20)) as Array<{ product_id: string }>;
      if (!rows.length) return null;
      const products = must(await db.from('products').select('id,name,price,sku').eq('tenant_id', tenantId).in('id', rows.map(r => r.product_id)).limit(20)) as Array<{ id: string; name: string; price: number; sku: string | null }>;
      return products.find(p => Number(p.price) > 0) || products[0] || null;
    },
    async activeDocForOrder(orderId) {
      return must(await db.from('order_fiscal_documents').select('*').eq('order_id', orderId).in('status', ['pending', 'processing', 'authorized', 'queued']).maybeSingle());
    },
    async insertDoc(row) {
      return must(await db.from('order_fiscal_documents').insert(row).select('*').single());
    },
    async updateDoc(id, patch) {
      return must(await db.from('order_fiscal_documents').update({ ...patch, updated_at: new Date().toISOString() }).eq('id', id).select('*').single());
    },
    async getDoc(tenantId, id) {
      return must(await db.from('order_fiscal_documents').select('*').eq('id', id).eq('tenant_id', tenantId).maybeSingle());
    },
    async claimQueue(tenantId, limit) {
      return must(await db.rpc('fiscal_claim_queue', { p_tenant: tenantId, p_limit: limit })) as FiscalDocument[];
    },
  };
}
