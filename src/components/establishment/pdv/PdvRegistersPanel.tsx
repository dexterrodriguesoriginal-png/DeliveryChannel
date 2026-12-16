import React, { useCallback, useEffect, useMemo, useState } from 'react';
import {
  CheckCircle2, Copy, Link2, Monitor, MonitorSmartphone, Pencil, Plus, Power, RefreshCw, Scale, ShieldOff, Sparkles, Store, Tv, Unplug, X,
} from 'lucide-react';
import { Modal } from '../../ui/Modal';
import {
  pdvRegistersRepository as defaultRepository, formatPairingCode,
  type DeviceKind, type PairingCode, type PdvCashSessionSummary, type PdvDevice, type PdvRegister, type PdvRegistersRepository, type ScaleProtocol,
} from '../../../repositories/pdvRegistersRepository';
import { formatBRL, toPdvError } from '../../../pdv/pdvErrors';
import { SCALE_BAUDS, SCALE_LABEL, mmss, pdvDeviceUrl, registerBadge, secondsLeft, seenLabel, timeLabel } from './pdvUi';

export type PdvNotify = (toast: { type: 'success' | 'error'; title: string; message?: string }) => void;

export interface PdvRegistersPanelProps {
  tenantId: string;
  /** Dono ou gerente ativo (o banco confere de novo). */
  canManage: boolean;
  repository?: PdvRegistersRepository;
  notify?: PdvNotify;
  now?: () => Date;
  /** Intervalo de atualização enquanto o código de pareamento está na tela (ms). */
  pollMs?: number;
}

type Dialog =
  | { kind: 'register'; register: PdvRegister | null }
  | { kind: 'pair'; registerId: string | null }
  | { kind: 'revoke'; device: PdvDevice }
  | null;

interface Data { registers: PdvRegister[]; devices: PdvDevice[]; pendingCodes: number; sessions: PdvCashSessionSummary[] }

const card = 'overflow-hidden rounded-3xl border border-gray-200/80 bg-white shadow-[0_1px_2px_rgba(16,24,40,0.04),0_8px_24px_-12px_rgba(16,24,40,0.12)]';
const btnPrimary = 'inline-flex items-center justify-center gap-2 rounded-2xl bg-emerald-600 px-4 py-2.5 text-sm font-semibold text-white shadow-sm transition hover:bg-emerald-700 disabled:cursor-not-allowed disabled:opacity-50';
const btnGhost = 'inline-flex items-center justify-center gap-1.5 rounded-xl border border-gray-200 bg-white px-3 py-2 text-xs font-semibold text-gray-700 transition hover:border-gray-300 hover:bg-gray-50 disabled:opacity-50';
const input = 'w-full rounded-xl border border-gray-200 bg-white px-3 py-2.5 text-sm text-gray-900 shadow-xs outline-none transition focus:border-emerald-500 focus:ring-4 focus:ring-emerald-500/15';

