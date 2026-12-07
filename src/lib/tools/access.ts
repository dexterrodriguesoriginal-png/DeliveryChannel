import type { RoleId } from '../../types';
import { isModuleEnabled, type ModuleKey } from '../modules';
import { canAccessEstTab } from '../navPermissions';
import type { StoreTools } from '../teamAccess';
import { getTool, type ToolKey } from './catalog';

/**
 * Fonte ÚNICA de decisão de acesso às ferramentas da loja. Menu, rotas, Dashboard e Loja de ferramentas
 * perguntam aqui — nunca direto a tenant_modules ou store_tools.
 *
 * Três dimensões separadas:
 *  - direito comercial (entitlement): a loja tem direito de usar? (store_tool_entitlements)
 *  - ativação do dono: o interruptor Habilitar está ligado? (tenant_modules / store_tools)
 *  - permissão do funcionário: este papel pode abrir a tela? (navPermissions / has_store_permission)
 */

/** Fase de construção: nenhuma ferramenta é bloqueada por pagamento; "adquirida" = ligada. */
export const BUILD_PHASE_ALL_TOOLS_FREE = true;

export type EntitlementStatus = 'trial' | 'active' | 'canceled';

export interface ToolEntitlement {
  status: EntitlementStatus;
  priceCentsSnapshot: number | null;
  acquiredAt: string | null;
  trialEndsAt: string | null;
  canceledAt: string | null;
  source: string;
}

export interface ToolAccessContext {
  role: RoleId | null | undefined;
  permissions?: readonly string[] | null;
  /** Ferramentas (tenant_modules) ligadas; null = dados indisponíveis (comportamento legado). */
  modules: ReadonlySet<ModuleKey> | null;
  /** store_tools (Garçom/Cozinha): a mesma fonte que protege papéis e telas no servidor. */
  storeTools: StoreTools;
  /** Direitos por ferramenta; null = tabela ainda não existe neste ambiente. */
  entitlements?: ReadonlyMap<ToolKey, ToolEntitlement> | null;
  /** Momento de referência para teste de trial vencido. */
  now?: Date;
}

export type ToolStatus = 'active' | 'available' | 'soon';

export interface ToolAccessDecision {
  key: ToolKey;
  /** A ferramenta existe e pode ser ligada (não é "Em breve"). */
  available: boolean;
  /** Direito comercial. Na fase de construção, sempre verdadeiro para ferramentas prontas. */
  entitled: boolean;
  entitlement: EntitlementStatus | 'none';
  /** Interruptor do dono (e dependências, ex.: Garçom exige Mesas). */
  activated: boolean;
  /** "Adquirida": nesta fase, o mesmo que ligada. */
  acquired: boolean;
  /** Pode ser usada agora pela loja (antes da permissão de cada funcionário). */
  usable: boolean;
  status: ToolStatus;
}

function rawActivation(key: ToolKey, ctx: ToolAccessContext): boolean {
  const tool = getTool(key);
  if (tool.availability !== 'ready') return false;
  switch (tool.activation.kind) {
    case 'module': return isModuleEnabled(ctx.modules, tool.activation.module);
    case 'storeTool': return ctx.storeTools?.[tool.activation.tool] === true;
    default: return false;
  }
}

export function isToolActivated(key: ToolKey, ctx: ToolAccessContext): boolean {
  if (!rawActivation(key, ctx)) return false;
  return (getTool(key).requires || []).every(dep => isToolActivated(dep, ctx));
}

export function toolEntitlementStatus(key: ToolKey, ctx: ToolAccessContext): EntitlementStatus | 'none' {
  return ctx.entitlements?.get(key)?.status ?? 'none';
}

