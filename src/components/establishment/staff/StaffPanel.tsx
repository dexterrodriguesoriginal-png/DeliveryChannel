import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  BadgeCheck, CalendarClock, ChefHat, Package, Receipt, Clock3, Eye, EyeOff, KeyRound, LockKeyhole, MoreHorizontal, Pencil, Phone, Power, Search,
  ShieldCheck, Sparkles, UserPlus, UsersRound, Wand2, X,
} from 'lucide-react';
import { Modal } from '../../ui/Modal';
import {
  STAFF_ASSIGNABLE_ROLES, cleanStaffPhone, generateStaffPassword, isAcceptableStaffPin, isValidStaffPassword, isValidStaffUsername,
  normalizeStaffUsername, type StaffRole,
} from '../../../lib/staff/staffIdentity';
import { staffRepository as defaultRepository, type StaffMember, type StaffRepository } from '../../../repositories/staffRepository';
import { STAFF_ROLE_META, formatStaffPhone, lastAccessLabel, staffInitials } from './staffUi';

export type StaffNotify = (toast: { type: 'success' | 'error'; title: string; message?: string }) => void;

export interface StaffPanelProps {
  tenantId: string;
  /** Pode gerenciar a equipe (OWNER/MANAGER + manage_team). */
  canManage: boolean;
  /** Só o dono cria/edita gerentes. */
  isOwner: boolean;
  repository?: StaffRepository;
  notify?: StaffNotify;
  /** Abre a área do garçom (garçons são gerenciados lá). */
  onOpenWaiters?: () => void;
  now?: Date;
}

type Filter = 'ALL' | StaffRole | 'SUSPENDED';
type Dialog =
  | { kind: 'create' } | { kind: 'edit'; member: StaffMember } | { kind: 'password'; member: StaffMember }
  | { kind: 'pin'; member: StaffMember } | { kind: 'suspend'; member: StaffMember } | null;

const ROLE_ICON: Record<StaffRole, React.ReactNode> = {
  CASHIER: <Receipt className="h-4 w-4" />, MANAGER: <ShieldCheck className="h-4 w-4" />, OPERATOR: <Package className="h-4 w-4" />,
  KITCHEN: <ChefHat className="h-4 w-4" />, WAITER: <UsersRound className="h-4 w-4" />,
};

const randomInt = (max: number) => {
  const a = new Uint32Array(1);
  globalThis.crypto.getRandomValues(a);
  return a[0] % max;
};

