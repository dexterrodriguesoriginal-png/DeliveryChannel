import { useEffect, useState, useRef, useMemo } from 'react';
import { ShoppingBasket } from 'lucide-react';
import { QRCodeSVG } from 'qrcode.react';
import { Screensaver } from '../screensaver/Screensaver';
import { formatBRL as money } from '../pdvErrors';
import { resolveDesign } from '../design/resolve';
import { designToCssVars } from '../design/cssVars';
import { idle, type DisplayState, type Branding, type Pix } from './state';
import './display.css';

function Sale({ sale }: { sale: Extract<DisplayState, { mode: 'SALE' }> }) {
  const list = useRef<HTMLDivElement>(null);
  const [broken, setBroken] = useState('');
  useEffect(() => {
    if (list.current) list.current.scrollTop = list.current.scrollHeight;
  }, [sale.items]);
  const current = sale.items[sale.current];
  if (!current) return null;
  return (
    <div className="cd-sale">
      <section>
        {current.photo && broken !== current.photo ? (
          <img
            src={current.photo}
            alt=""
            referrerPolicy="no-referrer"
            onError={() => setBroken(current.photo!)}
          />
        ) : (
          <ShoppingBasket size="30%" strokeWidth={1} />
        )}
        <small>Item atual</small>
        <h1>{current.name}</h1>
        <p>
          {current.quantity.toLocaleString('pt-BR')} {current.unit} × {money(current.unit_price)}
        </p>
      </section>
      <article>
        <h2>Seus itens</h2>
        <div ref={list}>
          {sale.items.map((item, i) => (
            <p key={i} aria-current={i === sale.current}>
              <span>{item.name}</span>
              <small>
                {item.quantity.toLocaleString('pt-BR')} {item.unit}
              </small>
              <b>{money(item.total)}</b>
            </p>
          ))}
        </div>
        {sale.discount > 0 && <aside>Desconto − {money(sale.discount)}</aside>}
        <footer>
          Total a pagar<strong>{money(sale.total)}</strong>
        </footer>
      </article>
    </div>
  );
}
function Payment({ pix }: { pix: Pix }) {
  const [now, set] = useState(Date.now);
  useEffect(() => {
    const timer = setInterval(() => set(Date.now()), 1000);
    return () => clearInterval(timer);
  }, []);
  const seconds = pix.expires_at ? Math.ceil((Date.parse(pix.expires_at) - now) / 1000) : null;
  const expired = pix.status === 'EXPIRED' || (seconds !== null && seconds <= 0);
  return (
    <div className="cd-payment">
      {!expired && <QRCodeSVG value={pix.brcode} size={480} level="M" marginSize={4} title="QR Code PIX" />}
      <section>
        PIX · Total a pagar<strong>{money(pix.amount)}</strong>
        <h2>{expired ? 'PIX expirado' : 'Aguardando pagamento'}</h2>
        {!expired && <p>Leia o QR Code com o app do seu banco</p>}
        {!expired && seconds !== null && (
          <time>
            Expira em {Math.floor(seconds / 60)}:{String(seconds % 60).padStart(2, '0')}
          </time>
        )}
      </section>
    </div>
  );
}
export function Display({
  state,
  branding,
  notice,
  justPaired = false,
  paired = false,
}: {
  state: DisplayState;
  branding?: Branding;
  notice?: string;
  justPaired?: boolean;
  paired?: boolean;
}) {
  const [hidden, hide] = useState(false);
  const [active, activate] = useState(false);
  useEffect(() => {
    let timer: ReturnType<typeof setTimeout>;
    const move = () => {
      hide(false);
      clearTimeout(timer);
      timer = setTimeout(() => hide(true), 3000);
    };
    move();
    window.addEventListener('pointermove', move);
    return () => {
      clearTimeout(timer);
      window.removeEventListener('pointermove', move);
    };
  }, []);
  useEffect(() => {
    if (!active) return;
    let lock: WakeLockSentinel | undefined,
      live = true;
    const wake = () => {
      if (!document.hidden)
        void navigator.wakeLock
          ?.request('screen')
          .then((l) => {
            if (live) lock = l;
            else void l.release();
          })
          .catch(() => {});
    };
    wake();
    document.addEventListener('visibilitychange', wake);
    return () => {
      live = false;
      void lock?.release();
      document.removeEventListener('visibilitychange', wake);
    };
  }, [active]);
  const design = useMemo(() => {
    const d = { ...resolveDesign(), ...branding?.design };
    const c = { ...d.screensaver };
    if (c.content === 'OFF') c.content = 'IMAGES';
    if (paired && !active && !justPaired) c.sound = 'MUTED';
    return { ...d, screensaver: c };
  }, [branding, active, paired]);
  const media = useMemo(
    () =>
      branding?.items.filter(
        (i) => branding.design.screensaver.content !== 'OFF' || i.media_type === 'IMAGE',
      ) ?? [],
    [branding],
  );
  const name = design.brand.name || branding?.name || 'Boas-vindas';
  const logo =
    (design.colors.mode === 'DARK' && design.brand.logo_dark) || design.brand.logo || branding?.logo || null;
  const sound = paired && !active && !justPaired && branding?.design.screensaver.sound === 'ON';
  const paid = state.mode === 'PAID' || (state.mode === 'PIX' && state.pix.status === 'PAID');
  return (
    <main
      className="cd-screen"
      data-theme={design.colors.mode}
      style={{
        ...designToCssVars(design).style,
        ...{ '--brand': design.colors.accent },
        fontFamily: design.type.family === 'inherit' ? 'system-ui' : design.type.family,
        cursor: hidden ? 'none' : 'auto',
      }}
      onClick={() => {
        if (!active) {
          activate(true);
          void document.documentElement.requestFullscreen?.().catch(() => {});
        }
      }}
    >
      <header>
        {logo && <img src={logo} alt="" />}
        {name}
      </header>
      {state.mode === 'IDLE' ? (
        <Screensaver design={design} items={media} name={name} logo={logo} />
      ) : state.mode === 'SALE' ? (
        <Sale sale={state} />
      ) : paid || state.mode === 'THANKS' ? (
        <section className="cd-end">
          {logo && <img src={logo} alt={name} />}
          <h1>{paid ? 'Pago ✓' : 'Obrigado!'}</h1>
          {!paid && <p>Volte sempre</p>}
        </section>
      ) : state.mode === 'PIX' ? (
        <Payment pix={state.pix} />
      ) : null}
      {(notice || sound) && (
        <div className="cd-note" role="status">
          {notice}
          {sound && <div>Toque para ativar o som</div>}
        </div>
      )}
    </main>
  );
}
export function LocalDisplay() {
  const [frame, set] = useState<{ state: DisplayState; branding?: Branding }>({ state: idle });
  const [hint, show] = useState(true);
  useEffect(() => {
    let channel: BroadcastChannel | undefined, timer: ReturnType<typeof setTimeout>;
    const receive = (event: MessageEvent) => {
      if (
        event.origin !== location.origin ||
        event.source !== window.opener ||
        typeof event.data?.register !== 'string'
      )
        return;
      channel?.close();
      channel = new BroadcastChannel('pdv-display:' + event.data.register);
      channel.onmessage = (e) => {
        if (e.data?.state) {
          set(e.data);
          clearTimeout(timer);
          timer = setTimeout(() => set({ state: idle }), 180000);
        }
      };
      channel.postMessage('ready');
    };
    window.addEventListener('message', receive);
    window.opener?.postMessage('pdv-ready', location.origin);
    const timeout = setTimeout(() => show(false), 9000);
    return () => {
      clearTimeout(timeout);
      clearTimeout(timer);
      channel?.close();
      window.removeEventListener('message', receive);
    };
  }, []);
  return (
    <Display
      {...frame}
      notice={hint ? 'Arraste esta janela para o monitor do cliente e aperte F11' : undefined}
    />
  );
}
