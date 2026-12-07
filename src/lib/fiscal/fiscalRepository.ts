// Acesso do painel à ferramenta Nota fiscal (NFC-e).
// Tudo que envolve token da Focus ou emissão passa pela Edge Function `fiscal-nfce`; o navegador nunca vê o token salvo.
// Se o backend fiscal não existir no ambiente (migration não aplicada), as leituras devolvem "indisponível" em vez de quebrar a tela.
import { supabase } from '../supabase';
import type { FiscalDocument, FiscalEnvironment, FiscalSettingsRow, ProductFiscalData } from '../../../supabase/functions/_shared/fiscal/types';
import type { NcmTable } from '../../../supabase/functions/_shared/fiscal/ncm';

export type PublicFiscalDocument = Omit<FiscalDocument, 'cpf'> & { cpf_masked?: string | null };
export interface FiscalPosState { module_enabled: boolean; live: boolean; environment: FiscalEnvironment; ask_cpf: 'always' | 'on_request'; auto_emit: boolean; queued: number }
export interface AccountantInvite { id: string; email: string; name: string | null; status: 'pending' | 'revoked'; created_at: string }
export interface CategoryFiscalDefault { category_id: string; template_key: string | null; values: ProductFiscalData }
export type ProductFiscalRow = ProductFiscalData & { product_id: string };
export type FiscalSettingsPatch = Partial<Omit<FiscalSettingsRow, 'tenant_id' | 'legal_notice_accepted_at' | 'focus_homolog_connected_at' | 'focus_homolog_hint' | 'focus_prod_connected_at' | 'focus_prod_hint' | 'test_invoice_ok_at' | 'live_enabled_at'>> & { accept_legal_notice?: boolean };

export class FiscalError extends Error {
  constructor(message: string, public code = 'ERROR') { super(message); this.name = 'FiscalError'; }
}

const MISSING_BACKEND = /PGRST20[0-5]|42P01|42883|does not exist|Could not find the (table|function)/i;
export const isMissingBackend = (e: unknown) => MISSING_BACKEND.test(`${(e as any)?.code ?? ''} ${(e as any)?.message ?? ''}`);

const RPC_MESSAGES: Record<string, string> = {
  FISCAL_FORBIDDEN: 'Só o dono da loja pode mudar esta configuração.',
  FISCAL_LEGAL_NOTICE_REQUIRED: 'Leia e aceite o aviso de responsabilidade para continuar.',
  FISCAL_TEST_REQUIRED: 'Emita uma nota de teste com sucesso antes de ligar a nota no caixa.',
  FISCAL_PROD_TOKEN_REQUIRED: 'Conecte o token de PRODUÇÃO da Focus NFe antes de emitir notas de verdade.',
  FISCAL_PRODUCT_NOT_FOUND: 'Um dos produtos não foi encontrado. Atualize a página.',
  FISCAL_INVALID_INPUT: 'Algum dado está em formato inválido. Confira e tente de novo.',
};
function rpcError(error: any): FiscalError {
  const raw = String(error?.message ?? '');
  const key = Object.keys(RPC_MESSAGES).find(k => raw.includes(k));
  if (key) return new FiscalError(RPC_MESSAGES[key], key);
  if (isMissingBackend(error)) return new FiscalError('A nota fiscal ainda não está disponível neste ambiente.', 'UNAVAILABLE');
  return new FiscalError('Não foi possível salvar agora. Tente de novo em instantes.', 'ERROR');
}

async function invokeError(error: any): Promise<FiscalError> {
  try {
    const response = error?.context;
    const body = await (typeof response?.clone === 'function' ? response.clone() : response)?.json?.();
    if (body?.ok === false && typeof body.message === 'string') return new FiscalError(body.message, String(body.code || 'ERROR'));
  } catch { /* corpo ilegível */ }
  if (error?.name === 'FunctionsFetchError') return new FiscalError('Sem conexão com o servidor. A venda está salva; tente de novo em instantes.', 'NETWORK');
  if (error?.name === 'FunctionsHttpError' && Number(error?.context?.status) === 404) return new FiscalError('A nota fiscal ainda não está disponível neste ambiente.', 'UNAVAILABLE');
  return new FiscalError('Não foi possível falar com o emissor agora. Tente de novo em instantes.', 'ERROR');
}

async function call<T = any>(body: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.functions.invoke('fiscal-nfce', { body });
  if (error) throw await invokeError(error);
  if (!(data as any)?.ok) throw new FiscalError((data as any)?.message || 'Não foi possível concluir.', (data as any)?.code || 'ERROR');
  return data as T;
}

async function rpc<T>(fn: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.rpc(fn, args);
  if (error) throw rpcError(error);
  return data as T;
}

let ncmCache: Promise<NcmTable | null> | null = null;