export function PdvRegistersPanel({ tenantId, canManage, repository = defaultRepository, notify, now = () => new Date(), pollMs = 4000 }: PdvRegistersPanelProps) {
  const [data, setData] = useState<Data | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [dialog, setDialog] = useState<Dialog>(null);
  const [showRevoked, setShowRevoked] = useState(false);

  const load = useCallback(async () => {
    try {
      const [registers, devs, sessions] = await Promise.all([
        repository.listRegisters(tenantId), repository.listDevices(tenantId), repository.listOpenSessions(tenantId),
      ]);
      setData({ registers, devices: devs.devices, pendingCodes: devs.pendingCodes, sessions });
      setError(null);
    } catch (e) {
      setError(toPdvError(e).message);
    }
  }, [repository, tenantId]);

  useEffect(() => { setData(null); void load(); }, [load]);

  const sessionByRegister = useMemo(() => new Map((data?.sessions ?? []).map(s => [s.register.id, s])), [data]);
  const activeDevices = (data?.devices ?? []).filter(d => !d.revokedAt);
  const revokedDevices = (data?.devices ?? []).filter(d => d.revokedAt);
  const activeRegisters = (data?.registers ?? []).filter(r => r.active);
  const nextNumber = Math.max(0, ...(data?.registers ?? []).map(r => r.number)) + 1;

  const fail = (title: string, e: unknown) => notify?.({ type: 'error', title, message: toPdvError(e).message });

  return (
    <section aria-labelledby="pdv-registers-title" className={card} data-testid="pdv-registers-panel">
      <div className="relative overflow-hidden bg-gradient-to-br from-slate-900 via-slate-800 to-emerald-900 px-5 py-6 text-white sm:px-7">
        <div aria-hidden className="pointer-events-none absolute -right-16 -top-20 h-56 w-56 rounded-full bg-emerald-400/20 blur-3xl" />
        <div aria-hidden className="pointer-events-none absolute -bottom-24 left-1/4 h-48 w-48 rounded-full bg-sky-400/10 blur-3xl" />
        <div className="relative flex flex-col gap-5 sm:flex-row sm:items-end sm:justify-between">
          <div className="max-w-xl">
            <p className="inline-flex items-center gap-1.5 rounded-full bg-white/10 px-2.5 py-1 text-[11px] font-semibold tracking-wide ring-1 ring-inset ring-white/15">
              <Sparkles className="h-3.5 w-3.5" /> PDV novo
            </p>
            <h3 tabIndex={-1} id="pdv-registers-title" className="mt-3 text-2xl font-bold tracking-tight">Caixas e aparelhos</h3>
            <p className="mt-1 text-sm text-slate-200/90">Cadastre seus caixas e conecte computadores, tablets ou celulares com um código de 8 letras — sem senha da loja no aparelho.</p>
          </div>
          {canManage && (
            <div className="flex flex-wrap gap-2 self-start">
              <button type="button" onClick={() => setDialog({ kind: 'register', register: null })} disabled={!data}
                className="inline-flex items-center gap-2 rounded-2xl bg-white/10 px-4 py-2.5 text-sm font-semibold text-white ring-1 ring-inset ring-white/20 transition hover:bg-white/15 disabled:opacity-50">
                <Plus className="h-4 w-4" /> Novo caixa
              </button>
              <button type="button" onClick={() => setDialog({ kind: 'pair', registerId: activeRegisters[0]?.id ?? null })} disabled={!data}
                className="inline-flex items-center gap-2 rounded-2xl bg-white px-4 py-2.5 text-sm font-semibold text-slate-900 shadow-lg shadow-black/20 transition hover:-translate-y-0.5 disabled:opacity-50">
                <Link2 className="h-4 w-4" /> Conectar aparelho
              </button>
            </div>
          )}
        </div>
        <dl className="relative mt-6 grid grid-cols-3 gap-2 sm:max-w-md">
          {[
            { k: 'Caixas ativos', v: activeRegisters.length, icon: <Store className="h-4 w-4" /> },
            { k: 'Aparelhos', v: activeDevices.length, icon: <MonitorSmartphone className="h-4 w-4" /> },
            { k: 'Abertos agora', v: data?.sessions.length ?? 0, icon: <Power className="h-4 w-4" /> },
          ].map(s => (
            <div key={s.k} className="rounded-2xl bg-white/10 px-3 py-2.5 ring-1 ring-inset ring-white/15 backdrop-blur-sm">
              <dt className="flex items-center gap-1.5 text-[11px] font-medium text-slate-200/80">{s.icon}{s.k}</dt>
              <dd className="mt-0.5 text-xl font-bold tabular-nums">{data ? s.v : '–'}</dd>
            </div>
          ))}
        </dl>
      </div>

      {error && (
        <div role="alert" className="m-5 flex items-center justify-between gap-3 rounded-2xl bg-rose-50 px-4 py-3 text-sm text-rose-800 ring-1 ring-inset ring-rose-200">
          <span>{error}</span>
          <button type="button" className={btnGhost} onClick={() => void load()}><RefreshCw className="h-3.5 w-3.5" /> Tentar de novo</button>
        </div>
      )}

      {/* Caixas */}
      <div className="px-5 pb-2 pt-5 sm:px-7">
        <h4 className="text-sm font-semibold text-gray-900">Caixas</h4>
        <p className="text-xs text-gray-500">Cada caixa abre uma sessão por vez, com o operador que entrou nele.</p>
      </div>
      <div className="grid gap-3 px-5 pb-5 sm:grid-cols-2 sm:px-7 xl:grid-cols-3">
        {!data && !error && [0, 1, 2].map(i => <div key={i} className="h-36 animate-pulse rounded-2xl bg-gray-100" />)}
        {data && data.registers.length === 0 && (
          <div className="col-span-full flex flex-col items-center rounded-2xl border border-dashed border-gray-300 px-6 py-10 text-center">
            <div className="flex h-12 w-12 items-center justify-center rounded-2xl bg-emerald-50 text-emerald-700"><Store className="h-6 w-6" /></div>
            <p className="mt-3 text-sm font-semibold text-gray-900">Nenhum caixa ainda</p>
            <p className="mt-1 max-w-sm text-xs text-gray-500">Crie o Caixa 1 para começar. Depois conecte o computador ou tablet do balcão a ele.</p>
            {canManage && <button type="button" className={`${btnPrimary} mt-4`} onClick={() => setDialog({ kind: 'register', register: null })}><Plus className="h-4 w-4" /> Criar Caixa 1</button>}
          </div>
        )}
        {data?.registers.map(r => {
          const s = sessionByRegister.get(r.id);
          return (
            <article key={r.id} data-testid={`register-${r.number}`}
              className={`group relative rounded-2xl border p-4 transition ${r.active ? 'border-gray-200 bg-white hover:border-emerald-300 hover:shadow-md' : 'border-dashed border-gray-200 bg-gray-50/70'}`}>
              <div className="flex items-start gap-3">
                <div className={`flex h-12 w-12 shrink-0 items-center justify-center rounded-2xl text-lg font-bold tabular-nums ${r.active ? (s ? 'bg-emerald-600 text-white shadow-sm shadow-emerald-600/30' : 'bg-slate-900 text-white') : 'bg-gray-200 text-gray-500'}`}>
                  {registerBadge(r.number)}
                </div>
                <div className="min-w-0 flex-1">
                  <p className={`truncate text-sm font-semibold ${r.active ? 'text-gray-900' : 'text-gray-500'}`}>{r.name}</p>
                  {!r.active ? <p className="mt-0.5 text-xs font-medium text-gray-500">Desativado</p>
                    : s ? <p className="mt-0.5 inline-flex items-center gap-1.5 text-xs font-medium text-emerald-700"><span className="h-2 w-2 animate-pulse rounded-full bg-emerald-500" />Aberto por {s.operatorName} · {timeLabel(s.openedAt)}</p>
                    : <p className="mt-0.5 text-xs text-gray-500">Livre</p>}
                </div>
                {canManage && (
                  <button type="button" aria-label={`Editar ${r.name}`} onClick={() => setDialog({ kind: 'register', register: r })}
                    className="rounded-xl p-2 text-gray-400 transition hover:bg-gray-100 hover:text-gray-700"><Pencil className="h-4 w-4" /></button>
                )}
              </div>
              <div className="mt-3 flex flex-wrap gap-1.5">
                <span className="inline-flex items-center gap-1 rounded-full bg-gray-100 px-2 py-0.5 text-[11px] font-medium text-gray-600"><Monitor className="h-3 w-3" />{r.devices} {r.devices === 1 ? 'aparelho' : 'aparelhos'}</span>
                {r.scaleEnabled && <span className="inline-flex items-center gap-1 rounded-full bg-amber-50 px-2 py-0.5 text-[11px] font-medium text-amber-800"><Scale className="h-3 w-3" />{SCALE_LABEL[r.scaleProtocol]}</span>}
                {r.customerDisplayEnabled && <span className="inline-flex items-center gap-1 rounded-full bg-sky-50 px-2 py-0.5 text-[11px] font-medium text-sky-800"><Tv className="h-3 w-3" />Tela do cliente</span>}
                {s && <span className="inline-flex items-center rounded-full bg-emerald-50 px-2 py-0.5 text-[11px] font-medium text-emerald-800">Fundo {formatBRL(s.openingFloat)}</span>}
              </div>
              {canManage && r.active && (
                <button type="button" className={`${btnGhost} mt-3 w-full`} onClick={() => setDialog({ kind: 'pair', registerId: r.id })}>
                  <Link2 className="h-3.5 w-3.5" /> Conectar aparelho neste caixa
                </button>
              )}
            </article>
          );
        })}
      </div>

      {/* Aparelhos */}
      <div className="border-t border-gray-100 px-5 pb-2 pt-5 sm:px-7">
        <div className="flex items-end justify-between gap-3">
          <div>
            <h4 className="text-sm font-semibold text-gray-900">Aparelhos conectados</h4>
            <p className="text-xs text-gray-500">Perdeu ou trocou um aparelho? Desconecte — ele para de funcionar na hora.</p>
          </div>
          {data && data.pendingCodes > 0 && <span className="rounded-full bg-amber-50 px-2.5 py-1 text-[11px] font-semibold text-amber-800 ring-1 ring-inset ring-amber-200">{data.pendingCodes} {data.pendingCodes === 1 ? 'código aguardando' : 'códigos aguardando'}</span>}
        </div>
      </div>
      <ul className="divide-y divide-gray-100 px-5 pb-3 sm:px-7" aria-label="Aparelhos">
        {data && activeDevices.length === 0 && <li className="py-6 text-center text-xs text-gray-500">Nenhum aparelho conectado ainda.</li>}
        {activeDevices.map(d => (
          <DeviceRow key={d.id} device={d} registers={activeRegisters} canManage={canManage} now={now()}
            onRevoke={() => setDialog({ kind: 'revoke', device: d })}
            onMove={async registerId => {
              try { await repository.setDeviceRegister(d.id, registerId); await load(); notify?.({ type: 'success', title: 'Aparelho atualizado' }); }
              catch (e) { fail('Não foi possível trocar o caixa', e); }
            }} />
        ))}
      </ul>
      {revokedDevices.length > 0 && (
        <div className="px-5 pb-5 sm:px-7">
          <button type="button" className="text-xs font-semibold text-gray-500 underline-offset-2 hover:underline" onClick={() => setShowRevoked(v => !v)}>
            {showRevoked ? 'Ocultar' : 'Ver'} desconectados ({revokedDevices.length})
          </button>
          {showRevoked && (
            <ul className="mt-2 divide-y divide-gray-100 rounded-2xl bg-gray-50 px-4">
              {revokedDevices.map(d => (
                <li key={d.id} className="flex items-center gap-3 py-2.5 text-xs text-gray-500">
                  <ShieldOff className="h-4 w-4" /> <span className="font-medium text-gray-700">{d.name}</span>
                  <span>· desconectado {seenLabel(d.revokedAt, now())}</span>
                </li>
              ))}
            </ul>
          )}
        </div>
      )}

      {dialog?.kind === 'register' && (
        <RegisterDialog register={dialog.register} suggestedNumber={nextNumber} onClose={() => setDialog(null)}
          onSave={async values => {
            try {
              await repository.saveRegister({ tenantId, id: dialog.register?.id ?? null, ...values });
              notify?.({ type: 'success', title: dialog.register ? 'Caixa atualizado' : 'Caixa criado', message: `${values.name} (nº ${values.number})` });
              setDialog(null); await load();
            } catch (e) { return toPdvError(e).message; }
            return null;
          }} />
      )}
      {dialog?.kind === 'pair' && (
        <PairDialog registers={activeRegisters} initialRegisterId={dialog.registerId} repository={repository} tenantId={tenantId} now={now} pollMs={pollMs}
          knownDeviceIds={activeDevices.map(d => d.id)}
          onClose={() => { setDialog(null); void load(); }} />
      )}
      {dialog?.kind === 'revoke' && (
        <Modal isOpen onClose={() => setDialog(null)} title="Desconectar aparelho?" size="sm"
          footer={<div className="flex justify-end gap-2">
            <button type="button" className={btnGhost} onClick={() => setDialog(null)}>Cancelar</button>
            <button type="button" className="inline-flex items-center gap-2 rounded-2xl bg-rose-600 px-4 py-2.5 text-sm font-semibold text-white hover:bg-rose-700"
              onClick={async () => {
                try { await repository.revokeDevice(dialog.device.id); notify?.({ type: 'success', title: 'Aparelho desconectado', message: dialog.device.name }); setDialog(null); await load(); }
                catch (e) { fail('Não foi possível desconectar', e); }
              }}><Unplug className="h-4 w-4" /> Desconectar</button>
          </div>}>
          <p className="text-sm text-gray-600"><strong className="text-gray-900">{dialog.device.name}</strong> sai do PDV na próxima ação e não volta sem um novo código. O histórico de vendas continua guardado.</p>
        </Modal>
      )}
    </section>
  );
}