export const StaffPanel: React.FC<StaffPanelProps> = ({
  tenantId, canManage, isOwner, repository = defaultRepository, notify, onOpenWaiters, now,
}) => {
  const [members, setMembers] = useState<StaffMember[] | null>(null);
  const [state, setState] = useState<'loading' | 'ready' | 'unavailable' | 'error'>('loading');
  const [filter, setFilter] = useState<Filter>('ALL');
  const [query, setQuery] = useState('');
  const [dialog, setDialog] = useState<Dialog>(null);
  const alive = useRef(true);
  useEffect(() => () => { alive.current = false; }, []);

  const load = useCallback(async () => {
    try {
      const list = await repository.list(tenantId);
      if (!alive.current) return;
      if (list === null) { setState('unavailable'); return; }
      setMembers(list); setState('ready');
    } catch {
      if (alive.current) setState('error');
    }
  }, [repository, tenantId]);
  useEffect(() => { void load(); }, [load]);

  const list = members ?? [];
  const stats = useMemo(() => ({
    active: list.filter(m => m.active).length,
    withPin: list.filter(m => m.active && m.hasPin).length,
    suspended: list.filter(m => !m.active).length,
  }), [list]);
  const roleCounts = useMemo(() => {
    const c: Partial<Record<StaffRole, number>> = {};
    for (const m of list) if (m.active) c[m.role] = (c[m.role] ?? 0) + 1;
    return c;
  }, [list]);
  const shown = useMemo(() => {
    const q = query.trim().toLowerCase();
    return list.filter(m => (filter === 'ALL' ? true : filter === 'SUSPENDED' ? !m.active : m.active && m.role === filter))
      .filter(m => !q || m.name.toLowerCase().includes(q) || m.username.includes(q) || (m.shiftLabel ?? '').toLowerCase().includes(q));
  }, [list, filter, query]);

  if (state === 'unavailable') return null;

  const canTouch = (m: StaffMember) => canManage && m.source === 'STAFF' && (isOwner || m.role !== 'MANAGER');
  const done = (title: string, message?: string) => { notify?.({ type: 'success', title, message }); setDialog(null); void load(); };
  const fail = (title: string, err: unknown) => notify?.({ type: 'error', title, message: err instanceof Error ? err.message : 'Tente novamente.' });
  const filters: { id: Filter; label: string; count: number }[] = [
    { id: 'ALL', label: 'Todos', count: list.length },
    ...(['CASHIER', 'MANAGER', 'OPERATOR', 'KITCHEN', 'WAITER'] as StaffRole[])
      .filter(r => roleCounts[r]).map(r => ({ id: r as Filter, label: STAFF_ROLE_META[r].label, count: roleCounts[r] ?? 0 })),
    ...(stats.suspended ? [{ id: 'SUSPENDED' as Filter, label: 'Suspensos', count: stats.suspended }] : []),
  ];

  return (
    <section aria-labelledby="staff-panel-title" data-testid="staff-panel"
      className="overflow-hidden rounded-3xl border border-gray-200/80 bg-white shadow-[0_1px_2px_rgba(16,24,40,0.04),0_8px_24px_-12px_rgba(16,24,40,0.12)]">
      {/* Cabeçalho */}
      <div className="relative overflow-hidden bg-gradient-to-br from-emerald-700 via-emerald-700 to-teal-700 px-5 py-6 text-white sm:px-7">
        <div aria-hidden className="pointer-events-none absolute -right-16 -top-20 h-56 w-56 rounded-full bg-white/10 blur-2xl" />
        <div aria-hidden className="pointer-events-none absolute -bottom-24 left-1/3 h-48 w-48 rounded-full bg-teal-300/20 blur-3xl" />
        <div className="relative flex flex-col gap-5 sm:flex-row sm:items-end sm:justify-between">
          <div className="max-w-xl">
            <p className="inline-flex items-center gap-1.5 rounded-full bg-white/15 px-2.5 py-1 text-[11px] font-semibold tracking-wide ring-1 ring-inset ring-white/20">
              <Sparkles className="h-3.5 w-3.5" /> Frente de caixa
            </p>
            <h3 id="staff-panel-title" className="mt-3 text-2xl font-bold tracking-tight">Funcionários</h3>
            <p className="mt-1 text-sm text-emerald-50/90">Cada pessoa entra no caixa com o próprio usuário e senha — e troca de operador em segundos com um PIN.</p>
          </div>
          {canManage && (
            <button type="button" onClick={() => setDialog({ kind: 'create' })} data-testid="staff-add"
              className="inline-flex items-center justify-center gap-2 self-start rounded-2xl bg-white px-4 py-2.5 text-sm font-semibold text-emerald-800 shadow-lg shadow-emerald-950/20 transition hover:-translate-y-0.5 hover:shadow-xl focus:outline-none focus-visible:ring-4 focus-visible:ring-white/50 sm:self-auto">
              <UserPlus className="h-4 w-4" /> Novo funcionário
            </button>
          )}
        </div>
        <dl className="relative mt-6 grid grid-cols-3 gap-2 sm:max-w-md">
          {[
            { k: 'Ativos', v: stats.active, icon: <UsersRound className="h-4 w-4" /> },
            { k: 'Com PIN', v: stats.withPin, icon: <LockKeyhole className="h-4 w-4" /> },
            { k: 'Suspensos', v: stats.suspended, icon: <Power className="h-4 w-4" /> },
          ].map(s => (
            <div key={s.k} className="rounded-2xl bg-white/10 px-3 py-2.5 ring-1 ring-inset ring-white/15 backdrop-blur-sm">
              <dt className="flex items-center gap-1.5 text-[11px] font-medium text-emerald-50/80">{s.icon}{s.k}</dt>
              <dd className="mt-0.5 text-xl font-bold tabular-nums">{state === 'ready' ? s.v : '–'}</dd>
            </div>
          ))}
        </dl>
      </div>

      {/* Filtros */}
      <div className="flex flex-col gap-3 border-b border-gray-100 px-5 py-4 sm:flex-row sm:items-center sm:justify-between sm:px-7">
        <div role="group" aria-label="Filtrar funcionários" className="-mx-1 flex gap-1.5 overflow-x-auto px-1 pb-0.5">
          {filters.map(f => (
            <button key={f.id} type="button" aria-pressed={filter === f.id} onClick={() => setFilter(f.id)}
              className={`inline-flex shrink-0 items-center gap-1.5 rounded-full px-3 py-1.5 text-xs font-semibold transition ${filter === f.id
                ? 'bg-gray-900 text-white shadow-sm' : 'bg-gray-100/80 text-gray-600 hover:bg-gray-200/70'}`}>
              {f.label}
              <span className={`rounded-full px-1.5 text-[10px] tabular-nums ${filter === f.id ? 'bg-white/20' : 'bg-white text-gray-500'}`}>{f.count}</span>
            </button>
          ))}
        </div>
        <label className="relative block sm:w-64">
          <span className="sr-only">Buscar funcionário</span>
          <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-gray-400" />
          <input value={query} onChange={e => setQuery(e.target.value)} placeholder="Buscar por nome, usuário ou turno"
            className="w-full rounded-2xl border border-gray-200 bg-gray-50/60 py-2 pl-9 pr-3 text-sm text-gray-800 placeholder:text-gray-400 focus:border-emerald-500 focus:bg-white focus:outline-none focus:ring-4 focus:ring-emerald-500/10" />
        </label>
      </div>

      {/* Conteúdo */}
      <div className="bg-gray-50/40 p-5 sm:p-7">
        {state === 'loading' && (
          <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-3" aria-busy="true">
            {[0, 1, 2].map(i => <div key={i} className="h-44 animate-pulse rounded-3xl bg-gray-100" />)}
          </div>
        )}
        {state === 'error' && (
          <div role="alert" className="flex flex-col items-center gap-3 rounded-3xl border border-dashed border-amber-300 bg-amber-50/60 p-8 text-center">
            <p className="text-sm font-semibold text-amber-900">Não foi possível carregar os funcionários.</p>
            <button type="button" onClick={() => { setState('loading'); void load(); }} className="rounded-xl bg-amber-600 px-3 py-1.5 text-xs font-semibold text-white hover:bg-amber-700">Tentar de novo</button>
          </div>
        )}
        {state === 'ready' && list.length === 0 && (
          <div className="flex flex-col items-center rounded-3xl border border-dashed border-gray-300 bg-white px-6 py-12 text-center">
            <div className="relative mb-5">
              <div className="flex h-16 w-16 items-center justify-center rounded-3xl bg-gradient-to-br from-emerald-400 to-teal-600 text-white shadow-lg shadow-emerald-600/30"><UsersRound className="h-8 w-8" /></div>
              <div className="absolute -right-3 -top-2 flex h-8 w-8 items-center justify-center rounded-2xl bg-violet-500 text-white shadow-md"><KeyRound className="h-4 w-4" /></div>
            </div>
            <h4 className="text-base font-bold text-gray-900">Monte a equipe do caixa</h4>
            <p className="mt-1 max-w-sm text-sm text-gray-500">Cadastre caixas e gerentes com login próprio. Cada venda e cada caixa ficam no nome de quem atendeu.</p>
            {canManage && (
              <button type="button" onClick={() => setDialog({ kind: 'create' })} className="mt-5 inline-flex items-center gap-2 rounded-2xl bg-emerald-700 px-4 py-2.5 text-sm font-semibold text-white shadow-sm hover:bg-emerald-800">
                <UserPlus className="h-4 w-4" /> Cadastrar o primeiro funcionário
              </button>
            )}
          </div>
        )}
        {state === 'ready' && list.length > 0 && shown.length === 0 && (
          <p className="rounded-3xl bg-white p-8 text-center text-sm text-gray-500 ring-1 ring-gray-100">Ninguém encontrado com esse filtro.</p>
        )}
        {state === 'ready' && shown.length > 0 && (
          <ul className="grid gap-4 sm:grid-cols-2 xl:grid-cols-3" aria-label="Funcionários">
            {shown.map(m => (
              <StaffCard key={m.userId} member={m} now={now} editable={canTouch(m)} canManage={canManage}
                onEdit={() => setDialog({ kind: 'edit', member: m })}
                onPassword={() => setDialog({ kind: 'password', member: m })}
                onPin={() => setDialog({ kind: 'pin', member: m })}
                onSuspend={() => setDialog({ kind: 'suspend', member: m })}
                onReactivate={async () => {
                  try { await repository.setActive(tenantId, m.userId, true); done('Funcionário reativado', `${m.name} pode entrar no caixa de novo.`); } catch (e) { fail('Não foi possível reativar', e); }
                }}
                onOpenWaiters={onOpenWaiters} />
            ))}
          </ul>
        )}
      </div>

      {dialog?.kind === 'create' && (
        <StaffFormDialog mode="create" isOwner={isOwner} onClose={() => setDialog(null)}
          onSubmit={async v => {
            await repository.create({ tenantId, name: v.name, username: v.username, password: v.password!, role: v.role, phone: v.phone, shiftLabel: v.shiftLabel });
            done('Funcionário cadastrado', `Usuário: ${v.username}. Entregue a senha pessoalmente.`);
          }} />
      )}
      {dialog?.kind === 'edit' && (
        <StaffFormDialog mode="edit" isOwner={isOwner} member={dialog.member} onClose={() => setDialog(null)}
          onSubmit={async v => {
            await repository.update({ tenantId, userId: dialog.member.userId, name: v.name, role: v.role, phone: v.phone, shiftLabel: v.shiftLabel });
            done('Dados atualizados');
          }} />
      )}
      {dialog?.kind === 'password' && (
        <PasswordDialog member={dialog.member} onClose={() => setDialog(null)}
          onSubmit={async pw => { await repository.resetPassword(tenantId, dialog.member.userId, pw); done('Senha redefinida', `Entregue a nova senha a ${dialog.member.name}.`); }} />
      )}
      {dialog?.kind === 'pin' && (
        <PinDialog member={dialog.member} onClose={() => setDialog(null)}
          onSubmit={async pin => { await repository.setPin(tenantId, dialog.member.userId, pin); done('PIN salvo', 'Use o PIN para trocar de operador no caixa.'); }}
          onClear={async () => { await repository.clearPin(tenantId, dialog.member.userId); done('PIN removido'); }} />
      )}
      {dialog?.kind === 'suspend' && (
        <ConfirmSuspendDialog member={dialog.member} onClose={() => setDialog(null)}
          onConfirm={async () => { await repository.setActive(tenantId, dialog.member.userId, false); done('Funcionário suspenso', 'O histórico de vendas e caixas continua guardado.'); }} />
      )}
    </section>
  );
};

