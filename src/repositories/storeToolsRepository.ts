import { supabase, isSupabaseConfigured } from '../lib/supabase';
import { isValidUuid } from '../lib/uuid';
import { BackendError, requireBackend, toBackendError } from '../lib/backend';
import { isToolKey, type ToolKey } from '../lib/tools/catalog';
import type { EntitlementStatus, ToolEntitlement } from '../lib/tools/access';

/** Ferramentas da loja: direito comercial, ativação unificada e ordem de Minhas ferramentas. */
export interface StoreToolsState {
  /** As tabelas novas existem neste ambiente (migração 20261207000100 aplicada). */
  available: boolean;
  entitlements: ReadonlyMap<ToolKey, ToolEntitlement>;
  /** Ordem salva de Minhas ferramentas; null = ordem padrão. */
  order: string[] | null;
  /** De onde veio a ordem: servidor (vale para a loja toda) ou este navegador (ambiente sem a migração). */
  orderSource: 'server' | 'local' | 'none';
}

export interface ActivationResult {
  alsoEnabled: ToolKey[];
}

const MISSING_SCHEMA = ['42P01', '42703', '42883', 'PGRST202', 'PGRST204', 'PGRST205'];
export function isMissingToolsSchema(error: { code?: string } | null | undefined): boolean {
  return !!error && MISSING_SCHEMA.includes(error.code || '');
}

const ORDER_ID = /^[a-z][a-z0-9_-]{0,39}$/;
export function sanitizeToolOrder(value: unknown): string[] | null {
  if (!Array.isArray(value)) return null;
  const out: string[] = [];
  for (const item of value) if (typeof item === 'string' && ORDER_ID.test(item) && !out.includes(item)) out.push(item);
  return out.slice(0, 40);
}

const localKey = (tenantId: string) => `dc.tools.menuOrder.v1.${tenantId}`;
function readLocalOrder(tenantId: string): string[] | null {
  try { return sanitizeToolOrder(JSON.parse(window.localStorage.getItem(localKey(tenantId)) || 'null')); } catch { return null; }
}
function writeLocalOrder(tenantId: string, items: string[]): void {
  try { window.localStorage.setItem(localKey(tenantId), JSON.stringify(items)); } catch { /* armazenamento indisponível */ }
}

const STATUSES: ReadonlySet<string> = new Set<EntitlementStatus>(['trial', 'active', 'canceled']);

function emptyState(tenantId: string | null): StoreToolsState {
  const local = tenantId ? readLocalOrder(tenantId) : null;
  return { available: false, entitlements: new Map(), order: local, orderSource: local ? 'local' : 'none' };
}

export const storeToolsRepository = {
  async getState(tenantId: string): Promise<StoreToolsState> {
    if (!isSupabaseConfigured || !isValidUuid(tenantId)) return emptyState(isValidUuid(tenantId) ? tenantId : null);
    const [entResult, orderResult] = await Promise.all([
      supabase.from('store_tool_entitlements')
        .select('tool_key, status, price_cents_snapshot, acquired_at, trial_ends_at, canceled_at, source')
        .eq('tenant_id', tenantId),
      supabase.from('store_tool_menu_order').select('items').eq('tenant_id', tenantId).maybeSingle(),
    ]);
    if (isMissingToolsSchema(entResult.error) || isMissingToolsSchema(orderResult.error)) return emptyState(tenantId);
    if (entResult.error) throw toBackendError(entResult.error, 'Falha ao carregar as ferramentas da loja.');
    if (orderResult.error) throw toBackendError(orderResult.error, 'Falha ao carregar a ordem do menu.');
    const entitlements = new Map<ToolKey, ToolEntitlement>();
    for (const row of entResult.data || []) {
      if (!isToolKey(row.tool_key) || !STATUSES.has(row.status)) continue;
      entitlements.set(row.tool_key, {
        status: row.status as EntitlementStatus,
        priceCentsSnapshot: typeof row.price_cents_snapshot === 'number' ? row.price_cents_snapshot : null,
        acquiredAt: row.acquired_at ?? null,
        trialEndsAt: row.trial_ends_at ?? null,
        canceledAt: row.canceled_at ?? null,
        source: String(row.source || ''),
      });
    }
    const order = sanitizeToolOrder(orderResult.data?.items);
    return { available: true, entitlements, order, orderSource: order ? 'server' : 'none' };
  },

  /**
   * Interruptor único (Habilitar). Lança BackendError('TOOLS_UNAVAILABLE') quando a RPC nova
   * ainda não existe neste ambiente — quem chama usa o caminho antigo.
   */
  async setActivation(tenantId: string, tool: ToolKey, enabled: boolean): Promise<ActivationResult> {
    requireBackend('ferramentas da loja');
    const { data, error } = await supabase.rpc('set_store_tool_activation', { p_tenant: tenantId, p_tool: tool, p_enabled: enabled });
    if (error) {
      if (isMissingToolsSchema(error)) throw new BackendError('TOOLS_UNAVAILABLE', 'A loja de ferramentas ainda não foi atualizada neste ambiente.');
      throw toBackendError(error, 'Falha ao atualizar a ferramenta.');
    }
    const also = data && typeof data === 'object' && Array.isArray((data as { alsoEnabled?: unknown }).alsoEnabled)
      ? ((data as { alsoEnabled: unknown[] }).alsoEnabled).filter(isToolKey)
      : [];
    return { alsoEnabled: also };
  },

  /** Grava a ordem de Minhas ferramentas para a loja toda. Sem a migração, guarda neste navegador. */
  async saveOrder(tenantId: string, items: readonly string[]): Promise<'server' | 'local'> {
    const clean = sanitizeToolOrder([...items]) || [];
    if (!isSupabaseConfigured || !isValidUuid(tenantId)) { writeLocalOrder(tenantId, clean); return 'local'; }
    const { error } = await supabase.rpc('set_store_tool_menu_order', { p_tenant: tenantId, p_items: clean });
    if (error) {
      if (isMissingToolsSchema(error)) { writeLocalOrder(tenantId, clean); return 'local'; }
      throw toBackendError(error, 'Não foi possível salvar a ordem das ferramentas.');
    }
    return 'server';
  },
};