export function isToolEntitled(key: ToolKey, ctx: ToolAccessContext): boolean {
  const tool = getTool(key);
  if (tool.availability !== 'ready') return false;
  if (BUILD_PHASE_ALL_TOOLS_FREE) return true;
  const entitlement = ctx.entitlements?.get(key);
  if (!entitlement || entitlement.status === 'canceled') return false;
  if (entitlement.status === 'trial' && entitlement.trialEndsAt) {
    return new Date(entitlement.trialEndsAt).getTime() > (ctx.now ?? new Date()).getTime();
  }
  return true;
}

export function decideToolAccess(key: ToolKey, ctx: ToolAccessContext): ToolAccessDecision {
  const available = getTool(key).availability === 'ready';
  const entitled = isToolEntitled(key, ctx);
  const activated = available && isToolActivated(key, ctx);
  const usable = available && entitled && activated;
  return {
    key,
    available,
    entitled,
    entitlement: toolEntitlementStatus(key, ctx),
    activated,
    acquired: BUILD_PHASE_ALL_TOOLS_FREE ? activated : entitled && toolEntitlementStatus(key, ctx) !== 'none',
    usable,
    status: !available ? 'soon' : usable ? 'active' : 'available',
  };
}

/** Só o dono liga e desliga; o gerente vê a loja em modo leitura. */
export function canToggleTools(role: RoleId | null | undefined): boolean {
  return role === 'OWNER';
}

/** Dono e gerente organizam a ordem de Minhas ferramentas (vale para a loja toda). */
export function canReorderTools(role: RoleId | null | undefined): boolean {
  return role === 'OWNER' || role === 'MANAGER';
}

export function canOpenToolStore(role: RoleId | null | undefined): boolean {
  return role === 'OWNER' || role === 'MANAGER';
}

/** Telas do painel que pertencem a uma ferramenta. */
export const TAB_TOOLS: Readonly<Record<string, ToolKey>> = {
  'est-kitchen': 'kds',
  'est-drivers': 'delivery',
  'est-salon': 'dine_in',
  'est-mesas-qr': 'dine_in',
};

export function tabTool(tab: string): ToolKey | undefined {
  return TAB_TOOLS[tab];
}

/** A ferramenta da tela (se houver) está utilizável nesta loja. */
export function isTabToolUsable(tab: string, ctx: ToolAccessContext): boolean {
  const key = tabTool(tab);
  return !key || decideToolAccess(key, ctx).usable;
}

/** Decisão completa de uma tela do painel: permissão do papel + ferramenta. */
export function canUseTab(tab: string, ctx: ToolAccessContext): boolean {
  if (ctx.role === 'CEO' || ctx.role === 'SUPER_ADMIN') return canAccessEstTab(ctx.role, tab, ctx.permissions);
  return canAccessEstTab(ctx.role, tab, ctx.permissions) && isTabToolUsable(tab, ctx);
}

// ---------------------------------------------------------------------------
// Minhas ferramentas (menu)
// ---------------------------------------------------------------------------

export type ToolNavTarget = { kind: 'tab'; tab: string; sub?: string } | { kind: 'path'; path: string };

export interface ToolNavItem {
  /** Id estável gravado na ordem da loja. */
  id: string;
  tool: ToolKey;
  label: string;
  icon: string;
  target: ToolNavTarget;
  /** Papéis que veem um atalho de caminho (telas do painel usam a permissão da tela). */
  roles?: readonly RoleId[];
  /** Salão só aparece com mesa cadastrada (ou para o garçom), como antes. */
  needsDiningTables?: boolean;
}

