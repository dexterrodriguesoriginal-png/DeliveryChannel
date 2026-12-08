import type { ScaleProtocol } from '../../../repositories/pdvRegistersRepository';

export const SCALE_LABEL: Record<ScaleProtocol, string> = {
  NONE: 'Sem balança', TOLEDO_PRT: 'Toledo (Prix)', FILIZOLA: 'Filizola', ELGIN_DP: 'Elgin (DP)',
};
export const SCALE_BAUDS = [2400, 4800, 9600, 19200] as const;

/** "agora", "há 3 min", "há 2 h", "há 4 dias", "nunca". */
export function seenLabel(iso: string | null, now: Date = new Date()): string {
  if (!iso) return 'nunca';
  const diff = Math.max(0, now.getTime() - new Date(iso).getTime());
  const min = Math.floor(diff / 60000);
  if (min < 2) return 'agora';
  if (min < 60) return `há ${min} min`;
  const h = Math.floor(min / 60);
  if (h < 24) return `há ${h} h`;
  const d = Math.floor(h / 24);
  return d === 1 ? 'ontem' : `há ${d} dias`;
}

/** "08:15" no fuso de São Paulo. */
export const timeLabel = (iso: string) =>
  new Date(iso).toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit', timeZone: 'America/Sao_Paulo' });

export const registerBadge = (n: number) => String(n).padStart(2, '0');

/** Segundos restantes até `iso` (nunca negativo). */
export const secondsLeft = (iso: string, now: Date = new Date()) => Math.max(0, Math.round((new Date(iso).getTime() - now.getTime()) / 1000));
export const mmss = (s: number) => `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;

/** Endereço que o aparelho abre para parear. */
export const pdvDeviceUrl = () => (typeof window !== 'undefined' ? `${window.location.origin}/pdv` : '/pdv');
