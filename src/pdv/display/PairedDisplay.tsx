import { useEffect, useState, useRef } from 'react';
import { supabaseUrl } from '../../lib/supabase';
import type { DeviceContext } from '../device/pdvDeviceApi';
import { resolveDesign } from '../design/resolve';
import { valid } from '../screensaver/useScreensaverMedia';
import { Display } from './Display';
import { poll } from './repository';
import { idle, type Branding, type DisplayState } from './state';

export function PairedDisplay({
  justPaired,
  token,
  ctx,
  revoke,
}: {
  justPaired?: boolean;
  token: string;
  ctx: DeviceContext;
  revoke: () => void;
}) {
  const [branding, brand] = useState<Branding>({
    design: resolveDesign(),
    items: [],
    name: ctx.storeName,
    logo: ctx.logoUrl,
  });
  const [state, set] = useState<DisplayState>(idle);
  const [notice, warn] = useState('');
  const [blocked, block] = useState('');
  const disconnect = useRef(revoke);
  disconnect.current = revoke;
  useEffect(() => {
    let since: number | null = null,
      refresh = 0,
      delay = 0,
      generation = 0;
    let timer: ReturnType<typeof setTimeout>;
    const read = async () => {
      clearTimeout(timer);
      const id = ++generation;
      try {
        const frame = await poll(token, Date.now() >= refresh ? null : since);
        if (id !== generation) return;
        if (frame.items) {
          const items = frame.items.map((i) => ({ ...i, url: new URL(i.url, supabaseUrl).href }));
          brand({
            name: ctx.storeName,
            logo: ctx.logoUrl,
            design: resolveDesign(frame.design),
            items: valid(items, ctx.tenantId) ? items : [],
          });
          refresh = Date.now() + 60000;
        }
        since = frame.seq;
        if (frame.state) set(frame.state);
        delay = 0;
        warn('');
        block('');
      } catch (e) {
        if (id !== generation) return;
        const message = String((e as Error)?.message ?? e);
        if (message.includes('DEVICE_NOT_PAIRED')) {
          disconnect.current();
          return;
        }
        if (/DISPLAY_DISABLED|PDV_V2_DISABLED/.test(message)) {
          set(idle);
          block('Tela do cliente desligada neste caixa');
          since = null;
          return;
        }
        warn('Reconectando…');
        delay = Math.min(30000, delay ? delay * 2 : 3000);
      }
      timer = setTimeout(read, Math.max(delay, document.hidden ? 10000 : 1500));
    };
    const resume = () => {
      clearTimeout(timer);
      if (document.hidden) {
        generation++;
        timer = setTimeout(read, 10000);
      } else {
        delay = 0;
        void read();
      }
    };
    void read();
    document.addEventListener('visibilitychange', resume);
    window.addEventListener('online', resume);
    return () => {
      generation++;
      clearTimeout(timer);
      document.removeEventListener('visibilitychange', resume);
      window.removeEventListener('online', resume);
    };
  }, [ctx, token]);
  return blocked ? (
    <main className="grid min-h-dvh place-items-center bg-slate-950 text-3xl text-white">{blocked}</main>
  ) : (
    <Display paired justPaired={justPaired} state={state} branding={branding} notice={notice} />
  );
}