export const TOOL_NAV_ITEMS: readonly ToolNavItem[] = [
  { id: 'pdv', tool: 'pos', label: 'PDV / Caixa', icon: 'CreditCard', target: { kind: 'tab', tab: 'est-orders', sub: 'pdv' } },
  { id: 'salon', tool: 'dine_in', label: 'Salão', icon: 'Utensils', target: { kind: 'tab', tab: 'est-salon' }, needsDiningTables: true },
  { id: 'mesas-qr', tool: 'dine_in', label: 'Mesas e QR Code', icon: 'QrCode', target: { kind: 'tab', tab: 'est-mesas-qr' } },
  { id: 'garcom', tool: 'waiter', label: 'App do Garçom', icon: 'ConciergeBell', target: { kind: 'path', path: '/garcom' }, roles: ['OWNER', 'MANAGER'] },
  { id: 'kitchen', tool: 'kds', label: 'Cozinha (KDS)', icon: 'ChefHat', target: { kind: 'tab', tab: 'est-kitchen' } },
  { id: 'drivers', tool: 'delivery', label: 'Frota & Entregadores', icon: 'Bike', target: { kind: 'tab', tab: 'est-drivers' } },
  { id: 'totem', tool: 'totem', label: 'Totem', icon: 'MonitorSmartphone', target: { kind: 'tab', tab: 'est-theme', sub: 'totem' } },
];

export const TOOL_NAV_IDS: ReadonlySet<string> = new Set(TOOL_NAV_ITEMS.map(item => item.id));

/** Telas que sobem para Minhas ferramentas e por isso não se repetem nos grupos de gestão. */
export const TOOL_NAV_TABS: ReadonlySet<string> = new Set(
  TOOL_NAV_ITEMS.flatMap(item => (item.target.kind === 'tab' && !item.target.sub ? [item.target.tab] : [])),
);

export function visibleToolNavItems(ctx: ToolAccessContext, opts: { hasDiningTables?: boolean } = {}): ToolNavItem[] {
  return TOOL_NAV_ITEMS.filter(item => {
    if (!decideToolAccess(item.tool, ctx).usable) return false;
    if (item.needsDiningTables && !opts.hasDiningTables && ctx.role !== 'WAITER') return false;
    if (item.target.kind === 'path') return !!ctx.role && (item.roles || []).includes(ctx.role);
    return canAccessEstTab(ctx.role, item.target.tab, ctx.permissions);
  });
}

/** Aplica a ordem salva da loja; itens novos entram no fim, na ordem padrão. Ids desconhecidos são ignorados. */
export function orderToolNavItems<T extends { id: string }>(items: readonly T[], saved: readonly string[] | null | undefined): T[] {
  if (!saved?.length) return [...items];
  const rank = new Map(saved.map((id, index) => [id, index]));
  return items
    .map((item, index) => ({ item, index }))
    .sort((a, b) => {
      const ra = rank.has(a.item.id) ? rank.get(a.item.id)! : saved.length + a.index;
      const rb = rank.has(b.item.id) ? rank.get(b.item.id)! : saved.length + b.index;
      return ra - rb;
    })
    .map(({ item }) => item);
}

/** Move um item uma posição (delta -1 = sobe, +1 = desce). Devolve a mesma lista se não der para mover. */
export function moveToolNavId(ids: readonly string[], id: string, delta: -1 | 1): string[] {
  const from = ids.indexOf(id);
  const to = from + delta;
  if (from < 0 || to < 0 || to >= ids.length) return [...ids];
  const next = [...ids];
  [next[from], next[to]] = [next[to], next[from]];
  return next;
}

/** Arrastar e soltar: coloca `fromId` na posição de `toId`. */
export function reorderToolNavIds(ids: readonly string[], fromId: string, toId: string): string[] {
  const from = ids.indexOf(fromId);
  const to = ids.indexOf(toId);
  if (from < 0 || to < 0 || from === to) return [...ids];
  const next = [...ids];
  const [moved] = next.splice(from, 1);
  next.splice(to, 0, moved);
  return next;
}

/**
 * Ordem a gravar: a ordem visível nova seguida dos ids salvos que hoje não aparecem
 * (ferramenta desligada ou sem permissão), para não perder a posição deles.
 */
export function mergeToolNavOrder(visibleIds: readonly string[], saved: readonly string[] | null | undefined): string[] {
  const seen = new Set(visibleIds);
  return [...visibleIds, ...(saved || []).filter(id => !seen.has(id) && TOOL_NAV_IDS.has(id))];
}