function DeviceRow({ device: d, registers, canManage, now, onRevoke, onMove }: {
  device: PdvDevice; registers: PdvRegister[]; canManage: boolean; now: Date; onRevoke: () => void; onMove: (registerId: string | null) => void;
}) {
  const online = d.lastSeenAt && now.getTime() - new Date(d.lastSeenAt).getTime() < 5 * 60000;
  return (
    <li className="flex flex-col gap-3 py-3 sm:flex-row sm:items-center" data-testid={`device-${d.id}`}>
      <div className="flex min-w-0 flex-1 items-center gap-3">
        <div className={`relative flex h-10 w-10 shrink-0 items-center justify-center rounded-xl ${d.kind === 'POS' ? 'bg-slate-100 text-slate-700' : 'bg-sky-50 text-sky-700'}`}>
          {d.kind === 'POS' ? <Monitor className="h-5 w-5" /> : <Tv className="h-5 w-5" />}
          <span aria-hidden className={`absolute -bottom-0.5 -right-0.5 h-3 w-3 rounded-full ring-2 ring-white ${online ? 'bg-emerald-500' : 'bg-gray-300'}`} />
        </div>
        <div className="min-w-0">
          <p className="truncate text-sm font-semibold text-gray-900">{d.name}</p>
          <p className="text-xs text-gray-500">{d.kind === 'POS' ? 'PDV' : 'Tela do cliente'} · visto {seenLabel(d.lastSeenAt, now)}</p>
        </div>
      </div>
      <div className="flex items-center gap-2">
        <label className="sr-only" htmlFor={`dev-reg-${d.id}`}>Caixa do aparelho {d.name}</label>
        <select id={`dev-reg-${d.id}`} disabled={!canManage} value={d.registerId ?? ''} onChange={e => onMove(e.target.value || null)}
          className="rounded-xl border border-gray-200 bg-white px-2.5 py-2 text-xs font-medium text-gray-700 disabled:bg-gray-50">
          <option value="">Escolhe ao abrir</option>
          {registers.map(r => <option key={r.id} value={r.id}>Caixa {r.number} · {r.name}</option>)}
          {d.registerId && !registers.some(r => r.id === d.registerId) && <option value={d.registerId}>{d.registerName ?? 'Caixa desativado'}</option>}
        </select>
        {canManage && <button type="button" onClick={onRevoke} className="inline-flex items-center gap-1.5 rounded-xl px-3 py-2 text-xs font-semibold text-rose-700 transition hover:bg-rose-50"><Unplug className="h-3.5 w-3.5" /> Desconectar</button>}
      </div>
    </li>
  );
}