/* ───────────────────────── Cartão ───────────────────────── */

interface StaffCardProps {
  member: StaffMember; now?: Date; editable: boolean; canManage: boolean;
  onEdit(): void; onPassword(): void; onPin(): void; onSuspend(): void; onReactivate(): void; onOpenWaiters?: () => void;
}

const StaffCard: React.FC<StaffCardProps> = ({ member: m, now, editable, canManage, onEdit, onPassword, onPin, onSuspend, onReactivate, onOpenWaiters }) => {
  const meta = STAFF_ROLE_META[m.role] ?? STAFF_ROLE_META.CASHIER;
  const [menu, setMenu] = useState(false);
  const isWaiter = m.source === 'WAITER';
  return (
    <li data-testid={`staff-card-${m.username}`}
      className={`group relative flex flex-col rounded-3xl border bg-white p-5 transition duration-200 ${m.active
        ? 'border-gray-200/80 shadow-[0_1px_2px_rgba(16,24,40,0.04)] hover:-translate-y-0.5 hover:shadow-[0_12px_32px_-12px_rgba(16,24,40,0.18)]'
        : 'border-dashed border-gray-300 bg-gray-50/80'}`}>
      <div className="flex items-start gap-3.5">
        <div className="relative shrink-0">
          {m.avatarUrl
            ? <img src={m.avatarUrl} alt="" className={`h-14 w-14 rounded-2xl object-cover ${m.active ? '' : 'grayscale'}`} />
            : <div className={`flex h-14 w-14 items-center justify-center rounded-2xl bg-gradient-to-br text-lg font-bold text-white shadow-md ${m.active ? meta.avatar : 'from-gray-300 to-gray-400'}`}>{staffInitials(m.name)}</div>}
          <span title={m.active ? 'Ativo' : 'Suspenso'} className={`absolute -bottom-1 -right-1 h-4 w-4 rounded-full ring-[3px] ring-white ${m.active ? 'bg-emerald-500' : 'bg-gray-300'}`} />
        </div>
        <div className="min-w-0 flex-1">
          <p className={`truncate text-[15px] font-bold ${m.active ? 'text-gray-900' : 'text-gray-500'}`}>{m.name}</p>
          <p className="truncate text-xs text-gray-500">@{m.username}</p>
          <div className="mt-2 flex flex-wrap items-center gap-1.5">
            <span className={`inline-flex items-center gap-1 rounded-full px-2 py-0.5 text-[11px] font-semibold ring-1 ring-inset ${m.active ? meta.chip : 'bg-gray-100 text-gray-500 ring-gray-500/10'}`}>
              <span className={`h-1.5 w-1.5 rounded-full ${m.active ? meta.dot : 'bg-gray-400'}`} />{meta.label}
            </span>
            {!m.active && <span className="rounded-full bg-gray-900/80 px-2 py-0.5 text-[11px] font-semibold text-white">Suspenso</span>}
            {m.shiftLabel && <span className="inline-flex items-center gap-1 rounded-full bg-gray-100 px-2 py-0.5 text-[11px] font-medium text-gray-600"><CalendarClock className="h-3 w-3" />{m.shiftLabel}</span>}
          </div>
        </div>
        {editable && (
          <div className="relative">
            <button type="button" aria-label={`Ações de ${m.name}`} aria-expanded={menu} onClick={() => setMenu(v => !v)}
              className="flex h-9 w-9 items-center justify-center rounded-xl text-gray-400 transition hover:bg-gray-100 hover:text-gray-700">
              <MoreHorizontal className="h-5 w-5" />
            </button>
            {menu && (
              <>
                <div className="fixed inset-0 z-10" onClick={() => setMenu(false)} />
                <div role="menu" className="absolute right-0 z-20 mt-1 w-52 overflow-hidden rounded-2xl border border-gray-100 bg-white p-1.5 shadow-xl">
                  {[
                    { label: 'Editar dados', icon: <Pencil className="h-4 w-4" />, on: onEdit, show: true },
                    { label: 'Redefinir senha', icon: <KeyRound className="h-4 w-4" />, on: onPassword, show: m.active },
                    { label: m.hasPin ? 'Trocar PIN' : 'Definir PIN', icon: <LockKeyhole className="h-4 w-4" />, on: onPin, show: m.active },
                    { label: 'Suspender acesso', icon: <Power className="h-4 w-4" />, on: onSuspend, show: m.active, danger: true },
                  ].filter(i => i.show).map(i => (
                    <button key={i.label} type="button" role="menuitem" onClick={() => { setMenu(false); i.on(); }}
                      className={`flex w-full items-center gap-2.5 rounded-xl px-3 py-2 text-left text-sm font-medium ${i.danger ? 'text-rose-600 hover:bg-rose-50' : 'text-gray-700 hover:bg-gray-50'}`}>
                      {i.icon}{i.label}
                    </button>
                  ))}
                </div>
              </>
            )}
          </div>
        )}
      </div>

      <div className="mt-4 grid grid-cols-2 gap-2 text-xs">
        <div className="flex items-center gap-2 rounded-2xl bg-gray-50 px-3 py-2">
          <Clock3 className="h-3.5 w-3.5 shrink-0 text-gray-400" />
          <span className="truncate text-gray-600">{lastAccessLabel(m.lastLoginAt, now)}</span>
        </div>
        <div className={`flex items-center gap-2 rounded-2xl px-3 py-2 ${m.hasPin ? 'bg-emerald-50 text-emerald-700' : 'bg-gray-50 text-gray-500'}`}>
          {m.hasPin ? <BadgeCheck className="h-3.5 w-3.5 shrink-0" /> : <LockKeyhole className="h-3.5 w-3.5 shrink-0 text-gray-400" />}
          <span className="truncate font-medium">{m.hasPin ? 'PIN ativo' : 'Sem PIN'}</span>
        </div>
        {m.phone && (
          <div className="col-span-2 flex items-center gap-2 rounded-2xl bg-gray-50 px-3 py-2 text-gray-600">
            <Phone className="h-3.5 w-3.5 shrink-0 text-gray-400" />{formatStaffPhone(m.phone)}
          </div>
        )}
      </div>

      {isWaiter && (
        <button type="button" onClick={onOpenWaiters} disabled={!onOpenWaiters}
          className="mt-3 inline-flex items-center justify-center gap-1.5 rounded-2xl border border-rose-100 bg-rose-50/60 px-3 py-2 text-xs font-semibold text-rose-700 transition enabled:hover:bg-rose-50 disabled:cursor-default">
          Gerenciado na ferramenta Garçom
        </button>
      )}
      {!m.active && editable && (
        <button type="button" onClick={onReactivate}
          className="mt-3 inline-flex items-center justify-center gap-1.5 rounded-2xl bg-gray-900 px-3 py-2 text-xs font-semibold text-white hover:bg-gray-800">
          <Power className="h-3.5 w-3.5" /> Reativar acesso
        </button>
      )}
      {!editable && !isWaiter && canManage && m.role === 'MANAGER' && (
        <p className="mt-3 flex items-center gap-1.5 text-[11px] text-gray-400"><ShieldCheck className="h-3.5 w-3.5" />Só o dono altera gerentes.</p>
      )}
    </li>
  );
};

