import { supabase } from '../lib/supabase';
import { toPdvError } from '../pdv/pdvErrors';

/** PDV v2 — E4/E5 (migrations 20261208000200 e 20261208000300): caixas, aparelhos, pareamento e caixas abertos. */

export type ScaleProtocol = 'NONE' | 'TOLEDO_PRT' | 'FILIZOLA' | 'ELGIN_DP';
export type DeviceKind = 'POS' | 'CUSTOMER_DISPLAY';

export interface PdvRegister {
  id: string; number: number; name: string; active: boolean;
  scaleEnabled: boolean; scaleProtocol: ScaleProtocol; scaleBaud: number; customerDisplayEnabled: boolean;
  devices: number; createdAt: string | null;
}
export interface PdvDevice {
  id: string; kind: DeviceKind; name: string; registerId: string | null; registerName: string | null; registerNumber: number | null;
  createdAt: string | null; lastSeenAt: string | null; revokedAt: string | null;
}
export interface PdvCashSessionSummary {
  id: string; status: 'OPEN' | 'CLOSED' | 'RECONCILED'; register: { id: string; number: number; name: string };
  operatorName: string; openingFloat: number; openedAt: string; movements: number;
}
export interface SaveRegisterInput {
  tenantId: string; id?: string | null; number: number; name: string; active?: boolean;
  scaleEnabled?: boolean; scaleProtocol?: ScaleProtocol; scaleBaud?: number; customerDisplayEnabled?: boolean;
}
export interface PairingCode { code: string; expiresAt: string; kind: DeviceKind }

export const mapRegister = (r: any): PdvRegister => ({
  id: String(r.id), number: Number(r.number), name: String(r.name ?? ''), active: r.active !== false,
  scaleEnabled: r.scale_enabled === true, scaleProtocol: (r.scale_protocol ?? 'NONE') as ScaleProtocol, scaleBaud: Number(r.scale_baud ?? 9600),
  customerDisplayEnabled: r.customer_display_enabled === true, devices: Number(r.devices ?? 0), createdAt: r.created_at ?? null,
});
export const mapDevice = (d: any): PdvDevice => ({
  id: String(d.id), kind: d.kind === 'CUSTOMER_DISPLAY' ? 'CUSTOMER_DISPLAY' : 'POS', name: String(d.name ?? ''),
  registerId: d.register_id ?? null, registerName: d.register_name ?? null, registerNumber: d.register_number ?? null,
  createdAt: d.created_at ?? null, lastSeenAt: d.last_seen_at ?? null, revokedAt: d.revoked_at ?? null,
});
export const mapCashSession = (s: any): PdvCashSessionSummary => ({
  id: String(s.id), status: s.status, register: { id: String(s.register?.id), number: Number(s.register?.number), name: String(s.register?.name ?? '') },
  operatorName: String(s.operator_name ?? 'Operador'), openingFloat: Number(s.opening_float ?? 0), openedAt: String(s.opened_at),
  movements: Number(s.movements ?? 0),
});

async function rpc<T = any>(fn: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.rpc(fn, args);
  if (error) throw toPdvError(error);
  return data as T;
}

export interface PdvRegistersRepository {
  listRegisters(tenantId: string): Promise<PdvRegister[]>;
  saveRegister(input: SaveRegisterInput): Promise<string>;
  listDevices(tenantId: string): Promise<{ devices: PdvDevice[]; pendingCodes: number }>;
  createPairingCode(tenantId: string, kind: DeviceKind, registerId: string | null, deviceName?: string): Promise<PairingCode>;
  revokeDevice(deviceId: string): Promise<void>;
  setDeviceRegister(deviceId: string, registerId: string | null): Promise<void>;
  listOpenSessions(tenantId: string): Promise<PdvCashSessionSummary[]>;
}

export const pdvRegistersRepository: PdvRegistersRepository = {
  async listRegisters(tenantId) {
    const data = await rpc<any[]>('pdv_list_registers', { p_tenant: tenantId });
    return (Array.isArray(data) ? data : []).map(mapRegister);
  },
  async saveRegister(i) {
    return String(await rpc('pdv_save_register', {
      p_tenant: i.tenantId, p_id: i.id ?? null, p_number: i.number, p_name: i.name, p_active: i.active ?? true,
      p_scale_enabled: i.scaleEnabled ?? false, p_scale_protocol: i.scaleProtocol ?? 'NONE', p_scale_baud: i.scaleBaud ?? 9600,
      p_customer_display_enabled: i.customerDisplayEnabled ?? false,
    }));
  },
  async listDevices(tenantId) {
    const data = await rpc<any>('pdv_list_devices', { p_tenant: tenantId });
    return { devices: (Array.isArray(data?.devices) ? data.devices : []).map(mapDevice), pendingCodes: Number(data?.pending_codes ?? 0) };
  },
  async createPairingCode(tenantId, kind, registerId, deviceName) {
    const d = await rpc<any>('pdv_create_pairing_code', { p_tenant: tenantId, p_kind: kind, p_register: registerId, p_device_name: deviceName?.trim() || null });
    return { code: String(d.code), expiresAt: String(d.expires_at), kind: d.kind };
  },
  async revokeDevice(deviceId) { await rpc('pdv_revoke_device', { p_device: deviceId }); },
  async setDeviceRegister(deviceId, registerId) { await rpc('pdv_set_device_register', { p_device: deviceId, p_register: registerId }); },
  async listOpenSessions(tenantId) {
    const data = await rpc<any[]>('pdv_list_cash_sessions', { p_tenant: tenantId, p_status: 'OPEN', p_limit: 50 });
    return (Array.isArray(data) ? data : []).map(mapCashSession);
  },
};

/** "ABCDEFGH" → "ABCD-EFGH" para leitura. */
export const formatPairingCode = (code: string) => code.length === 8 ? `${code.slice(0, 4)}-${code.slice(4)}` : code;
