import React, { useEffect, useRef, useState } from 'react';
import { QRCodeSVG } from 'qrcode.react';
import type { OnlinePayment, OnlineProvider } from '../../repositories/paymentRepository';
import type { PdvSaleSummary } from '../../repositories/pdvSaleRepository';
import { formatBRL } from '../pdvErrors';
import { pixState, pollPix, maskDocument, validDocument } from './pix';
import { pixApi } from './pixRepository';
import { useCheckoutDialog } from './useCheckoutDialog';

export type PixAttempt = { sale: PdvSaleSummary; provider?: OnlineProvider; taxId?: string };
type Props = {
  display?: (pix?: import('../display/state').Pix) => void;
  attempt: PixAttempt;
  store: string;
  slug: string;
  token: string;
  online: boolean;
  volume?: number;
  paid: (id: string) => void;
  leave: (renew: boolean) => void;
};

export function PixPanel({ display, attempt, store, slug, token, online, volume, paid, leave }: Props) {
  const { sale } = attempt,
    id = sale.order_id;
  const [payment, set] = useState<OnlinePayment | null>(null);
  const [error, warn] = useState('');
  const [now, time] = useState(Date.now);
  const [copy, label] = useState('Copiar código');
  const [busy, lock] = useState(false);
  const [retry, refresh] = useState(0);
  const [taxId, documentId] = useState(attempt.taxId ?? '');
  const [needDoc, requireDoc] = useState(false);
  const state = pixState(payment, now);
  useEffect(() => {
    display?.(payment?.brcode && ['waiting','paid','expired'].includes(state) ? {
      brcode: payment.brcode, amount: sale.total_amount, expires_at: payment.expiresAt ?? null,
      status: state === 'paid' ? 'PAID' : state === 'expired' ? 'EXPIRED' : 'PENDING'
    } : undefined);
    return () => display?.(undefined);
  }, [display, state, payment?.brcode, payment?.expiresAt, sale.total_amount]);
  const dialog = useCheckoutDialog((e) => e.key === 'Escape' || e.key === 'F5');
  const finish = useRef(paid);
  finish.current = paid;
  const expired = useRef(false);
  const [slow, setSlow] = useState(false);
  const [voided, markVoid] = useState(false);
  const remaining = Math.max(0, Math.ceil((Date.parse(payment?.expiresAt ?? '') - now) / 1000));
  useEffect(() => {
    if (!online || busy || voided || state === 'paid' || state === 'expired' || state === 'cancelled') return;
    setSlow(false);
    const timeout = setTimeout(() => setSlow(true), 45000);
    let live = true,
      stop = () => {};
    async function read(initial = false) {
      try {
        let p = await pixApi.charge(id);
        if (!live) return;
        if (initial && (!p || p.status === 'creating')) {
          const provider = p?.provider ?? attempt.provider ?? (await pixApi.provider(slug));
          if (!provider) throw Error();
          if (provider === 'pagbank' && !validDocument(taxId)) {
            requireDoc(true);
            return;
          }
          if (!live) return;
          p = await pixApi.charge(id, provider, provider === 'pagbank' ? taxId : undefined);
        }
        if (!p) throw Error();
        if (live) {
          set(p);
          requireDoc(false);
          warn('');
        }
      } catch {
        if (live) warn('Não foi possível consultar ou gerar o PIX. Confira a conexão e a conta da loja.');
        throw Error();
      }
    }
    void read(true)
      .catch(() => {})
      .then(() => {
        if (live) stop = pollPix(() => read());
      });
    return () => {
      live = false;
      clearTimeout(timeout);
      stop();
    };
  }, [id, online, busy, retry, voided, state === 'paid', state === 'expired', state === 'cancelled']);
  useEffect(() => {
    const timer = setInterval(() => time(Date.now()), 1000);
    return () => clearInterval(timer);
  }, []);
  useEffect(() => {
    if (state !== 'paid' || !payment) return;
    if (volume && window.AudioContext) {
      try {
        const audio = new AudioContext();
        const tone = audio.createOscillator();
        const gain = audio.createGain();
        tone.connect(gain).connect(audio.destination);
        gain.gain.value = volume / 500;
        gain.gain.exponentialRampToValueAtTime(0.001, audio.currentTime + 0.35);
        tone.frequency.value = 880;
        tone.onended = () => void audio.close();
        tone.start();
        tone.stop(audio.currentTime + 0.35);
      } catch {
        /* A confirmação visual independe da permissão de áudio. */
      }
    }
    const timer = setTimeout(() => finish.current(payment.id), 1100);
    return () => clearTimeout(timer);
  }, [state, payment?.id]);
  async function cancel(expire = false) {
    lock(true);
    try {
      await pixApi.cancel(token, id, expire ? 'Expirado' : 'Cancelado pelo operador');
      markVoid(true);
      warn('');
      if (!expire) leave(false);
    } catch {
      try {
        const p = await pixApi.charge(id);
        if (p?.status === 'paid') {
          set(p);
          return;
        }
      } catch {
        /* O operador pode repetir sem liberar a venda. */
      }
      warn('Não foi possível cancelar. Confira o recebimento antes de tentar de novo.');
    } finally {
      lock(false);
    }
  }
  useEffect(() => {
    if (online && state === 'expired' && !expired.current) {
      expired.current = true;
      void cancel(true);
    }
  }, [state, online]);
  async function confirm() {
    if (!window.confirm('Conferiu o valor no app do banco?')) return;
    lock(true);
    try {
      await pixApi.confirm(id);
      set(await pixApi.charge(id));
    } catch {
      warn('Não foi possível confirmar. Confira a permissão de recebimento.');
    } finally {
      lock(false);
    }
  }
  const settled = state === 'paid';
  const ended = voided || state === 'cancelled';
  const status = () => {
    if (settled) return '✓ PIX recebido';
    if (!online) return 'Sem conexão. Reconecte para continuar.';
    if (state === 'expired') return 'PIX expirado';
    if (ended) return 'PIX cancelado';
    if (state === 'failed') return 'Falha no provedor';
    if (needDoc) return 'Identifique o pagador';
    if (state === 'waiting') return 'Aguardando pagamento…';
    return error ? 'PIX indisponível' : 'Gerando PIX…';
  };
  return (
    <dialog
      ref={dialog}
      className="pdv-pay pix-panel"
      aria-label="Pagamento via PIX"
      onCancel={(e) => e.preventDefault()}
    >
      <div className="pix-body">
        <span>
          {store} · Pedido nº {sale.order_number}
        </span>
        <h2>Pagamento via PIX</h2>
        <strong>{formatBRL(sale.total_amount)}</strong>
        <div aria-live="polite" className={'pix-state ' + state}>
          {status()}
        </div>
        {online && state === 'waiting' && payment?.brcode && (
          <>
            <QRCodeSVG value={payment.brcode} size={320} marginSize={4} level="M" title="QR Code PIX" />
            {payment.expiresAt && (
              <time>
                Expira em {Math.floor(remaining / 60)}:{String(remaining % 60).padStart(2, '0')}
              </time>
            )}
            <input
              readOnly
              aria-label="PIX copia e cola"
              value={payment.brcode}
              onFocus={(e) => e.target.select()}
            />
            <button
              data-start=""
              onClick={async () => {
                try {
                  await navigator.clipboard.writeText(payment.brcode!);
                  label('Código copiado');
                } catch {
                  label('Selecione e copie o código acima');
                }
              }}
            >
              {copy}
            </button>
            {payment.manualConfirmation && (
              <>
                <b>Confira o valor no app do banco</b>
                {payment.canConfirm ? (
                  <button className="pay-main" disabled={busy} onClick={confirm}>
                    Confirmar recebimento
                  </button>
                ) : (
                  <p>Peça a um operador autorizado para confirmar.</p>
                )}
              </>
            )}
          </>
        )}
        {needDoc && (
          <label>
            CPF/CNPJ do cliente
            <input
              autoComplete="off"
              inputMode="numeric"
              value={maskDocument(taxId)}
              onChange={(e) => documentId(e.target.value.replace(/\D/g, '').slice(0, 14))}
            />
          </label>
        )}
        {error && !settled && <p role="alert">{error}</p>}
        {!settled && (
          <div className="pix-actions">
            {ended ? (
              <button className="pay-main" disabled={!online} onClick={() => leave(true)}>
                Gerar novo PIX
              </button>
            ) : (
              (error || needDoc || state === 'failed' || (slow && state === 'generating')) && (
                <button
                  disabled={!online || busy || (needDoc && !validDocument(taxId))}
                  onClick={() => {
                    if (state === 'failed') {
                      void cancel(true);
                      return;
                    }
                    requireDoc(false);
                    refresh((n) => n + 1);
                  }}
                >
                  Tentar de novo
                </button>
              )
            )}
            <button disabled={busy || !online} onClick={() => (ended ? leave(false) : void cancel())}>
              {ended || error || state === 'failed' ? 'Trocar forma de pagamento' : 'Cancelar PIX'}
            </button>
          </div>
        )}
      </div>
    </dialog>
  );
}