/* ───────────────────────── Diálogos ───────────────────────── */

const fieldCls = 'w-full rounded-2xl border border-gray-200 bg-white px-3.5 py-2.5 text-sm text-gray-900 placeholder:text-gray-400 transition focus:border-emerald-500 focus:outline-none focus:ring-4 focus:ring-emerald-500/10 disabled:bg-gray-50 disabled:text-gray-500';

const Field: React.FC<{ label: string; hint?: string; error?: string; htmlFor: string; children: React.ReactNode }> = ({ label, hint, error, htmlFor, children }) => (
  <div className="space-y-1.5">
    <label htmlFor={htmlFor} className="block text-[13px] font-semibold text-gray-800">{label}</label>
    {children}
    {error ? <p className="text-xs font-medium text-rose-600">{error}</p> : hint ? <p className="text-xs text-gray-500">{hint}</p> : null}
  </div>
);

const DialogFooter: React.FC<{ onClose(): void; busy: boolean; label: string; disabled?: boolean; danger?: boolean; form?: string }> = ({ onClose, busy, label, disabled, danger, form }) => (
  <>
    <button type="button" onClick={onClose} className="rounded-2xl px-4 py-2.5 text-sm font-semibold text-gray-600 hover:bg-gray-100">Cancelar</button>
    <button type="submit" form={form} disabled={busy || disabled}
      className={`rounded-2xl px-5 py-2.5 text-sm font-semibold text-white shadow-sm transition disabled:opacity-50 ${danger ? 'bg-rose-600 hover:bg-rose-700' : 'bg-emerald-700 hover:bg-emerald-800'}`}>
      {busy ? 'Salvando…' : label}
    </button>
  </>
);

