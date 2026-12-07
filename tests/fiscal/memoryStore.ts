// Banco em memória com as mesmas regras de unicidade da migration (uma nota ativa por pedido).
import type { FiscalStore, OrderRow } from '../../supabase/functions/fiscal-nfce/store';
import { StoreError } from '../../supabase/functions/fiscal-nfce/store';
import type { FiscalDocument, FiscalSettingsRow, ProductFiscalData } from '../../supabase/functions/_shared/fiscal/types';
import type { SaleItem } from '../../supabase/functions/_shared/fiscal/nfce';

export function createMemoryStore(init: {
  tenantId: string; settings?: Partial<FiscalSettingsRow>; moduleEnabled?: boolean; vaultKey?: string | null;
  orders?: OrderRow[]; items?: Record<string, SaleItem[]>; fiscal?: Record<string, ProductFiscalData>;
  products?: Array<{ id: string; name: string; price: number; sku?: string | null }>;
}) {
  const creds = new Map<string, string>();
  const docs = new Map<string, FiscalDocument & { lease_until?: string | null }>();
  let n = 0;
  const settings: FiscalSettingsRow = {
    tenant_id: init.tenantId, needs_invoice: 'yes', business_kind: 'simples', legal_notice_accepted_at: '2026-12-06T00:00:00Z',
    cnpj: '12345678000195', razao_social: 'Adega Teste LTDA', inscricao_estadual: '110042490114', uf: 'SP', regime_tributario: 1,
    certificate_in_focus: true, certificate_valid_until: null, sefaz_nfce_enabled: true, csc_in_focus: true, contingency_in_focus: true,
    focus_homolog_connected_at: null, focus_homolog_hint: null, focus_prod_connected_at: null, focus_prod_hint: null,
    test_invoice_ok_at: null, environment: 'homologacao', live_enabled: false, live_enabled_at: null, ask_cpf: 'always', auto_emit: true, current_step: 1,
    ...init.settings,
  };
  const state = { moduleEnabled: init.moduleEnabled ?? true, settings, creds, docs };
  const store: FiscalStore = {
    async moduleEnabled() { return state.moduleEnabled; },
    async settings() { return state.settings; },
    async markTestOk() { state.settings.test_invoice_ok_at = new Date().toISOString(); },
    async getCiphertext(t, env) { return creds.get(`${t}:${env}`) ?? null; },
    async putCredential(t, env, c, hint) {
      creds.set(`${t}:${env}`, c);
      if (env === 'homologacao') { state.settings.focus_homolog_connected_at = 'now'; state.settings.focus_homolog_hint = hint; }
      else { state.settings.focus_prod_connected_at = 'now'; state.settings.focus_prod_hint = hint; }
    },
    async deleteCredential(t, env) { creds.delete(`${t}:${env}`); },
    async vaultKey() { return init.vaultKey ?? null; },
    async order(t, id) { return (init.orders || []).find(o => o.id === id && o.tenant_id === t) ?? null; },
    async orderItems(id) { return structuredClone(init.items?.[id] || []); },
    async productFiscal(_t, ids) { return Object.fromEntries(ids.filter(id => init.fiscal?.[id]).map(id => [id, init.fiscal![id]])); },
    async testProduct() { return (init.products || []).find(p => init.fiscal?.[p.id]) ?? null; },
    async activeDocForOrder(orderId) { return [...docs.values()].find(d => d.order_id === orderId && ['pending', 'processing', 'authorized', 'queued'].includes(d.status)) ?? null; },
    async insertDoc(row) {
      if (row.order_id && (await store.activeDocForOrder(row.order_id))) throw new StoreError('DUPLICATE');
      const doc = { id: `00000000-0000-4000-8000-${String(++n).padStart(12, '0')}`, contingency: false, created_at: new Date().toISOString(), ...row } as FiscalDocument;
      docs.set(doc.id, doc); return structuredClone(doc);
    },
    async updateDoc(id, patch) { const d = { ...docs.get(id)!, ...patch }; docs.set(id, d); return structuredClone(d); },
    async getDoc(t, id) { const d = docs.get(id); return d && d.tenant_id === t ? structuredClone(d) : null; },
    async claimQueue(t, limit) {
      const now = Date.now();
      const due = [...docs.values()].filter(d => d.status === 'queued' && (!t || d.tenant_id === t) && (!d.next_attempt_at || Date.parse(d.next_attempt_at) <= now)
        && (!d.lease_until || Date.parse(d.lease_until) < now)).slice(0, limit);
      for (const d of due) d.lease_until = new Date(now + 120_000).toISOString();
      return structuredClone(due);
    },
  };
  return { store, state };
}
