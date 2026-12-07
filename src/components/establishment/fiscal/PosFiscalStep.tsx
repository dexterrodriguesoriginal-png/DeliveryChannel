import React, { useCallback, useEffect, useRef, useState } from 'react';
import { Ban, CheckCircle2, FileText, Loader2, RefreshCw, Smartphone, X } from 'lucide-react';
import { formatBRL } from '../../../lib/pricing/money';
import { fiscalRepository, type FiscalPosState, type PublicFiscalDocument } from '../../../lib/fiscal/fiscalRepository';
import { DocCard, Note } from './FiscalUi';
import './fiscal.css';

export interface PosFiscalSale { id: string; totalAmount: number; paymentStatus?: string | null; paymentMethod?: string | null }
type Repo = Pick<typeof fiscalRepository, 'emit' | 'status' | 'cancel'>;

export const CANCEL_WINDOW_MS = 30 * 60_000;
const cancelDeadline = (doc: PublicFiscalDocument) => new Date(doc.authorized_at || doc.created_at).getTime() + CANCEL_WINDOW_MS;

/** Etapa da nota fiscal depois da venda no PDV. A venda já está salva: nada aqui pode perdê-la. */
export const PosFiscalStep: React.FC<{
  tenantId: string;
  sale: PosFiscalSale;
  pos: FiscalPosState;
  cpf?: string | null;
  repo?: Repo;
  now?: () => number;
  pollMs?: number;
  onConfirmPix?: (orderId: string) => Promise<void>;
  onNewSale: () => void;
  onClose: () => void;
}> = ({ tenantId, sale, pos, cpf, repo = fiscalRepository, now = Date.now, pollMs = 2500, onConfirmPix, onNewSale, onClose }) => {
  const [doc, setDoc] = useState<PublicFiscalDocument | null>(null);
  const [phase, setPhase] = useState<'idle' | 'emitting' | 'pix' | 'error'>(sale.paymentStatus && sale.paymentStatus !== 'PAID' ? 'pix' : 'idle');
  const [error, setError] = useState<string | null>(null);
  const [cancelOpen, setCancelOpen] = useState(false);
  const [reason, setReason] = useState('');
  const [cancelBusy, setCancelBusy] = useState(false);
  const [pixBusy, setPixBusy] = useState(false);
  const polls = useRef(0);
  const alive = useRef(true);
  useEffect(() => () => { alive.current = false; }, []);

  const emit = useCallback(async () => {
    setPhase('emitting'); setError(null);
    try {
      const d = await repo.emit(tenantId, sale.id, cpf || undefined);
      if (!alive.current) return;
      polls.current = 0; setDoc(d); setPhase('idle');
    } catch (e: any) {
      if (!alive.current) return;
      if (e?.code === 'PAYMENT_PENDING') { setPhase('pix'); return; }
      setError(e?.message || 'Não foi possível emitir agora.'); setPhase('error');
    }
  }, [repo, tenantId, sale.id, cpf]);

  useEffect(() => { if (phase === 'idle' && !doc && pos.auto_emit && (!sale.paymentStatus || sale.paymentStatus === 'PAID')) void emit(); }, []); // eslint-disable-line react-hooks/exhaustive-deps

  // Acompanha a nota enquanto a Sefaz analisa ou enquanto ela está na fila de reenvio.
  useEffect(() => {
    if (!doc || !['pending', 'processing', 'queued'].includes(doc.status) || polls.current >= 20) return;
    const wait = doc.status === 'queued' && doc.next_attempt_at ? Math.min(30_000, Math.max(pollMs * 2, new Date(doc.next_attempt_at).getTime() - now() + 500)) : pollMs;
    const t = setTimeout(async () => {
      polls.current += 1;
      try { const d = await repo.status(tenantId, doc.id); if (alive.current) setDoc(d); } catch { /* segue tentando no próximo ciclo */ }
    }, wait);
    return () => clearTimeout(t);
  }, [doc, repo, tenantId, pollMs, now]);

  const canCancel = doc?.status === 'authorized' && now() < cancelDeadline(doc);
  const minutesLeft = doc ? Math.max(0, Math.ceil((cancelDeadline(doc) - now()) / 60_000)) : 0;

  return (
    <div className="nf-root absolute inset-0 z-20 bg-white/80 backdrop-blur-md grid place-items-center p-4 overflow-y-auto" role="dialog" aria-modal="true" aria-label="Venda registrada">
      <div className="nf-card w-full max-w-[520px] p-6 nf-panel">
        <div className="flex items-start justify-between gap-3">
          <div className="flex items-center gap-3">
            <div className="w-12 h-12 rounded-2xl bg-green-600 text-white grid place-items-center nf-pop-in"><CheckCircle2 className="w-7 h-7" /></div>
            <div><div className="font-extrabold text-[18px]">Venda registrada</div><div className="text-[13.5px] text-slate-500">{formatBRL(sale.totalAmount)} · a venda está salva</div></div>
          </div>
          <button type="button" className="nf-btn nf-btn-ghost h-9 w-9 p-0" onClick={onClose} aria-label="Fechar"><X className="w-5 h-5" /></button>
        </div>

        <div className="mt-5 grid gap-3">
          <div className="flex items-center justify-between">
            <div className="nf-kicker flex items-center gap-1.5"><FileText className="w-3.5 h-3.5" />Nota fiscal (NFC-e)</div>
            {pos.environment === 'homologacao' && <span className="nf-pill" data-tone="blue">Modo teste</span>}
          </div>

          {phase === 'pix' && (
            <div className="nf-doc" data-status="queued">
              <div className="flex items-start gap-3">
                <div className="w-11 h-11 rounded-2xl bg-white border border-slate-100 grid place-items-center text-amber-700"><Smartphone className="w-6 h-6" /></div>
                <div><div className="font-extrabold text-amber-800">Confirme o Pix para emitir a nota</div>
                  <p className="text-[13.5px] text-slate-600 mt-1">A nota só sai depois que o pagamento entra. Confira o Pix no app do banco.</p></div>
              </div>
              {onConfirmPix && (
                <button type="button" className="nf-btn nf-btn-primary mt-4 w-full" disabled={pixBusy} onClick={async () => {
                  setPixBusy(true); setError(null);
                  try { await onConfirmPix(sale.id); setPhase('idle'); await emit(); }
                  catch (e: any) { setError(e?.message || 'Não foi possível confirmar o Pix.'); }
                  finally { if (alive.current) setPixBusy(false); }
                }}>{pixBusy ? <Loader2 className="w-4 h-4 nf-spin" /> : <CheckCircle2 className="w-4 h-4" />}Pix recebido — emitir nota</button>
              )}
            </div>
          )}

          {phase === 'emitting' && !doc && <DocCard doc={{ id: '-', status: 'pending', environment: pos.environment, friendly_message: 'Enviando para a Sefaz. Leva poucos segundos.' } as PublicFiscalDocument} compact />}

          {phase === 'idle' && !doc && !pos.auto_emit && (
            <button type="button" className="nf-btn nf-btn-primary h-12 w-full text-[15px]" onClick={() => void emit()}><FileText className="w-5 h-5" />Emitir nota fiscal{cpf ? ' com CPF' : ''}</button>
          )}

          {doc && (
            <DocCard doc={doc} compact actions={<>
              {(doc.status === 'rejected' || doc.status === 'error') && <button type="button" className="nf-btn nf-btn-soft h-10" onClick={() => void emit()}><RefreshCw className="w-4 h-4" />Tentar de novo</button>}
              {canCancel && !cancelOpen && <button type="button" className="nf-btn nf-btn-ghost h-10" onClick={() => setCancelOpen(true)}><Ban className="w-4 h-4" />Cancelar nota</button>}
            </>} />
          )}

          {doc?.status === 'queued' && <Note tone="warn">A Sefaz ou o emissor está fora do ar agora. A venda está salva e a nota sai sozinha assim que voltar. Pode seguir vendendo.</Note>}

          {cancelOpen && doc && (
            <div className="rounded-[18px] border border-slate-200 p-4 grid gap-2">
              <label className="nf-label" htmlFor="nf-cancel-reason">Motivo do cancelamento <span className="font-normal text-slate-400">(mín. 15 letras · faltam {minutesLeft} min para o prazo)</span></label>
              <input id="nf-cancel-reason" className="nf-input" maxLength={255} placeholder="Ex.: cliente desistiu da compra no caixa" value={reason} onChange={e => setReason(e.target.value)} />
              <div className="flex justify-end gap-2">
                <button type="button" className="nf-btn nf-btn-ghost h-10" onClick={() => setCancelOpen(false)}>Voltar</button>
                <button type="button" className="nf-btn nf-btn-danger h-10" disabled={reason.trim().length < 15 || cancelBusy} onClick={async () => {
                  setCancelBusy(true); setError(null);
                  try { setDoc(await repo.cancel(tenantId, doc.id, reason.trim())); setCancelOpen(false); }
                  catch (e: any) { setError(e?.message || 'Não foi possível cancelar.'); }
                  finally { setCancelBusy(false); }
                }}>{cancelBusy ? <Loader2 className="w-4 h-4 nf-spin" /> : <Ban className="w-4 h-4" />}Confirmar cancelamento</button>
              </div>
            </div>
          )}

          {error && <Note tone="bad">{error} {phase === 'error' && <button type="button" className="underline font-bold ml-1" onClick={() => void emit()}>Tentar de novo</button>}</Note>}
        </div>

        <div className="mt-6 flex gap-2">
          <button type="button" className="nf-btn nf-btn-primary flex-1 h-12" onClick={onNewSale}>Nova venda</button>
          <button type="button" className="nf-btn nf-btn-soft h-12" onClick={onClose}>Fechar caixa</button>
        </div>
      </div>
    </div>
  );
};