const PasswordInput: React.FC<{ id: string; value: string; onChange(v: string): void }> = ({ id, value, onChange }) => {
  const [show, setShow] = useState(false);
  return (
    <div className="flex gap-2">
      <div className="relative flex-1">
        <input id={id} type={show ? 'text' : 'password'} value={value} onChange={e => onChange(e.target.value)} autoComplete="new-password"
          className={`${fieldCls} pr-10 ${value ? 'font-mono tracking-wide' : ''}`} placeholder="mínimo 8 caracteres" />
        <button type="button" onClick={() => setShow(v => !v)} aria-label={show ? 'Ocultar senha' : 'Mostrar senha'}
          className="absolute right-2 top-1/2 flex h-7 w-7 -translate-y-1/2 items-center justify-center rounded-lg text-gray-400 hover:text-gray-700">
          {show ? <EyeOff className="h-4 w-4" /> : <Eye className="h-4 w-4" />}
        </button>
      </div>
      <button type="button" onClick={() => { onChange(generateStaffPassword(randomInt)); setShow(true); }}
        className="inline-flex shrink-0 items-center gap-1.5 rounded-2xl border border-gray-200 px-3 text-xs font-semibold text-gray-700 hover:bg-gray-50">
        <Wand2 className="h-4 w-4" /> Gerar
      </button>
    </div>
  );
};

