import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { supabase, supabasePublicKey, supabaseUrl } from '../../lib/supabase';
import { protectedFetch } from '../../lib/turnstile';
import { PdvError, toPdvError } from '../pdvErrors';

/**
 * PDV v2 — aparelho (E4/E5). O aparelho guarda só o token dele (64 hex, mostrado uma vez no pareamento) e a sessão
 * do operador num cliente Supabase PRÓPRIO (`storageKey` separado): não mistura com o login do painel no mesmo navegador.
 */

export interface PairedDevice { token: string; deviceId: string; tenantId: string; slug: string; storeName: string; kind: 'POS' | 'CUSTOMER_DISPLAY' }
export interface DeviceRegister { id: string; number: number; name: string; scaleEnabled?: boolean; customerDisplayEnabled?: boolean }
export interface DeviceContext {
  deviceId: string; kind: 'POS' | 'CUSTOMER_DISPLAY'; deviceName: string; tenantId: string; storeName: string; slug: string;
  logoUrl: string | null; register: DeviceRegister | null;
}
export interface CashSession {
  id: string; status: 'OPEN' | 'CLOSED' | 'RECONCILED'; register: { id: string; number: number; name: string };
  operatorName: string; openingFloat: number; openedAt: string; movements: number;
}
export interface MySession {
  session: CashSession | null; canOpen: boolean; registerBusyBy: string | null;
  registers: Array<{ id: string; number: number; name: string; busy: boolean }> | null;
}
export interface Operator { ownerEmail?: string; userId: string; name: string }

export interface PdvDeviceApi {
  loadPaired(): PairedDevice | null;
  forget(): void;
  redeem(code: string, deviceName?: string): Promise<PairedDevice>;
  context(token: string): Promise<DeviceContext>;
  username(tenant: string, userId: string): Promise<string>;
  verifyPin(tenant: string, username: string, pin: string): Promise<{ ok: boolean; user_id?: string; reason?: string }>;
  canSell(tenant: string): Promise<boolean>;
  watchOwner?(lock: () => void): () => void;
  lockOwner?(): void;
  soloOwner?(tenant: string): Promise<Operator | null>;
  loginOwner?(tenant: string, email: string, password: string): Promise<Operator>;
  currentOperator(): Promise<Operator | null>;
  login(slug: string, username: string, password: string): Promise<Operator>;
  logout(): Promise<void>;
  mySession(token: string): Promise<MySession>;
  openSession(token: string, openingFloat: number, registerId: string | null): Promise<CashSession>;
}

const STORE_KEY = 'dc:pdv:device';
// The owner session stays in the panel client. Never copy its refresh token into operator storage.
let panelOwner: string | undefined;
const ownerSession = (user: { id: string; last_sign_in_at?: string }) => user.id + ':' + user.last_sign_in_at;
const ownerLock = 'dc-pdv-owner-locked';
let client: SupabaseClient | null = null;
/** Criado sob demanda: importar este módulo não abre conexão nem lê storage. */
export function pdvClient(): SupabaseClient {
  if (panelOwner) return supabase;
  client ??= createClient(supabaseUrl || 'https://placeholder.supabase.co', supabasePublicKey || 'placeholder-key', {
    auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: false, storageKey: 'dc-pdv-operator' },
    global: { fetch: protectedFetch },
  });
  return client;
}

export const mapCashSession = (s: any): CashSession => ({
  id: String(s.id), status: s.status, register: { id: String(s.register?.id), number: Number(s.register?.number), name: String(s.register?.name ?? '') },
  operatorName: String(s.operator_name ?? 'Operador'), openingFloat: Number(s.opening_float ?? 0), openedAt: String(s.opened_at), movements: Number(s.movements ?? 0),
});
export const mapContext = (c: any): DeviceContext => ({
  deviceId: String(c.device_id), kind: c.kind === 'CUSTOMER_DISPLAY' ? 'CUSTOMER_DISPLAY' : 'POS', deviceName: String(c.device_name ?? ''),
  tenantId: String(c.tenant_id), storeName: String(c.store_name ?? ''), slug: String(c.slug ?? ''), logoUrl: c.logo_url ?? null,
  register: c.register ? { id: String(c.register.id), number: Number(c.register.number), name: String(c.register.name ?? ''),
    scaleEnabled: c.register.scale_enabled === true, customerDisplayEnabled: c.register.customer_display_enabled === true } : null,
});

async function rpc<T = any>(fn: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await pdvClient().rpc(fn, args);
  if (error) throw toPdvError(error);
  return data as T;
}

/** Só letras/números sem ambíguos, em maiúsculas (o banco aceita hífen e minúsculas também). */
export const normalizePairingInput = (raw: string) => raw.toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 8);

