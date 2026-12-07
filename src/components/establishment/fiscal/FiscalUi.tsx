import React, { useState } from 'react';
import { AlertTriangle, CheckCircle2, Clock3, ExternalLink, FileText, Info, KeyRound, Loader2, QrCode, ShieldCheck, Trash2, XCircle, Ban, CloudOff } from 'lucide-react';
import type { PublicFiscalDocument } from '../../../lib/fiscal/fiscalRepository';

export const Switch: React.FC<{ checked: boolean; onChange: (v: boolean) => void; label: string; disabled?: boolean }> = ({ checked, onChange, label, disabled }) => (
  <button type="button" role="switch" aria-checked={checked} aria-label={label} disabled={disabled} className="nf-switch" onClick={() => onChange(!checked)} />
);

export function Seg<T extends string>({ value, options, onChange, label }: { value: T; options: { value: T; label: string }[]; onChange: (v: T) => void; label: string }) {
  return (
    <div className="nf-seg" role="group" aria-label={label}>
      {options.map(o => <button key={o.value} type="button" aria-pressed={value === o.value} onClick={() => onChange(o.value)}>{o.label}</button>)}
    </div>
  );
}

export const Tick: React.FC<{ checked: boolean; onChange: (v: boolean) => void; title: string; children?: React.ReactNode }> = ({ checked, onChange, title, children }) => (
  <label className="nf-tick" data-on={checked}>
    <input type="checkbox" checked={checked} onChange={e => onChange(e.target.checked)} />
    <span><span className="block font-bold text-[14.5px]">{title}</span>{children && <span className="block text-[13px] text-slate-500 mt-1 leading-relaxed">{children}</span>}</span>
  </label>
);

const NOTE_ICON = { info: Info, warn: AlertTriangle, ok: CheckCircle2, bad: XCircle } as const;
export const Note: React.FC<{ tone?: keyof typeof NOTE_ICON; children: React.ReactNode; className?: string }> = ({ tone = 'info', children, className = '' }) => {
  const Icon = NOTE_ICON[tone];
  return <div className={`nf-note ${className}`} data-tone={tone}><Icon className="w-5 h-5 shrink-0 mt-0.5" /><div>{children}</div></div>;
};

export const ExtLink: React.FC<{ href: string; children: React.ReactNode }> = ({ href, children }) => (
  <a className="nf-link" href={href} target="_blank" rel="noopener noreferrer">{children}<ExternalLink className="w-3.5 h-3.5" /></a>
);

const fmtDate = (iso?: string | null) => (iso ? new Date(iso).toLocaleDateString('pt-BR', { timeZone: 'America/Sao_Paulo' }) : '');

/** Campo de token: depois de salvo, só mostra os 4 últimos caracteres. O token nunca volta para o navegador. */
export const TokenCard: React.FC<{
  title: string; subtitle: string; hint: string | null; connectedAt: string | null; badge: React.ReactNode;
  onSave: (token: string) => Promise<void>; onRemove: () => Promise<void>; disabled?: boolean;
}> = ({ title, subtitle, hint, connectedAt, badge, onSave, onRemove, disabled }) => {
  const [editing, setEditing] = useState(!connectedAt);
  const [value, setValue] = useState('');
  const [busy, setBusy] = useState<'save' | 'remove' | null>(null);
  const [error, setError] = useState<string | null>(null);
  const connected = !!connectedAt && !editing;
  const save = async () => {
    setBusy('save'); setError(null);
    try { await onSave(value.trim()); setValue(''); setEditing(false); }
    catch (e: any) { setError(e?.message || 'Não foi possível conectar.'); }
    finally { setBusy(null); }
  };
  return (
    <div className="nf-token" data-connected={connected}>
      <div className="flex items-start justify-between gap-3">
        <div className="flex items-start gap-3">
          <div className={`w-10 h-10 rounded-xl grid place-items-center ${connected ? 'bg-green-100 text-green-700' : 'bg-slate-100 text-slate-600'}`}>{connected ? <ShieldCheck className="w-5 h-5" /> : <KeyRound className="w-5 h-5" />}</div>
          <div><div className="font-bold">{title}</div><div className="text-[13px] text-slate-500">{subtitle}</div></div>
        </div>
        {badge}
      </div>
      {connected ? (
        <div className="mt-4 flex flex-wrap items-center justify-between gap-3">
          <div className="text-[13.5px] text-slate-600">Conectado <span className="nf-mono font-bold text-slate-900">•••• {hint}</span> desde {fmtDate(connectedAt)}. Guardado cifrado: nem nós conseguimos ver.</div>
          <div className="flex gap-2">
            <button type="button" className="nf-btn nf-btn-soft h-9 px-3 text-[13px]" onClick={() => setEditing(true)} disabled={disabled}>Trocar</button>
            <button type="button" className="nf-btn nf-btn-danger h-9 px-3 text-[13px]" disabled={disabled || busy !== null} aria-label={`Remover ${title}`}
              onClick={async () => { setBusy('remove'); try { await onRemove(); setEditing(true); } catch (e: any) { setError(e?.message || 'Não foi possível remover.'); } finally { setBusy(null); } }}>
              {busy === 'remove' ? <Loader2 className="w-4 h-4 nf-spin" /> : <Trash2 className="w-4 h-4" />}
            </button>
          </div>
        </div>
      ) : (
        <div className="mt-4 flex flex-col sm:flex-row gap-2">
          <input className="nf-input nf-mono" type="password" autoComplete="off" spellCheck={false} placeholder="Cole o token aqui" aria-label={title}
            value={value} onChange={e => setValue(e.target.value)} aria-invalid={!!error} disabled={disabled} />
          <button type="button" className="nf-btn nf-btn-dark" onClick={save} disabled={disabled || busy !== null || value.trim().length < 8}>
            {busy === 'save' ? <><Loader2 className="w-4 h-4 nf-spin" /> Verificando…</> : 'Conectar'}
          </button>
          {connectedAt && <button type="button" className="nf-btn nf-btn-ghost" onClick={() => { setEditing(false); setValue(''); setError(null); }}>Cancelar</button>}
        </div>
      )}
      {error && <p className="text-[13px] text-red-700 mt-2 font-semibold" role="alert">{error}</p>}
    </div>
  );
};

