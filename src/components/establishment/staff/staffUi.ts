import type { StaffRole } from '../../../lib/staff/staffIdentity';

export interface StaffRoleMeta { label: string; hint: string; chip: string; avatar: string; dot: string }

export const STAFF_ROLE_META: Record<StaffRole, StaffRoleMeta> = {
  CASHIER: { label: 'Caixa', hint: 'Vende, recebe e abre/fecha o próprio caixa.', chip: 'bg-emerald-50 text-emerald-700 ring-emerald-600/15', avatar: 'from-emerald-400 to-teal-600', dot: 'bg-emerald-500' },
  MANAGER: { label: 'Gerente', hint: 'Libera descontos, cancela vendas e confere caixas.', chip: 'bg-violet-50 text-violet-700 ring-violet-600/15', avatar: 'from-violet-400 to-indigo-600', dot: 'bg-violet-500' },
  OPERATOR: { label: 'Estoque', hint: 'Cadastra produtos e cuida do estoque.', chip: 'bg-sky-50 text-sky-700 ring-sky-600/15', avatar: 'from-sky-400 to-blue-600', dot: 'bg-sky-500' },
  KITCHEN: { label: 'Cozinha', hint: 'Vê e avança os pedidos na tela da cozinha.', chip: 'bg-amber-50 text-amber-700 ring-amber-600/15', avatar: 'from-amber-400 to-orange-600', dot: 'bg-amber-500' },
  WAITER: { label: 'Garçom', hint: 'Atende mesas pelo app do garçom.', chip: 'bg-rose-50 text-rose-700 ring-rose-600/15', avatar: 'from-rose-400 to-pink-600', dot: 'bg-rose-500' },
};

export function staffInitials(name: string): string {
  const parts = name.trim().split(/\s+/).filter(Boolean);
  if (!parts.length) return '?';
  return ((parts[0][0] ?? '') + (parts.length > 1 ? parts[parts.length - 1][0] : '')).toUpperCase();
}

/** "agora há pouco", "há 5 min", "há 3 h", "ontem", "há 4 dias", "12/11/2026"; null → "Nunca entrou". */
export function lastAccessLabel(iso: string | null, now: Date = new Date()): string {
  if (!iso) return 'Nunca entrou';
  const t = new Date(iso);
  if (Number.isNaN(t.getTime())) return 'Nunca entrou';
  const min = Math.floor((now.getTime() - t.getTime()) / 60000);
  if (min < 2) return 'Agora há pouco';
  if (min < 60) return `Há ${min} min`;
  const h = Math.floor(min / 60);
  if (h < 24) return `Há ${h} h`;
  const d = Math.floor(h / 24);
  if (d === 1) return 'Ontem';
  if (d < 7) return `Há ${d} dias`;
  return t.toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit', year: 'numeric' });
}

export function formatStaffPhone(digits: string | null): string {
  if (!digits) return '';
  const d = digits.replace(/\D/g, '');
  if (d.length === 11) return `(${d.slice(0, 2)}) ${d.slice(2, 7)}-${d.slice(7)}`;
  if (d.length === 10) return `(${d.slice(0, 2)}) ${d.slice(2, 6)}-${d.slice(6)}`;
  return digits;
}