interface RegisterValues { number: number; name: string; active: boolean; scaleEnabled: boolean; scaleProtocol: ScaleProtocol; scaleBaud: number; customerDisplayEnabled: boolean }

function Toggle({ checked, onChange, label, hint, id }: { checked: boolean; onChange: (v: boolean) => void; label: string; hint?: string; id: string }) {
  return (
    <label htmlFor={id} className="flex cursor-pointer items-start justify-between gap-4 rounded-2xl border border-gray-200 px-4 py-3 transition hover:border-gray-300">
      <span><span className="block text-sm font-medium text-gray-900">{label}</span>{hint && <span className="block text-xs text-gray-500">{hint}</span>}</span>
      <span className="relative mt-0.5 inline-flex shrink-0">
        <input id={id} type="checkbox" role="switch" className="peer sr-only" checked={checked} onChange={e => onChange(e.target.checked)} />
        <span className="h-6 w-11 rounded-full bg-gray-200 transition peer-checked:bg-emerald-600 peer-focus-visible:ring-4 peer-focus-visible:ring-emerald-500/20" />
        <span className="absolute left-0.5 top-0.5 h-5 w-5 rounded-full bg-white shadow transition peer-checked:translate-x-5" />
      </span>
    </label>
  );
}

function RegisterDialog({ register, suggestedNumber, onClose, onSave }: {
  register: PdvRegister | null; suggestedNumber: number; onClose: () => void; onSave: (v: RegisterValues) => Promise<string | null>;
}) {
  const [v, setV] = useState<RegisterValues>(() => register
    ? { number: register.number, name: register.name, active: register.active, scaleEnabled: register.scaleEnabled, scaleProtocol: register.scaleProtocol, scaleBaud: register.scaleBaud, customerDisplayEnabled: register.customerDisplayEnabled }
    : { number: Math.min(suggestedNumber, 999), name: `Caixa ${Math.min(suggestedNumber, 999)}`, active: true, scaleEnabled: false, scaleProtocol: 'TOLEDO_PRT', scaleBaud: 9600, customerDisplayEnabled: false });
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const valid = Number.isInteger(v.number) && v.number >= 1 && v.number <= 999 && v.name.trim().length >= 1 && v.name.trim().length <= 40;
  const submit = async (e: React.FormEvent) => {
    e.preventDefault(); if (!valid || busy) return;
    setBusy(true); setErr(null);
    const msg = await onSave({ ...v, name: v.name.trim(), scaleProtocol: v.scaleEnabled ? v.scaleProtocol : 'NONE' });
    setBusy(false); if (msg) setErr(msg);
  };
  return (
    <Modal isOpen onClose={onClose} title={register ? `Editar ${register.name}` : 'Novo caixa'} description="O número aparece no cupom e nos relatórios." size="md">
      <form onSubmit={submit} className="space-y-4" aria-label="Dados do caixa">
        <div className="grid grid-cols-[110px_1fr] gap-3">
          <label className="block text-xs font-semibold text-gray-700">Número
            <input aria-label="Número do caixa" type="number" min={1} max={999} className={`${input} mt-1 tabular-nums`} value={Number.isNaN(v.number) ? '' : v.number}
              onChange={e => setV({ ...v, number: parseInt(e.target.value, 10) })} />
          </label>
          <label className="block text-xs font-semibold text-gray-700">Nome
            <input aria-label="Nome do caixa" maxLength={40} className={`${input} mt-1`} value={v.name} onChange={e => setV({ ...v, name: e.target.value })} placeholder="Ex.: Balcão" />
          </label>
        </div>
        <Toggle id="reg-scale" checked={v.scaleEnabled} onChange={x => setV({ ...v, scaleEnabled: x })} label="Balança neste caixa" hint="Chrome ou Edge no computador, pela porta serial/USB." />
        {v.scaleEnabled && (
          <div className="grid grid-cols-2 gap-3 rounded-2xl bg-amber-50/60 p-3 ring-1 ring-inset ring-amber-100">
            <label className="block text-xs font-semibold text-gray-700">Modelo
              <select aria-label="Modelo da balança" className={`${input} mt-1`} value={v.scaleProtocol} onChange={e => setV({ ...v, scaleProtocol: e.target.value as ScaleProtocol })}>
                {(['TOLEDO_PRT', 'FILIZOLA', 'ELGIN_DP'] as const).map(p => <option key={p} value={p}>{SCALE_LABEL[p]}</option>)}
              </select>
            </label>
            <label className="block text-xs font-semibold text-gray-700">Velocidade (baud)
              <select aria-label="Velocidade da balança" className={`${input} mt-1`} value={v.scaleBaud} onChange={e => setV({ ...v, scaleBaud: Number(e.target.value) })}>
                {SCALE_BAUDS.map(b => <option key={b} value={b}>{b}</option>)}
              </select>
            </label>
          </div>
        )}
        <Toggle id="reg-display" checked={v.customerDisplayEnabled} onChange={x => setV({ ...v, customerDisplayEnabled: x })} label="Tela do cliente" hint="Monitor, tablet ou TV virado para o cliente mostra itens e total." />
        {register && <Toggle id="reg-active" checked={v.active} onChange={x => setV({ ...v, active: x })} label="Caixa ativo" hint="Desativar não apaga nada: some da lista de abertura e pode ser reativado." />}
        {err && <p role="alert" className="rounded-xl bg-rose-50 px-3 py-2 text-xs font-medium text-rose-800">{err}</p>}
        <div className="flex justify-end gap-2 pt-1">
          <button type="button" className={btnGhost} onClick={onClose}>Cancelar</button>
          <button type="submit" className={btnPrimary} disabled={!valid || busy}>{busy ? 'Salvando…' : register ? 'Salvar' : 'Criar caixa'}</button>
        </div>
      </form>
    </Modal>
  );
}