const DOC_META: Record<string, { icon: React.ElementType; title: string; tone: string }> = {
  pending: { icon: Loader2, title: 'Enviando a nota…', tone: 'text-slate-600' },
  processing: { icon: Loader2, title: 'A Sefaz está analisando a nota…', tone: 'text-slate-600' },
  authorized: { icon: CheckCircle2, title: 'Nota autorizada', tone: 'text-green-700' },
  rejected: { icon: XCircle, title: 'A nota não foi aceita', tone: 'text-red-700' },
  error: { icon: XCircle, title: 'Não deu para emitir', tone: 'text-red-700' },
  queued: { icon: CloudOff, title: 'Na fila: vamos tentar de novo sozinhos', tone: 'text-amber-700' },
  cancelled: { icon: Ban, title: 'Nota cancelada', tone: 'text-slate-600' },
};

export const DocCard: React.FC<{ doc: PublicFiscalDocument; compact?: boolean; actions?: React.ReactNode }> = ({ doc, compact, actions }) => {
  const meta = DOC_META[doc.status] || DOC_META.pending;
  const Icon = meta.icon;
  const spinning = doc.status === 'pending' || doc.status === 'processing';
  return (
    <div className="nf-doc" data-status={doc.status} aria-live="polite">
      <div className="flex items-start gap-3">
        <div className={`w-11 h-11 rounded-2xl grid place-items-center bg-white border border-slate-100 shadow-sm ${meta.tone}`}><Icon className={`w-6 h-6 ${spinning ? 'nf-spin' : ''}`} /></div>
        <div className="min-w-0 flex-1">
          <div className={`font-extrabold text-[16px] ${meta.tone}`}>{meta.title}</div>
          <div className="text-[13px] text-slate-500 mt-0.5 flex flex-wrap gap-x-3">
            {doc.numero && <span>NFC-e nº {doc.numero}{doc.serie ? ` · série ${doc.serie}` : ''}</span>}
            {doc.environment === 'homologacao' && <span className="font-bold text-blue-700">Teste (sem valor fiscal)</span>}
            {doc.cpf_masked && <span>CPF {doc.cpf_masked}</span>}
            {doc.status === 'queued' && doc.next_attempt_at && <span className="inline-flex items-center gap-1"><Clock3 className="w-3.5 h-3.5" />próxima tentativa às {new Date(doc.next_attempt_at).toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit', timeZone: 'America/Sao_Paulo' })}</span>}
          </div>
          {doc.friendly_message && !compact && <p className="text-[14px] text-slate-700 mt-2 leading-relaxed">{doc.friendly_message}</p>}
          {doc.friendly_message && compact && <p className="text-[13px] text-slate-700 mt-1.5 leading-snug">{doc.friendly_message}</p>}
        </div>
      </div>
      {(doc.danfe_url || doc.qrcode_url || doc.xml_url || actions) && (
        <div className="mt-4 flex flex-wrap gap-2">
          {doc.danfe_url && <a className="nf-btn nf-btn-primary h-10" href={doc.danfe_url} target="_blank" rel="noopener noreferrer"><FileText className="w-4 h-4" />Ver nota (DANFE)</a>}
          {doc.qrcode_url && <a className="nf-btn nf-btn-soft h-10" href={doc.qrcode_url} target="_blank" rel="noopener noreferrer"><QrCode className="w-4 h-4" />Consulta QR</a>}
          {doc.xml_url && !compact && <a className="nf-btn nf-btn-ghost h-10" href={doc.xml_url} target="_blank" rel="noopener noreferrer">XML</a>}
          {actions}
        </div>
      )}
    </div>
  );
};
