// Regras do passo a passo da nota fiscal (sem React, testável).
import type { FiscalSettingsRow, ProductFiscalData, RegimeTributario } from '../../../supabase/functions/_shared/fiscal/types';
import { isValidCnpj, onlyDigits, productFiscalIssues } from '../../../supabase/functions/_shared/fiscal/validation';

export const WIZARD_STEPS = [
  { n: 1, short: 'Sua loja precisa?', title: 'Sua loja precisa emitir nota fiscal?' },
  { n: 2, short: 'Certificado digital', title: 'Certificado digital A1' },
  { n: 3, short: 'Sefaz SP', title: 'Inscrição Estadual e NFC-e na Sefaz SP' },
  { n: 4, short: 'Conectar a Focus NFe', title: 'Conecte sua conta da Focus NFe' },
  { n: 5, short: 'Dados dos produtos', title: 'Dados fiscais dos produtos' },
  { n: 6, short: 'Nota de teste', title: 'Emita uma nota de teste' },
  { n: 7, short: 'Ligar no caixa', title: 'Ligar a nota fiscal no caixa' },
] as const;

export const BUSINESS_KIND_REGIME: Record<'mei' | 'simples' | 'normal', RegimeTributario> = { mei: 4, simples: 1, normal: 3 };

export interface ProductsReadiness { total: number; ready: number }

export function productsReadiness(products: Array<{ id: string; isActive?: boolean }>, fiscal: Record<string, ProductFiscalData>, regime: RegimeTributario | null | undefined): ProductsReadiness {
  const active = products.filter(p => p.isActive !== false);
  return { total: active.length, ready: active.filter(p => productFiscalIssues(fiscal[p.id], regime).length === 0).length };
}

/** Quais passos estão concluídos. */
export function stepDone(s: FiscalSettingsRow | null, readiness: ProductsReadiness, today = new Date()): Record<number, boolean> {
  const certOk = !!s?.certificate_valid_until && new Date(`${s.certificate_valid_until}T23:59:59-03:00`) >= today;
  return {
    1: !!s?.needs_invoice && s.needs_invoice !== 'unsure' && !!s.legal_notice_accepted_at && !!s.business_kind,
    2: certOk,
    3: isValidCnpj(s?.cnpj) && onlyDigits(s?.inscricao_estadual).length >= 8 && !!s?.razao_social && !!s?.sefaz_nfce_enabled,
    4: !!s?.focus_homolog_connected_at && !!s?.certificate_in_focus && !!s?.csc_in_focus,
    5: readiness.total > 0 && readiness.ready === readiness.total,
    6: !!s?.test_invoice_ok_at,
    7: !!s?.live_enabled,
  };
}

export function progressPercent(done: Record<number, boolean>): number {
  return Math.round((Object.values(done).filter(Boolean).length / WIZARD_STEPS.length) * 100);
}

/** Até onde a pessoa pode navegar: todos os passos até o primeiro não concluído (+ os já visitados). */
export function maxReachableStep(done: Record<number, boolean>, savedStep: number): number {
  let first: number = WIZARD_STEPS.length;
  for (const { n } of WIZARD_STEPS) if (!done[n]) { first = n; break; }
  return Math.max(first, Math.min(WIZARD_STEPS.length, savedStep || 1));
}

export type FiscalStatusTone = 'idle' | 'amber' | 'blue' | 'green' | 'slate';
export function overallStatus(s: FiscalSettingsRow | null): { label: string; tone: FiscalStatusTone } {
  if (!s || (!s.needs_invoice && !s.current_step)) return { label: 'Não configurada', tone: 'idle' };
  if (s.needs_invoice === 'no') return { label: 'Loja sem nota', tone: 'slate' };
  if (s.live_enabled && s.environment === 'producao') return { label: 'Ligada no caixa', tone: 'green' };
  if (s.live_enabled) return { label: 'Caixa em modo teste', tone: 'blue' };
  return { label: 'Em configuração', tone: 'amber' };
}

export const daysUntil = (date: string | null | undefined, today = new Date()) =>
  date ? Math.ceil((new Date(`${date}T23:59:59-03:00`).getTime() - today.getTime()) / 86_400_000) : null;