interface FormValues { name: string; username: string; password?: string; role: StaffRole; phone: string; shiftLabel: string }

const StaffFormDialog: React.FC<{
  mode: 'create' | 'edit'; isOwner: boolean; member?: StaffMember; onClose(): void; onSubmit(v: FormValues): Promise<void>;
}> = ({ mode, isOwner, member, onClose, onSubmit }) => {
  const [v, setV] = useState<FormValues>({
    name: member?.name ?? '', username: member?.username ?? '', password: '', role: member?.role ?? 'CASHIER',
    phone: formatStaffPhone(member?.phone ?? null), shiftLabel: member?.shiftLabel ?? '',
  });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [touched, setTouched] = useState(false);
  const username = normalizeStaffUsername(v.username);
  const errs = {
    name: v.name.trim().length < 2 ? 'Informe o nome.' : '',
    username: mode === 'create' && !isValidStaffUsername(username) ? '3 a 32 caracteres: letras, números, ponto, hífen ou _.' : '',
    password: mode === 'create' && !isValidStaffPassword(v.password) ? 'A senha precisa ter de 8 a 72 caracteres.' : '',
    phone: cleanStaffPhone(v.phone) === false ? 'Use DDD + número, ou deixe em branco.' : '',
  };
  const invalid = Object.values(errs).some(Boolean);
  const roles = STAFF_ASSIGNABLE_ROLES.filter(r => isOwner || r !== 'MANAGER');
  const submit = async (e: React.FormEvent) => {
    e.preventDefault(); setTouched(true); if (invalid) return;
    setBusy(true); setError('');
    try { await onSubmit({ ...v, username, name: v.name.trim(), shiftLabel: v.shiftLabel.trim() }); }
    catch (err) { setError(err instanceof Error ? err.message : 'Não foi possível salvar.'); }
    finally { setBusy(false); }
  };
  return (
    <Modal isOpen onClose={onClose} size="lg" title={mode === 'create' ? 'Novo funcionário' : `Editar ${member?.name}`}
      description={mode === 'create' ? 'Ele vai entrar no caixa com este usuário e senha.' : 'O usuário de login não muda.'}
      footer={<DialogFooter onClose={onClose} busy={busy} label={mode === 'create' ? 'Cadastrar' : 'Salvar'} form="staff-form" />}>
      <form id="staff-form" onSubmit={submit} className="space-y-5" noValidate>
        <div className="grid gap-4 sm:grid-cols-2">
          <Field label="Nome" htmlFor="staff-name" error={touched ? errs.name : ''}>
            <input id="staff-name" className={fieldCls} value={v.name} onChange={e => setV({ ...v, name: e.target.value })} placeholder="Ex.: Ana Souza" autoFocus />
          </Field>
          <Field label="Usuário" htmlFor="staff-username" error={touched ? errs.username : ''} hint={mode === 'create' ? 'Usado no login do caixa.' : undefined}>
            <div className="relative">
              <span className="pointer-events-none absolute left-3.5 top-1/2 -translate-y-1/2 text-sm text-gray-400">@</span>
              <input id="staff-username" className={`${fieldCls} pl-8`} value={mode === 'create' ? v.username : member?.username}
                disabled={mode === 'edit'} onChange={e => setV({ ...v, username: e.target.value.toLowerCase() })} placeholder="ana" autoCapitalize="none" />
            </div>
          </Field>
        </div>

        <fieldset>
          <legend className="mb-2 text-[13px] font-semibold text-gray-800">Função</legend>
          <div className="grid gap-2 sm:grid-cols-2">
            {roles.map(r => {
              const meta = STAFF_ROLE_META[r];
              const on = v.role === r;
              return (
                <label key={r} className={`flex cursor-pointer items-start gap-3 rounded-2xl border p-3 transition ${on ? 'border-emerald-500 bg-emerald-50/60 ring-4 ring-emerald-500/10' : 'border-gray-200 hover:border-gray-300 hover:bg-gray-50'}`}>
                  <input type="radio" name="staff-role" value={r} checked={on} onChange={() => setV({ ...v, role: r })} className="sr-only" />
                  <span className={`mt-0.5 flex h-9 w-9 shrink-0 items-center justify-center rounded-xl bg-gradient-to-br text-white shadow-sm ${meta.avatar}`}>{ROLE_ICON[r]}</span>
                  <span>
                    <span className="block text-sm font-semibold text-gray-900">{meta.label}</span>
                    <span className="block text-xs text-gray-500">{meta.hint}</span>
                  </span>
                </label>
              );
            })}
          </div>
          {!isOwner && <p className="mt-2 text-xs text-gray-500">Somente o dono da loja cadastra gerentes.</p>}
        </fieldset>

        {mode === 'create' && (
          <Field label="Senha" htmlFor="staff-password" error={touched ? errs.password : ''} hint="Entregue pessoalmente. O funcionário pode trocar depois.">
            <PasswordInput id="staff-password" value={v.password ?? ''} onChange={pw => setV({ ...v, password: pw })} />
          </Field>
        )}

        <div className="grid gap-4 sm:grid-cols-2">
          <Field label="Telefone (opcional)" htmlFor="staff-phone" error={touched ? errs.phone : ''}>
            <input id="staff-phone" className={fieldCls} inputMode="tel" value={v.phone} onChange={e => setV({ ...v, phone: e.target.value })} placeholder="(11) 99999-0000" />
          </Field>
          <Field label="Turno (opcional)" htmlFor="staff-shift">
            <input id="staff-shift" className={fieldCls} maxLength={40} value={v.shiftLabel} onChange={e => setV({ ...v, shiftLabel: e.target.value })} placeholder="Ex.: Manhã, Noite, Fim de semana" />
          </Field>
        </div>
        {error && <p role="alert" className="rounded-2xl bg-rose-50 px-3.5 py-2.5 text-sm font-medium text-rose-700">{error}</p>}
      </form>
    </Modal>
  );
};