function PairDialog({ registers, initialRegisterId, repository, tenantId, now, pollMs, knownDeviceIds, onClose }: {
  registers: PdvRegister[]; initialRegisterId: string | null; repository: PdvRegistersRepository; tenantId: string; now: () => Date; pollMs: number;
  knownDeviceIds: string[]; onClose: () => void;
}) {
  const [kind, setKind] = useState<DeviceKind>('POS');
  const [registerId, setRegisterId] = useState<string>(initialRegisterId ?? '');
  const [name, setName] = useState('');
  const [code, setCode] = useState<PairingCode | null>(null);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [left, setLeft] = useState(0);
  const [paired, setPaired] = useState<PdvDevice | null>(null);
  const [copied, setCopied] = useState(false);

  useEffect(() => {
    if (!code || paired) return;
    const tick = () => setLeft(secondsLeft(code.expiresAt, now()));
    tick();
    const t = setInterval(tick, 1000);
    const p = setInterval(async () => {
      try {
        const { devices } = await repository.listDevices(tenantId);
        const fresh = devices.find(d => !d.revokedAt && !knownDeviceIds.includes(d.id));
        if (fresh) setPaired(fresh);
      } catch { /* tenta de novo no próximo ciclo */ }
    }, pollMs);
    return () => { clearInterval(t); clearInterval(p); };
  }, [code, paired, now, repository, tenantId, pollMs, knownDeviceIds]);

  const generate = async () => {
    setBusy(true); setErr(null); setCopied(false);
    try { setCode(await repository.createPairingCode(tenantId, kind, registerId || null, name)); }
    catch (e) { setErr(toPdvError(e).message); }
    setBusy(false);
  };
  const expired = code && left === 0;

  return (
    <Modal isOpen onClose={onClose} title={paired ? 'Aparelho conectado' : code ? 'Digite este código no aparelho' : 'Conectar aparelho'} size="md">
      {paired ? (
        <div className="flex flex-col items-center py-4 text-center" data-testid="pair-success">
          <div className="flex h-16 w-16 items-center justify-center rounded-full bg-emerald-50 text-emerald-600 ring-8 ring-emerald-50/50"><CheckCircle2 className="h-9 w-9" /></div>
          <p className="mt-4 text-lg font-bold text-gray-900">{paired.name} está pronto</p>
          <p className="mt-1 text-sm text-gray-500">{paired.registerName ? `Ligado ao ${paired.registerName}. ` : ''}O operador já pode entrar com o próprio usuário.</p>
          <button type="button" className={`${btnPrimary} mt-6`} onClick={onClose}>Concluir</button>
        </div>
      ) : code ? (
        <div className="space-y-5" data-testid="pair-code">
          <ol className="space-y-1.5 text-sm text-gray-600">
            <li><span className="mr-2 inline-flex h-5 w-5 items-center justify-center rounded-full bg-slate-900 text-[11px] font-bold text-white">1</span>No aparelho, abra <strong className="font-semibold text-gray-900">{pdvDeviceUrl().replace(/^https?:\/\//, '')}</strong></li>
            <li><span className="mr-2 inline-flex h-5 w-5 items-center justify-center rounded-full bg-slate-900 text-[11px] font-bold text-white">2</span>Digite o código abaixo</li>
          </ol>
          <div className={`relative rounded-3xl px-4 py-7 text-center ${expired ? 'bg-gray-100' : 'bg-gradient-to-br from-slate-900 to-slate-800'}`}>
            <p aria-label="Código de pareamento" className={`font-mono text-4xl font-bold tracking-[0.25em] sm:text-5xl ${expired ? 'text-gray-400 line-through' : 'text-white'}`}>{formatPairingCode(code.code)}</p>
            <p className={`mt-3 text-xs font-medium ${expired ? 'text-gray-500' : 'text-slate-300'}`}>
              {expired ? 'Código expirado' : <>Vale por <span className="tabular-nums">{mmss(left)}</span> · uso único</>}
            </p>
            {!expired && (
              <button type="button" onClick={() => { void navigator.clipboard?.writeText(code.code); setCopied(true); }}
                className="absolute right-3 top-3 rounded-xl bg-white/10 p-2 text-white/80 transition hover:bg-white/20" aria-label="Copiar código">
                {copied ? <CheckCircle2 className="h-4 w-4" /> : <Copy className="h-4 w-4" />}
              </button>
            )}
          </div>
          {!expired && <p className="flex items-center justify-center gap-2 text-xs text-gray-500"><span className="h-2 w-2 animate-pulse rounded-full bg-emerald-500" />Aguardando o aparelho…</p>}
          <div className="flex justify-between gap-2">
            <button type="button" className={btnGhost} onClick={onClose}><X className="h-3.5 w-3.5" /> Fechar</button>
            <button type="button" className={btnGhost} onClick={generate} disabled={busy}><RefreshCw className="h-3.5 w-3.5" /> Gerar outro código</button>
          </div>
        </div>
      ) : (
        <div className="space-y-4">
          <div role="radiogroup" aria-label="Tipo de aparelho" className="grid grid-cols-2 gap-2">
            {([['POS', 'PDV (frente de caixa)', 'Computador, tablet ou celular do operador', <Monitor key="m" className="h-5 w-5" />],
               ['CUSTOMER_DISPLAY', 'Tela do cliente', 'Monitor ou TV virado para o cliente', <Tv key="t" className="h-5 w-5" />]] as const).map(([k, t, h, icon]) => (
              <button key={k} type="button" role="radio" aria-checked={kind === k} onClick={() => setKind(k)}
                className={`rounded-2xl border p-3 text-left transition ${kind === k ? 'border-emerald-500 bg-emerald-50/60 ring-4 ring-emerald-500/10' : 'border-gray-200 hover:border-gray-300'}`}>
                <span className={kind === k ? 'text-emerald-700' : 'text-gray-500'}>{icon}</span>
                <span className="mt-2 block text-sm font-semibold text-gray-900">{t}</span>
                <span className="block text-xs text-gray-500">{h}</span>
              </button>
            ))}
          </div>
          <label className="block text-xs font-semibold text-gray-700">Caixa
            <select aria-label="Caixa do aparelho" className={`${input} mt-1`} value={registerId} onChange={e => setRegisterId(e.target.value)}>
              {kind === 'POS' && <option value="">O operador escolhe ao abrir</option>}
              {registers.map(r => <option key={r.id} value={r.id}>Caixa {r.number} · {r.name}</option>)}
            </select>
          </label>
          <label className="block text-xs font-semibold text-gray-700">Nome do aparelho <span className="font-normal text-gray-400">(opcional)</span>
            <input aria-label="Nome do aparelho" maxLength={40} className={`${input} mt-1`} value={name} onChange={e => setName(e.target.value)} placeholder={kind === 'POS' ? 'Ex.: Computador do balcão' : 'Ex.: TV do balcão'} />
          </label>
          {kind === 'CUSTOMER_DISPLAY' && !registerId && <p className="text-xs text-amber-700">Escolha o caixa que esta tela acompanha.</p>}
          {err && <p role="alert" className="rounded-xl bg-rose-50 px-3 py-2 text-xs font-medium text-rose-800">{err}</p>}
          <div className="flex justify-end gap-2">
            <button type="button" className={btnGhost} onClick={onClose}>Cancelar</button>
            <button type="button" className={btnPrimary} onClick={generate} disabled={busy || (kind === 'CUSTOMER_DISPLAY' && !registerId)}>
              {busy ? 'Gerando…' : 'Gerar código'}
            </button>
          </div>
        </div>
      )}
    </Modal>
  );
}
