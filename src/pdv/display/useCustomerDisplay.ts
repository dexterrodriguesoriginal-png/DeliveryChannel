import { useEffect, useRef, useState } from 'react';
import { derive, idle, type Pix, type Branding, type DisplayState } from './state';
import { publish } from './repository';
import type { Cart } from '../sale/cart';

export function useCustomerDisplay(
  register: string | undefined,
  token: string | undefined,
  branding: Branding | undefined,
  cart: Cart,
  discount: number,
  pix: Pix | undefined,
  receipt: { paymentId?: string } | undefined,
) {
  const enabled = !!(register && token && branding);
  const [ending, finish] = useState<'PAID' | 'THANKS'>();
  const child = useRef<Window | null>(null);
  const send = useRef<(() => void) | undefined>(undefined);
  useEffect(() => {
    if (!enabled || cart.lines.length) finish(undefined);
    else if (receipt) finish(receipt.paymentId ? 'PAID' : 'THANKS');
  }, [enabled, receipt, cart.lines.length]);
  useEffect(() => {
    if (!ending) return;
    // E15 já exibe Pago por 1,1 s. Estenda para cobrir um ciclo de polling.
    const timer = setTimeout(
      () => finish(ending === 'PAID' ? 'THANKS' : undefined),
      ending === 'PAID' ? 1100 : 5000,
    );
    return () => clearTimeout(timer);
  }, [ending]);
  const state: DisplayState = !enabled ? idle : ending ? { mode: ending } : derive(cart, discount, pix);
  const key = JSON.stringify(state);
  const latest = useRef({ state, branding });
  latest.current = { state, branding };
  useEffect(() => {
    if (!register || !token || !enabled) return;
    let channel: BroadcastChannel | undefined;
    try {
      channel = new BroadcastChannel('pdv-display:' + register);
    } catch {
      /* servidor continua disponível */
    }
    const local = () => channel?.postMessage(latest.current);
    if (channel)
      channel.onmessage = (e) => {
        if (e.data === 'ready') local();
      };
    function connect(e: MessageEvent) {
      if (e.origin === location.origin && e.source === child.current && e.data === 'pdv-ready')
        child.current?.postMessage({ register }, location.origin);
    }
    window.addEventListener('message', connect);
    let sent = false,
      stopped = false,
      busy = false,
      pending = false;
    let retry: ReturnType<typeof setTimeout>;
    const flush = async () => {
      if (busy) return;
      clearTimeout(retry);
      busy = true;
      while (pending) {
        pending = false;
        try {
          await publish(token, stopped ? idle : latest.current.state);
        } catch {
          if (!stopped) retry = setTimeout(() => send.current?.(), 3000);
        }
      }
      busy = false;
    };
    send.current = () => {
      sent = true;
      local();
      pending = true;
      void flush();
    };
    const timer = setInterval(send.current, 60000);
    return () => {
      clearInterval(timer);
      clearTimeout(retry);
      window.removeEventListener('message', connect);
      send.current = undefined;
      channel?.postMessage({ state: idle, branding: latest.current.branding });
      channel?.close();
      stopped = true;
      if (!sent) return;
      pending = true;
      void flush();
    };
  }, [register, token, enabled]);
  useEffect(() => {
    if (!enabled) return;
    const timer = setTimeout(() => send.current?.(), 150);
    return () => clearTimeout(timer);
  }, [enabled, key, register, token]);
  return enabled
    ? () => {
        child.current = window.open('/pdv/cliente?local=1', 'pdv-cliente');
      }
    : undefined;
}