export const fiscalRepository = {
  /** null = backend fiscal ausente neste ambiente. Linha vazia = loja ainda não começou. */
  async getSettings(tenantId: string): Promise<FiscalSettingsRow | null | 'unavailable'> {
    const { data, error } = await supabase.from('tenant_fiscal_settings').select('*').eq('tenant_id', tenantId).maybeSingle();
    if (error) { if (isMissingBackend(error)) return 'unavailable'; throw rpcError(error); }
    return (data as FiscalSettingsRow) ?? null;
  },
  saveSettings: (tenantId: string, patch: FiscalSettingsPatch) => rpc<FiscalSettingsRow>('save_fiscal_settings', { p_tenant: tenantId, p_patch: patch }),

  saveToken: (tenantId: string, environment: FiscalEnvironment, token: string) =>
    call<{ hint: string }>({ action: 'save_token', tenantId, environment, token }),
  removeToken: (tenantId: string, environment: FiscalEnvironment) => call({ action: 'remove_token', tenantId, environment }),
  testInvoice: (tenantId: string) => call<{ document: PublicFiscalDocument }>({ action: 'test_invoice', tenantId }).then(r => r.document),
  emit: (tenantId: string, orderId: string, cpf?: string | null) =>
    call<{ document: PublicFiscalDocument; reused?: boolean }>({ action: 'emit', tenantId, orderId, ...(cpf ? { cpf } : {}) }).then(r => r.document),
  status: (tenantId: string, documentId: string) => call<{ document: PublicFiscalDocument }>({ action: 'status', tenantId, documentId }).then(r => r.document),
  cancel: (tenantId: string, documentId: string, reason: string) =>
    call<{ document: PublicFiscalDocument }>({ action: 'cancel', tenantId, documentId, reason }).then(r => r.document),
  /** Reenvia notas da fila desta loja. Nunca lança: é chamada de oportunidade (abrir o caixa, voltar a conexão). */
  async retryQueue(tenantId: string): Promise<number> {
    try { return (await call<{ processed: number }>({ action: 'retry_queue', tenantId })).processed ?? 0; } catch { return 0; }
  },

  /** null = nota fiscal desligada/indisponível: o caixa segue sem a etapa de nota. */
  async posState(tenantId: string): Promise<FiscalPosState | null> {
    try {
      const { data, error } = await supabase.rpc('get_fiscal_pos_state', { p_tenant: tenantId });
      if (error || !data) return null;
      return data as FiscalPosState;
    } catch { return null; }
  },
  async documentForOrder(tenantId: string, orderId: string): Promise<PublicFiscalDocument | null> {
    const { data, error } = await supabase.from('order_fiscal_documents')
      .select('id,tenant_id,order_id,kind,environment,ref,status,total,contingency,status_sefaz,mensagem_sefaz,friendly_message,chave,numero,serie,xml_url,danfe_url,qrcode_url,consulta_url,cancel_xml_url,attempts,next_attempt_at,authorized_at,cancelled_at,created_at')
      .eq('tenant_id', tenantId).eq('order_id', orderId).order('created_at', { ascending: false }).limit(1).maybeSingle();
    if (error) return null;
    return data as PublicFiscalDocument | null;
  },
  async recentTests(tenantId: string): Promise<PublicFiscalDocument[]> {
    const { data, error } = await supabase.from('order_fiscal_documents').select('id,status,friendly_message,danfe_url,xml_url,qrcode_url,numero,serie,created_at,environment,kind,ref,attempts,contingency,tenant_id,order_id')
      .eq('tenant_id', tenantId).eq('kind', 'test').order('created_at', { ascending: false }).limit(3);
    return error ? [] : (data as PublicFiscalDocument[]);
  },

  async productFiscal(tenantId: string): Promise<Record<string, ProductFiscalRow>> {
    const { data, error } = await supabase.from('product_fiscal_data').select('product_id,ncm,cest,cfop,icms_cst,origem,unidade,aliquota_icms,pis_cst,aliquota_pis,cofins_cst,aliquota_cofins,template_key').eq('tenant_id', tenantId);
    if (error) throw rpcError(error);
    return Object.fromEntries(((data as ProductFiscalRow[]) || []).map(r => [r.product_id, r]));
  },
  async categoryDefaults(tenantId: string): Promise<Record<string, CategoryFiscalDefault>> {
    const { data, error } = await supabase.from('category_fiscal_defaults').select('category_id,template_key,values').eq('tenant_id', tenantId);
    if (error) throw rpcError(error);
    return Object.fromEntries(((data as CategoryFiscalDefault[]) || []).map(r => [r.category_id, r]));
  },
  saveProductFiscal: (tenantId: string, rows: ProductFiscalRow[]) => rpc<number>('save_product_fiscal', { p_tenant: tenantId, p_rows: rows }),
  applyTemplate: (tenantId: string, categoryId: string, templateKey: string, values: ProductFiscalData, overwrite = false) =>
    rpc<number>('apply_fiscal_template', { p_tenant: tenantId, p_category: categoryId, p_template_key: templateKey, p_values: values, p_overwrite: overwrite }),

  async invites(tenantId: string): Promise<AccountantInvite[]> {
    const { data, error } = await supabase.from('fiscal_accountant_invites').select('id,email,name,status,created_at').eq('tenant_id', tenantId).eq('status', 'pending').order('created_at', { ascending: false });
    return error ? [] : (data as AccountantInvite[]);
  },
  invite: (tenantId: string, email: string, name?: string) => rpc<string>('invite_fiscal_accountant', { p_tenant: tenantId, p_email: email, p_name: name || null }),
  revokeInvite: (tenantId: string, inviteId: string) => rpc<void>('revoke_fiscal_accountant', { p_tenant: tenantId, p_invite: inviteId }),

  /** Tabela NCM oficial (Siscomex), carregada só quando a pessoa busca. */
  loadNcmTable(): Promise<NcmTable | null> {
    if (!ncmCache) {
      ncmCache = fetch('/fiscal/ncm.json').then(r => (r.ok ? r.json() : null)).catch(() => null);
      ncmCache.then(t => { if (!t) ncmCache = null; });
    }
    return ncmCache;
  },
};