export const pdvDeviceApi: PdvDeviceApi = {
  loadPaired() {
    try {
      const v = JSON.parse(localStorage.getItem(STORE_KEY) || 'null');
      return v && /^[0-9a-f]{64}$/.test(v.token) ? v as PairedDevice : null;
    } catch { return null; }
  },
  forget() {
    panelOwner = undefined;
    try { localStorage.removeItem(STORE_KEY); } catch { /* ignore */ }
    void pdvClient().auth.signOut({ scope: 'local' }).catch(() => undefined);
  },
  async redeem(code, deviceName) {
    const r = await rpc<any>('pdv_redeem_pairing_code', { p_code: normalizePairingInput(code), p_device_name: deviceName?.trim() || null, p_user_agent: navigator.userAgent.slice(0, 200) });
    if (!r?.ok) throw toPdvError(r ?? {});
    const paired: PairedDevice = { token: r.device_token, deviceId: r.device_id, tenantId: r.tenant_id, slug: r.slug, storeName: r.store_name, kind: r.kind };
    localStorage.setItem(STORE_KEY, JSON.stringify(paired));
    return paired;
  },
  async context(token) { return mapContext(await rpc('pdv_device_context', { p_token: token })); },
  async username(tenant, userId) {
    const { data, error } = await pdvClient().from('staff_profiles').select('username')
      .eq('tenant_id', tenant).eq('user_id', userId).eq('active', true).single();
    if (error) throw toPdvError(error);
    return data.username;
  },
  verifyPin: (tenant, username, pin) => rpc('staff_verify_pin', { p_tenant: tenant, p_username: username, p_pin: pin }),
  canSell: tenant => rpc<boolean>('has_store_permission', { p_tenant: tenant, p_perm: 'pdv_sell' }),
  watchOwner(lock) {
    const { data } = supabase.auth.onAuthStateChange((_, session) => {
      if (panelOwner && (!session || ownerSession(session.user) !== panelOwner)) {
        panelOwner = undefined;
        lock();
      }
    });
    return () => data.subscription.unsubscribe();
  },
  lockOwner() { if (panelOwner) localStorage.setItem(ownerLock, panelOwner); },
  async soloOwner(tenant) {
    const { data: { session } } = await supabase.auth.getSession();
    if (!session?.user.email || localStorage.getItem(ownerLock) === ownerSession(session.user)) return null;
    const { data, error } = await supabase.rpc('pdv_mobile_settings', { p_tenant: tenant });
    if (error || data?.role !== 'OWNER' || data.mode !== 'SOLO') return null;
    panelOwner = ownerSession(session.user);
    return { userId: session.user.id, ownerEmail: session.user.email, name: session.user.user_metadata?.name || 'Dono' };
  },
  async loginOwner(tenant, email, password) {
    panelOwner = undefined;
    const auth = pdvClient().auth;
    const { data, error } = await auth.signInWithPassword({ email, password });
    if (error || !data.user) throw new Error('Confira e-mail e senha.');
    const result = await pdvClient().rpc('pdv_mobile_settings', { p_tenant: tenant });
    if (result.data?.role !== 'OWNER') {
      await auth.signOut({scope:'local'});
      throw new Error('Use a conta do dono desta loja.');
    }
    localStorage.setItem('dc-pdv-owner-id', data.user.id);
    return { userId: data.user.id, ownerEmail: email, name: data.user.user_metadata?.name || 'Dono' };
  },
  async currentOperator() {
    const { data } = await pdvClient().auth.getSession();
    const u = data.session?.user;
    return u ? { userId: u.id, ownerEmail: panelOwner || localStorage.getItem('dc-pdv-owner-id') === u.id ? u.email : undefined, name: String(u.user_metadata?.name || 'Operador') } : null;
  },
  async login(slug, username, password) {
    panelOwner = undefined;
    const { data, error } = await pdvClient().functions.invoke('staff-login', { body: { slug, username, password } });
    let body: any = data;
    if (error) {
      try { body = await (error as any)?.context?.json?.(); } catch { body = null; }
      if (!body) throw new PdvError('Sem conexão com o servidor. Verifique a internet e tente de novo.', 'NETWORK');
    }
    if (!body?.ok || !body.session) {
      throw new PdvError(body?.code === 'RATE_LIMITED' ? 'Muitas tentativas. Aguarde um minuto e tente de novo.' : 'Usuário ou senha incorretos.',
        body?.code === 'RATE_LIMITED' ? 'RATE_LIMITED' : 'UNAUTHENTICATED');
    }
    const { data: s, error: se } = await pdvClient().auth.setSession(body.session);
    if (se || !s.session) throw new PdvError('Não foi possível entrar. Tente de novo.', 'ERROR');
    return { userId: s.session.user.id, name: String(s.session.user.user_metadata?.name || username) };
  },
  async logout() {
    const { data } = await supabase.auth.getSession();
    if (data.session) localStorage.setItem(ownerLock, ownerSession(data.session.user));
    localStorage.removeItem('dc-pdv-owner-id');
    if (panelOwner) { panelOwner = undefined; return; }
    const { error } = await pdvClient().auth.signOut({ scope: 'local' }); if (error) throw error; },
  async mySession(token) {
    const r = await rpc<any>('pdv_my_cash_session', { p_device_token: token });
    return {
      session: r?.session ? mapCashSession(r.session) : null, canOpen: r?.can_open === true, registerBusyBy: r?.register_busy_by ?? null,
      registers: Array.isArray(r?.registers) ? r.registers.map((x: any) => ({ id: String(x.id), number: Number(x.number), name: String(x.name), busy: x.busy === true })) : null,
    };
  },
  async openSession(token, openingFloat, registerId) {
    return mapCashSession(await rpc('pdv_open_cash_session', { p_device_token: token, p_opening_float: openingFloat, p_register: registerId }));
  },
};