const PasswordDialog: React.FC<{ member: StaffMember; onClose(): void; onSubmit(pw: string): Promise<void> }> = ({ member, onClose, onSubmit }) => {
  const [pw, setPw] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  return (
    <Modal isOpen onClose={onClose} size="sm" title="Redefinir senha" description={`${member.name} · @${member.username}`}
      footer={<DialogFooter onClose={onClose} busy={busy} label="Redefinir" disabled={!isValidStaffPassword(pw)} form="staff-pw-form" />}>
      <form id="staff-pw-form" className="space-y-4" onSubmit={async e => {
        e.preventDefault(); if (!isValidStaffPassword(pw)) return;
        setBusy(true); setError('');
        try { await onSubmit(pw); } catch (err) { setError(err instanceof Error ? err.message : 'Não foi possível redefinir.'); } finally { setBusy(false); }
      }}>
        <Field label="Nova senha" htmlFor="staff-new-password" hint="Mínimo de 8 caracteres.">
          <PasswordInput id="staff-new-password" value={pw} onChange={setPw} />
        </Field>
        {error && <p role="alert" className="rounded-2xl bg-rose-50 px-3.5 py-2.5 text-sm font-medium text-rose-700">{error}</p>}
      </form>
    </Modal>
  );
};

const PinDialog: React.FC<{ member: StaffMember; onClose(): void; onSubmit(pin: string): Promise<void>; onClear(): Promise<void> }> = ({ member, onClose, onSubmit, onClear }) => {
  const [pin, setPin] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const ok = isAcceptableStaffPin(pin);
  const run = async (fn: () => Promise<void>) => {
    setBusy(true); setError('');
    try { await fn(); } catch (err) { setError(err instanceof Error ? err.message : 'Não foi possível salvar.'); } finally { setBusy(false); }
  };
  return (
    <Modal isOpen onClose={onClose} size="sm" title={member.hasPin ? 'Trocar PIN' : 'Definir PIN'} description="Troca rápida de operador no caixa, sem digitar a senha."
      footer={<DialogFooter onClose={onClose} busy={busy} label="Salvar PIN" disabled={!ok} form="staff-pin-form" />}>
      <form id="staff-pin-form" className="space-y-4" onSubmit={e => { e.preventDefault(); if (ok) void run(() => onSubmit(pin)); }}>
        <label htmlFor="staff-pin" className="sr-only">PIN de 4 a 6 números</label>
        <div className="relative mx-auto w-fit">
          <div aria-hidden className="flex gap-2.5">
            {Array.from({ length: 6 }).map((_, i) => (
              <span key={i} className={`flex h-14 w-11 items-center justify-center rounded-2xl border-2 transition ${i < pin.length ? 'border-emerald-500 bg-emerald-50 text-emerald-700' : i < 4 ? 'border-gray-200' : 'border-dashed border-gray-200'}`}>
                {i < pin.length ? <span className="h-3 w-3 rounded-full bg-emerald-600" /> : null}
              </span>
            ))}
          </div>
          <input id="staff-pin" inputMode="numeric" autoComplete="off" autoFocus value={pin} maxLength={6}
            onChange={e => setPin(e.target.value.replace(/\D/g, '').slice(0, 6))}
            className="absolute inset-0 h-full w-full cursor-text opacity-0" />
        </div>
        <p className={`text-center text-xs ${pin.length >= 4 && !ok ? 'font-medium text-rose-600' : 'text-gray-500'}`}>
          {pin.length >= 4 && !ok ? 'Evite sequências (1234) e números repetidos (1111).' : '4 a 6 números. Após 5 erros o PIN trava por 5 minutos.'}
        </p>
        {member.hasPin && (
          <button type="button" disabled={busy} onClick={() => void run(onClear)}
            className="mx-auto flex items-center gap-1.5 rounded-xl px-3 py-1.5 text-xs font-semibold text-rose-600 hover:bg-rose-50">
            <X className="h-3.5 w-3.5" /> Remover PIN
          </button>
        )}
        {error && <p role="alert" className="rounded-2xl bg-rose-50 px-3.5 py-2.5 text-sm font-medium text-rose-700">{error}</p>}
      </form>
    </Modal>
  );
};

const ConfirmSuspendDialog: React.FC<{ member: StaffMember; onClose(): void; onConfirm(): Promise<void> }> = ({ member, onClose, onConfirm }) => {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  return (
    <Modal isOpen onClose={onClose} size="sm" title={`Suspender ${member.name}?`}
      footer={<DialogFooter onClose={onClose} busy={busy} label="Suspender acesso" danger form="staff-suspend-form" />}>
      <form id="staff-suspend-form" className="space-y-3 text-sm text-gray-600" onSubmit={async e => {
        e.preventDefault(); setBusy(true); setError('');
        try { await onConfirm(); } catch (err) { setError(err instanceof Error ? err.message : 'Não foi possível suspender.'); } finally { setBusy(false); }
      }}>
        <p>O login e o PIN param de funcionar na hora. Nada é apagado: vendas, caixas e relatórios continuam no nome dele, e você pode reativar quando quiser.</p>
        {error && <p role="alert" className="rounded-2xl bg-rose-50 px-3.5 py-2.5 font-medium text-rose-700">{error}</p>}
      </form>
    </Modal>
  );
};
