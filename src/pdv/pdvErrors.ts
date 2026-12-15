/**
 * PDV v2 (E4/E5): as RPCs do PDV levantam erros no formato `CODIGO: frase em português para o usuário`.
 * Aqui separamos o código (para decidir o fluxo) da frase (para mostrar). Código desconhecido → mensagem genérica,
 * nunca detalhe técnico do banco.
 */
export const PDV_KNOWN_CODES = [
  'PDV_V2_ACTIVE', 'PDV_V2_NOT_RELEASED', 'PDV_NOT_READY',
  'RETURN_NOT_ALLOWED', 'RETURN_EXCEEDS_SOLD', 'RETURN_WINDOW_EXPIRED', 'RETURN_LOT_REQUIRED', 'REFUND_EXCEEDS_CASH', 'REFUND_EXCEEDS_PAID',
  'PIX_SPLIT_UNSUPPORTED', 'PIX_ALREADY_PAID', 'PIX_PENDING',
  'ALREADY_RECONCILED', 'CASH_SESSION_OPEN', 'CASH_SESSION_LOCKED', 'NOTE_REQUIRED',
  'APPROVAL_REQUIRED', 'APPROVAL_INVALID', 'CASH_SESSION_CLOSED', 'WITHDRAWAL_EXCEEDS_CASH', 'INVALID_REASON', 'INVALID_AMOUNT', 'INVALID_COUNT',
  'LIMIT_REACHED', 'NO_DRAFT', 'VERSION_CONFLICT',
  'FORBIDDEN', 'PDV_V2_DISABLED', 'INVALID_INPUT', 'NOT_FOUND', 'REGISTER_NUMBER_TAKEN', 'RATE_LIMITED', 'TOO_MANY_CODES',
  'PAIRING_CODE_INVALID', 'DEVICE_NOT_PAIRED', 'UNAUTHENTICATED', 'REGISTER_MISMATCH', 'REGISTER_REQUIRED',
  'CASH_SESSION_ALREADY_OPEN', 'REGISTER_BUSY', 'CASH_MOVEMENT_IMMUTABLE',
  'AUTH_REQUIRED', 'POS_FORBIDDEN', 'CASH_SESSION_REQUIRED', 'INVALID_KEY', 'IDEMPOTENCY_CONFLICT',
  'INVALID_NOTE', 'INVALID_COST', 'CUSTOMER_NOT_FOUND', 'INVALID_ITEMS', 'INVALID_ITEM', 'INVALID_QUANTITY', 'INVALID_CUSTOM',
  'PRICE_OVERRIDE_REQUIRED', 'DISCOUNT_FORBIDDEN', 'OUT_OF_STOCK', 'PRODUCT_NOT_FOUND', 'PRODUCT_UNAVAILABLE',
  'INVALID_PAYMENT', 'INVALID_PAYMENTS', 'INVALID_RECEIVED', 'PAYMENT_TOTAL_MISMATCH',
  'COUPON_INVALID', 'COUPON_CUSTOMER_LIMIT', 'COUPON_EXHAUSTED', 'COUPON_EXPIRED', 'COUPON_FIRST_ORDER_ONLY',
  'COUPON_MIN_ORDER', 'COUPON_NOT_APPLICABLE_PROMO', 'COUPON_NOT_STARTED', 'COUPON_REQUIRES_IDENTIFIED_CUSTOMER',
  'ADICIONAIS_INVALIDOS', 'ADICIONAL_INDISPONIVEL', 'CAMPAIGN_ITEM_INVALID',
] as const;
export type PdvErrorCode = typeof PDV_KNOWN_CODES[number] | 'UNAVAILABLE' | 'NETWORK' | 'ERROR';

const GENERIC = 'Não foi possível concluir a ação. Tente novamente em instantes.';

export class PdvError extends Error {
  constructor(message: string, readonly code: PdvErrorCode) { super(message); this.name = 'PdvError'; }
}

const isMissing = (e: { code?: string; message?: string }) =>
  ['PGRST202', 'PGRST205', '42P01', '42883'].includes(e.code || '') || /could not find the (table|function)|schema cache/i.test(e.message || '');

/** Converte o erro do supabase-js (ou um jsonb `{ok:false, code, message}`) num PdvError com frase amigável. */
export function toPdvError(error: unknown): PdvError {
  if (error instanceof PdvError) return error;
  const e = (error ?? {}) as { code?: string; message?: string; name?: string; ok?: boolean };
  if (e.ok === false && typeof e.code === 'string') {
    const known = (PDV_KNOWN_CODES as readonly string[]).includes(e.code);
    return new PdvError(known && e.message ? String(e.message) : GENERIC, (known ? e.code : 'ERROR') as PdvErrorCode);
  }
  const messages = {
    PDV_V2_ACTIVE: 'Abra o PDV novo no aparelho pareado.',
    PDV_V2_NOT_RELEASED: 'O PDV novo ainda não foi liberado para sua loja.',
    PDV_NOT_READY: 'Confira os passos obrigatórios e o módulo PDV.',
    CASH_SESSION_OPEN: 'Feche os caixas abertos antes de voltar.',
    FORBIDDEN: 'Você não tem permissão para esta ação.',
  };
  const code = e.message?.trim();
  if (code && Object.hasOwn(messages, code)) return new PdvError(messages[code as keyof typeof messages], code as PdvErrorCode);
  if (isMissing(e)) return new PdvError('O PDV novo ainda não está disponível nesta loja.', 'UNAVAILABLE');
  if (e.name === 'TypeError' || /failed to fetch|network/i.test(e.message || '')) {
    return new PdvError('Sem conexão com o servidor. Verifique a internet e tente de novo.', 'NETWORK');
  }
  const m = /^([A-Z][A-Z0-9_]{2,40}):\s*(.+)$/s.exec(String(e.message || '').trim());
  if (m && (PDV_KNOWN_CODES as readonly string[]).includes(m[1])) return new PdvError(m[2].trim(), m[1] as PdvErrorCode);
  if (e.code === '42501') return new PdvError('Você não tem permissão para esta ação.', 'FORBIDDEN');
  return new PdvError(GENERIC, 'ERROR');
}

/** R$ 1.234,50 */
export const formatBRL = (value: number) =>
  new Intl.NumberFormat('pt-BR', { style: 'currency', currency: 'BRL' }).format(Number.isFinite(value) ? value : 0);

/** "150,5" / "150.50" / "R$ 1.234,56" → 150.5 / 150.5 / 1234.56; inválido → null. */
export function parseBRL(input: string): number | null {
  const raw = String(input ?? '').replace(/[R$\s]/g, '');
  if (!raw) return null;
  const normalized = raw.includes(',') ? raw.replace(/\./g, '').replace(',', '.') : raw;
  if (!/^\d{1,6}(\.\d{0,2})?$/.test(normalized)) return null;
  const n = Math.round(Number(normalized) * 100) / 100;
  return Number.isFinite(n) ? n : null;
}
