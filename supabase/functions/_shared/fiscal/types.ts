// Tipos compartilhados entre o painel (src/) e a Edge Function `fiscal-nfce`. Sem APIs de Deno/Node.
export type FiscalEnvironment = 'homologacao' | 'producao';
export type FiscalDocStatus = 'pending' | 'processing' | 'authorized' | 'rejected' | 'queued' | 'cancelled' | 'error';
/** 1 Simples Nacional · 2 Simples (excesso de sublimite) · 3 Regime Normal · 4 MEI (códigos da Focus NFe). */
export type RegimeTributario = 1 | 2 | 3 | 4;

export interface ProductFiscalData {
  ncm?: string | null;
  cest?: string | null;
  cfop?: string | null;
  /** CSOSN (3 dígitos, Simples/MEI) ou CST do ICMS (2 dígitos, Regime Normal). */
  icms_cst?: string | null;
  origem?: number | string | null;
  unidade?: string | null;
  aliquota_icms?: number | string | null;
  pis_cst?: string | null;
  aliquota_pis?: number | string | null;
  cofins_cst?: string | null;
  aliquota_cofins?: number | string | null;
  template_key?: string | null;
}

export interface FiscalSettingsRow {
  tenant_id: string;
  needs_invoice: 'yes' | 'no' | 'unsure' | null;
  business_kind: 'mei' | 'simples' | 'normal' | null;
  legal_notice_accepted_at: string | null;
  cnpj: string | null;
  razao_social: string | null;
  inscricao_estadual: string | null;
  uf: string;
  regime_tributario: RegimeTributario | null;
  certificate_in_focus: boolean;
  certificate_valid_until: string | null;
  sefaz_nfce_enabled: boolean;
  csc_in_focus: boolean;
  contingency_in_focus: boolean;
  focus_homolog_connected_at: string | null;
  focus_homolog_hint: string | null;
  focus_prod_connected_at: string | null;
  focus_prod_hint: string | null;
  test_invoice_ok_at: string | null;
  environment: FiscalEnvironment;
  live_enabled: boolean;
  live_enabled_at: string | null;
  ask_cpf: 'always' | 'on_request';
  auto_emit: boolean;
  current_step: number;
  updated_at?: string;
}

export interface FiscalDocument {
  id: string;
  tenant_id: string;
  order_id: string | null;
  kind: 'sale' | 'test';
  environment: FiscalEnvironment;
  ref: string;
  status: FiscalDocStatus;
  cpf?: string | null;
  total?: number | null;
  contingency: boolean;
  contingency_settled?: boolean | null;
  status_sefaz?: string | null;
  mensagem_sefaz?: string | null;
  friendly_message?: string | null;
  chave?: string | null;
  numero?: string | null;
  serie?: string | null;
  xml_url?: string | null;
  danfe_url?: string | null;
  qrcode_url?: string | null;
  consulta_url?: string | null;
  cancel_xml_url?: string | null;
  cancel_reason?: string | null;
  attempts: number;
  next_attempt_at?: string | null;
  last_error_code?: string | null;
  authorized_at?: string | null;
  cancelled_at?: string | null;
  created_at: string;
  updated_at?: string;
}
