/**
 * Identidade do funcionário (PDV v2 — E1): usuário único por loja + senha, sem e-mail real.
 * ATENÇÃO: este arquivo é espelhado em supabase/functions/_shared/staffIdentity.ts (Edge Functions rodam em Deno
 * e não importam de src/). Um teste garante que os dois são idênticos.
 */
export const STAFF_EMAIL_DOMAIN = 'staff.deliverychannel.local';
/** Igual à regra do banco (staff_profiles.username). */
export const STAFF_USERNAME_RE = /^[a-z0-9][a-z0-9._-]{2,31}$/;
export const STAFF_PASSWORD_MIN = 8;
/** Garçons antigos têm senha de 6+; o login aceita 6+, o cadastro novo exige 8+. */
export const STAFF_LOGIN_PASSWORD_MIN = 6;

export type StaffRole = 'MANAGER' | 'CASHIER' | 'OPERATOR' | 'KITCHEN' | 'WAITER';
/** Funções que o cadastro de funcionários cria (garçom continua no cadastro do Garçom). */
export const STAFF_ASSIGNABLE_ROLES: readonly StaffRole[] = ['CASHIER', 'MANAGER', 'OPERATOR', 'KITCHEN'];

export function isAssignableStaffRole(value: unknown): value is StaffRole {
  return typeof value === 'string' && (STAFF_ASSIGNABLE_ROLES as readonly string[]).includes(value);
}

/** "João Silva" → "joaosilva" (minúsculas, sem acento; mantém . _ -). */
export function normalizeStaffUsername(value: unknown): string {
  return String(value ?? '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/\s+/g, '')
    .replace(/[^a-z0-9._-]/g, '')
    .replace(/^[._-]+/, '')
    .slice(0, 32);
}

export function isValidStaffUsername(value: unknown): boolean {
  return typeof value === 'string' && STAFF_USERNAME_RE.test(value);
}

export function isValidStaffPassword(value: unknown): boolean {
  return typeof value === 'string' && value.length >= STAFF_PASSWORD_MIN && value.length <= 72;
}

export function isValidStaffLoginPassword(value: unknown): boolean {
  return typeof value === 'string' && value.length >= STAFF_LOGIN_PASSWORD_MIN && value.length <= 72;
}

/** E-mail sintético (nunca exibido): `<usuario>.<slug>@staff.deliverychannel.local`. */
export function staffSyntheticEmail(username: string, tenantSlug: string): string {
  return `${normalizeStaffUsername(username)}.${String(tenantSlug).trim().toLowerCase()}@${STAFF_EMAIL_DOMAIN}`;
}

export function isStaffSyntheticEmail(email: unknown): boolean {
  return typeof email === 'string' && email.toLowerCase().endsWith(`@${STAFF_EMAIL_DOMAIN}`);
}

/** Telefone opcional: 10–13 dígitos (com DDD, opcional 55); vazio => null. */
export function cleanStaffPhone(value: unknown): string | null | false {
  const digits = String(value ?? '').replace(/\D/g, '');
  if (!digits) return null;
  return digits.length >= 10 && digits.length <= 13 ? digits : false;
}

/** Mesma regra do banco (_staff_pin_is_acceptable): 4–6 dígitos, sem repetição total nem sequência. */
export function isAcceptableStaffPin(value: unknown): boolean {
  if (typeof value !== 'string' || !/^[0-9]{4,6}$/.test(value)) return false;
  if (/^(.)\1+$/.test(value)) return false;
  return !'0123456789'.includes(value) && !'9876543210'.includes(value);
}

/** Senha aleatória legível (sem 0/O/1/l/I) para o botão "gerar senha". */
export function generateStaffPassword(random: (max: number) => number, length = 10): string {
  const alphabet = 'abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  let out = '';
  for (let i = 0; i < Math.max(length, STAFF_PASSWORD_MIN); i += 1) out += alphabet[random(alphabet.length)];
  return out;
}
