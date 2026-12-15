import React, { useEffect, useState, useRef } from 'react';
import { ShieldCheck } from 'lucide-react';
import { grantApproval } from '../../repositories/pdvCashRepository';
import { money } from '../payment/payment';
import { toPdvError } from '../pdvErrors';

const messages = {
  DENIED: 'Este usuário não pode autorizar',
  LOCKED: 'PIN bloqueado por excesso de tentativas',
  BAD_CREDENTIALS: 'Usuário ou PIN incorretos',
  RATE_LIMITED: 'Muitas tentativas. Aguarde alguns minutos.',
};
type Props = { device: string; cents: number; closing: boolean; returning?: boolean; authorize: (token: string) => Promise<void> };
export function ApprovalCard({ device, cents, closing, returning, authorize }: Props) {
  const [error, setError] = useState('');
  const [pending, setPending] = useState(false);
  const [expires, setExpires] = useState(0);
  const [seconds, setSeconds] = useState(60);
  const pin = useRef<HTMLInputElement>(null);
  const user = useRef<HTMLInputElement>(null);
  const active = useRef(true);
  useEffect(() => {
    active.current = true;
    return () => {
      active.current = false;
    };
  }, []);
  useEffect(() => {
    if (!expires) return;
    const timer = setInterval(
      () => setSeconds(Math.max(0, Math.min(60, Math.ceil((expires - Date.now()) / 1000)))),
      250,
    );
    return () => clearInterval(timer);
  }, [expires]);
  async function verify() {
    if (pending) return;
    setPending(true);
    setError('');
    const request = grantApproval(
      device,
      returning ? 'RETURN' : closing ? 'CLOSE_DIFFERENCE' : 'WITHDRAWAL',
      cents,
      user.current!.value,
      pin.current!.value,
    );
    pin.current!.value = '';
    try {
      const result = await request;
      if (!active.current) return;
      if (!result.ok) {
        setError(messages[result.reason]);
        return;
      }
      setExpires(Date.parse(result.expires_at));
      await authorize(result.approval_token);
    } catch (e) {
      setError(toPdvError(e).message);
    } finally {
      if (active.current) { setPending(false); setExpires(0); }
    }
  }
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        void verify();
      }}
      autoComplete="off"
    >
      <ShieldCheck />
      <strong>
        {returning ? 'Devolução' : closing ? 'Fechamento com diferença' : 'Sangria'} · {money(cents)}
        {closing ? ' contados' : ''}
      </strong>
      <p>A autorização vale só para esta operação.</p>
      <label>
        Usuário do gerente
        <input ref={user} required maxLength={60} autoComplete="off" />
      </label>
      <label>
        PIN do gerente
        <input
          ref={pin}
          required
          type="password"
          inputMode="numeric"
          autoComplete="off"
          pattern="[0-9]{4,6}"
          maxLength={6}
        />
      </label>
      {error && <p role="alert">{error}</p>}
      <button disabled={pending} className="cash-primary">
        {expires ? 'Autorizado · ' + seconds + ' s' : pending ? 'Verificando…' : 'Autorizar e confirmar'}
      </button>
    </form>
  );
}
