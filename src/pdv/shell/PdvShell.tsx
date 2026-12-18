import { usePdvLayout } from '../device/usePdvLayout';
import {PairedDisplay} from '../display/PairedDisplay';
import { Screensaver } from '../screensaver/Screensaver';
import { useSaver } from '../screensaver/useSaver';
import { useScreensaverMedia } from '../screensaver/useScreensaverMedia';
import { usePdvDesign } from '../design/usePdvDesign';
import { designToCssVars } from '../design/cssVars';
import type { Attempt } from '../payment/PaymentScreen';
import { SaleScreen } from '../sale/SaleScreen';
import { emptyCart, type Cart } from '../sale/cart';
import { fullscreen, keepAwake } from './screen';
import { idleKey, pinMessage, readIdle, watchIdle } from './lock';
import { applyIdentity } from './identity';
import React, { useReducer, useCallback, useEffect, useRef, useState } from 'react';
import { AlertTriangle, ArrowRight, KeyRound, Loader2, LogOut, Monitor, Store, Unplug, UserRound, Wallet } from 'lucide-react';
import { pdvDeviceApi as defaultApi, normalizePairingInput, type CashSession, type DeviceContext, type MySession, type Operator, type PairedDevice, type PdvDeviceApi } from '../device/pdvDeviceApi';
import { formatBRL, parseBRL, toPdvError } from '../pdvErrors';

import { reduce, type Phase } from './state';
import './shell.css';

const shell = 'min-h-[100dvh] w-full bg-[radial-gradient(1200px_600px_at_10%_-10%,rgba(16,185,129,0.18),transparent),radial-gradient(900px_500px_at_110%_110%,rgba(56,189,248,0.12),transparent)] bg-slate-950 text-white';
const panel = 'w-full max-w-md rounded-[28px] bg-white/[0.06] p-6 shadow-2xl shadow-black/40 ring-1 ring-inset ring-white/10 backdrop-blur-xl sm:p-8';
const field = 'w-full rounded-2xl border border-white/10 bg-white/[0.07] px-4 py-3.5 text-base text-white placeholder:text-slate-400 outline-none transition focus:border-emerald-400/70 focus:ring-4 focus:ring-emerald-400/15';
const primary = 'inline-flex w-full items-center justify-center gap-2 rounded-2xl bg-emerald-500 px-5 py-4 text-base font-semibold text-slate-950 shadow-lg shadow-emerald-500/25 transition hover:bg-emerald-400 disabled:cursor-not-allowed disabled:opacity-40';
const link = 'inline-flex items-center gap-1.5 text-xs font-medium text-slate-400 transition hover:text-white';

export function PdvShell({ api = defaultApi }: { api?: PdvDeviceApi }) {
  const [{ phase, online }, dispatch] = useReducer(reduce, { phase: { kind: 'loading' }, online: navigator.onLine !== false });
  const [draft, setDraft] = useState<{ owner: string; cart: Cart; attempt: React.RefObject<Attempt | null> } | null>(null);
  const owner = phase.kind === 'ready'
    ? JSON.stringify([phase.ctx.tenantId, phase.operator.userId, phase.session.id]) : '';
  const ready = phase.kind === 'ready';
  const phoneReady = usePdvLayout().layout === 'phone' && ready;
  const cart = draft?.owner === owner ? draft.cart : emptyCart;
  const [covered, setCovered] = useState(false);
  const empty = cart.lines.length === 0;
  const tenant = ready ? phase.ctx.tenantId : '';
  const design = usePdvDesign(tenant, empty && !covered);
  const saver = useSaver(owner, design.screensaver, empty, online, setCovered);
  const media = useScreensaverMedia(tenant);
  const tokens = ready ? designToCssVars(design) : undefined;
  useEffect(() => {
    if (phase.kind === 'login' || phase.kind === 'pair' || phase.kind === 'open' ||
        phase.kind === 'revoked' || (owner && draft && owner !== draft.owner)) setDraft(null);
  }, [phase.kind, owner, draft]);
  const setPhase = useCallback((phase: Phase) => dispatch({ type: 'resolved', phase }), []);
  useEffect(() => {
    const sync = () => dispatch({ type: 'network', online: navigator.onLine });
    window.addEventListener('online', sync);
    window.addEventListener('offline', sync);
    return () => {
      window.removeEventListener('online', sync);
      window.removeEventListener('offline', sync);
    };
  }, []);
  const justPaired = useRef(false);
  const paired = useRef<PairedDevice | null>(null);

  const identity = 'ctx' in phase ? phase.ctx : undefined;
  useEffect(() => applyIdentity(identity), [identity]);
  const generation = useRef(0);
  const failure = useCallback((e: unknown) => {
    const err = toPdvError(e);
    switch (err.code) {
      case 'DEVICE_NOT_PAIRED':
        api.forget();
        setPhase({ kind: 'revoked', notice: paired.current?.kind === 'CUSTOMER_DISPLAY' ? 'Esta tela foi desconectada pela loja' : 'Este aparelho foi desconectado pela loja. Peça um código novo ao gerente.' });
        break;
      case 'PDV_V2_DISABLED': setPhase({ kind: 'disabled' }); break;
      case 'FORBIDDEN': setPhase({ kind: 'denied' }); break;
      default: return false;
    }
    return true;
  }, [api, setPhase]);

  const resolve = useCallback(async (authenticated?: Operator) => {
    const request = ++generation.current;
    const commit = (next: Phase) => { if (request === generation.current) setPhase(next); };
    const p = api.loadPaired();
    paired.current = p;
    if (!p) return commit({ kind: 'pair' });
    commit({ kind: 'loading' });
    try {
      const ctx = await api.context(p.token);
      if (ctx.kind === 'CUSTOMER_DISPLAY') {
        if (location.pathname === '/pdv' || location.pathname === '/pdv/') history.replaceState(null,'','/pdv/cliente');
        return commit({ kind: 'display', ctx });
      }
      if (location.pathname.startsWith('/pdv/cliente')) return commit({kind:'error',message:'Este aparelho está pareado como PDV. Abra a tela pelo menu da venda.'});
      const existing = await api.currentOperator();
      const solo = !authenticated && !existing ? await api.soloOwner?.(ctx.tenantId) : null;
      const operator = solo ?? existing;
      if (!operator || (authenticated && operator.userId !== authenticated.userId)) return commit({ kind: 'login', ctx });
      if (!await api.canSell(ctx.tenantId)) return commit({ kind: 'denied' });
      if (!authenticated && !solo) return commit({ kind: 'locked', ctx, operator });
      const info = await api.mySession(p.token);
      if (info.session) commit({ kind: 'ready', ctx, operator: authenticated ?? operator, session: info.session });
      else commit({ kind: 'open', ctx, operator: authenticated ?? operator, info });
    } catch (e) {
      if (request !== generation.current || failure(e)) return;
      commit({ kind: 'error', message: toPdvError(e).message });
    }
  }, [api, failure, setPhase]);

  const [minutes, setMinutes] = useState(readIdle);
  const active = phase.kind === 'ready' || phase.kind === 'open';
  useEffect(() => active ? keepAwake() : undefined, [active]);
  const lock = useCallback(() => { dispatch({ type: 'lock' }); api.lockOwner?.(); }, [api]);
  useEffect(() => active ? api.watchOwner?.(lock) : undefined, [active, api, lock]);
  useEffect(() => active ? watchIdle(minutes, lock) : undefined, [active, minutes, lock]);
  useEffect(() => {
    const changed = (e: StorageEvent) => {
      if (!e.key || e.key === 'dc-pdv-operator' || e.key === 'dc:pdv:device') void resolve();
    };
    window.addEventListener('storage', changed);
    return () => window.removeEventListener('storage', changed);
  }, [resolve]);

  // Revogação e mudança de permissão também alcançam o caixa já aberto.
  useEffect(() => {
    if (!active || !identity || !paired.current) return;
    const token = paired.current.token;
    let disposed = false;
    let checking = false;
    const validate = async () => {
      if (checking || document.hidden) return;
      checking = true;
      try {
        const context = await api.context(token);
        if (!disposed && phase.kind === 'ready' && context.register?.customerDisplayEnabled !== identity.register?.customerDisplayEnabled)
          setPhase({...phase, ctx:context});
        const allowed = await api.canSell(identity.tenantId);
        if (!disposed && !allowed) setPhase({ kind: 'denied' });
      } catch (error) {
        if (!disposed && !failure(error)) lock();
      } finally { checking = false; }
    };
    const interval = setInterval(validate, 60000);
    document.addEventListener('visibilitychange', validate);
    window.addEventListener('online', validate);
    return () => {
      disposed = true;
      clearInterval(interval);
      document.removeEventListener('visibilitychange', validate);
      window.removeEventListener('online', validate);
    };
  }, [active, api, failure, identity, lock, setPhase]);

  const logout = async () => {
    if (!ready && draft?.cart.lines.length && !window.confirm('Descartar a venda e trocar de operador?')) return;
    setDraft(null);
    ++generation.current;
    setPhase({ kind: 'loading' });
    try { await api.logout(); await resolve(); }
    catch { setPhase({ kind: 'error', message: 'Não foi possível sair. Verifique a conexão.' }); }
  };
  useEffect(() => {
    void resolve();
    return () => { ++generation.current; };
  }, [resolve]);

  if (phase.kind === 'display' && !phase.ctx.register?.customerDisplayEnabled)
    return <main className="grid min-h-dvh place-items-center bg-slate-950 text-3xl text-white">Tela do cliente desligada neste caixa</main>;
  if (phase.kind === 'display' && paired.current) return <PairedDisplay justPaired={justPaired.current} key={phase.ctx.deviceId}
    token={paired.current.token} ctx={phase.ctx} revoke={() => {
      api.forget();
      setPhase({kind:'revoked',notice:'Esta tela foi desconectada pela loja'});
    }} />;

  const lockControls = active && <div className="mt-4 flex flex-wrap items-center justify-end gap-3">
          <label className="text-sm text-slate-300">Bloqueio automático
            <select className="ml-2 rounded-xl bg-slate-800 px-3 text-white" value={minutes} onChange={e => {
              setMinutes(Number(e.target.value));
              try { localStorage.setItem(idleKey, e.target.value); } catch { /* só nesta aba */ }
            }}>
              {[1, 5, 15, 0].map(n => <option key={n} value={n}>{n ? n + ' min' : 'Nunca'}</option>)}
            </select>
          </label>
          <button className="flex items-center gap-2 rounded-xl bg-white/10 px-4 font-semibold hover:bg-white/20" onClick={lock}>
            <KeyRound size={18} /> Bloquear
          </button>
        </div>;
  return (
    <main className={shell} style={tokens?.style} {...tokens?.attributes} data-testid="pdv-device">
      {!online && <div role="alert" className="sticky top-0 z-10 bg-red-700 p-3 text-center font-bold">Sem conexão — vendas pausadas</div>}
      <div inert={!online ? true : undefined} className={ready ? "sale-frame" : "mx-auto flex min-h-[100dvh] max-w-5xl flex-col px-5 py-6 sm:px-8"}>
        <header className="flex items-center justify-between">
          <div className="flex items-center gap-2.5">
            <div className="flex h-9 w-9 items-center justify-center rounded-xl bg-emerald-500 text-slate-950"><Monitor className="h-5 w-5" /></div>
            <div className="leading-tight">
              <p className="text-sm font-bold tracking-tight">PDV</p>
              <p className="text-[11px] text-slate-400">Delivery Channel</p>
            </div>
          </div>
          {'ctx' in phase && <StoreBadge ctx={phase.ctx} />}
        </header>
        {['pair', 'revoked', 'login', 'open'].includes(phase.kind) &&
          <SetupProgress step={phase.kind === 'open' ? 2 : phase.kind === 'login' ? 1 : 0} />}
        {!phoneReady && lockControls}
        <div className={ready ? "min-h-0 flex-1" : "pdv-stage flex flex-1 items-center justify-center py-8"}>
          {phase.kind === 'locked' && <Unlock api={api} ctx={phase.ctx} operator={phase.operator}
            onUnlock={resolve} logout={logout} />}
          {phase.kind === 'loading' && <Loader2 aria-label="Carregando" className="h-8 w-8 animate-spin text-emerald-400" />}
          {(phase.kind === 'disabled' || phase.kind === 'denied') && (
            <section className={panel} role="alert">
              <AlertTriangle className="mb-4 text-amber-300" />
              <h1 className="text-2xl font-bold">{phase.kind === 'disabled' ? 'Aparelho pareado. O PDV novo ainda não foi ativado nesta loja.' : 'Sem permissão para vender'}</h1>
              <p className="my-4 text-slate-300">Peça ao gerente para verificar o acesso.</p>
              <button className={primary} onClick={() => void resolve()}>Tentar de novo</button>
              {phase.kind === 'denied' && <button className={link} onClick={logout}>Trocar operador</button>}
            </section>
          )}
          {phase.kind === 'error' && (
            <div className={panel} role="alert">
              <AlertTriangle className="h-8 w-8 text-amber-400" />
              <p className="mt-3 text-lg font-semibold">Não foi possível abrir o PDV</p>
              <p className="mt-1 text-sm text-slate-300">{phase.message}</p>
              <button type="button" className={`${primary} mt-6`} onClick={() => { setPhase({ kind: 'loading' }); void resolve(); }}>Tentar de novo</button>
            </div>
          )}
          {(phase.kind === 'pair' || phase.kind === 'revoked') && <PairScreen api={api} notice={phase.notice} onPaired={() => {justPaired.current=true; void resolve();}} />}
          {phase.kind === 'login' && <LoginScreen api={api} ctx={phase.ctx} onLogged={resolve}
            onForget={() => { api.forget(); void resolve(); }} />}
          {phase.kind === 'open' && <OpenScreen failure={failure} api={api} token={paired.current!.token} ctx={phase.ctx} operator={phase.operator} info={phase.info}
            onOpened={session => dispatch({ type: 'opened', session })}
            onLogout={logout} />}
          {phase.kind === 'ready' && <SaleScreen lockControls={phoneReady ? lockControls : null} media={media} attempt={draft?.owner === owner ? draft.attempt : undefined} deviceToken={paired.current!.token} onClosed={() => void resolve(phase.operator)} ctx={phase.ctx} session={phase.session} operator={phase.operator} online={online}
            covered={covered} delivery={saver.delivery} onSaleEnded={saver.onSaleEnded}
            cart={cart} design={design} setCart={cart => setDraft({ owner, cart, attempt: { current: null } })}
            onLogout={logout} />}
        </div>
      </div>
      {ready && covered && empty && <Screensaver design={design} items={media}
        name={phase.ctx.storeName} logo={phase.ctx.logoUrl} />}
    </main>
  );
}

function SetupProgress({ step }: { step: number }) {
  return (
    <ol aria-label="Preparação do PDV" className="mx-auto mt-7 flex w-full max-w-md gap-2">
      {['Aparelho', 'Operador', 'Caixa'].map((name, index) => (
        <li key={name} aria-current={step === index ? 'step' : undefined}
          className={'flex-1 text-xs font-medium ' + (index <= step ? 'text-white' : 'text-slate-400')}>
          <div className="mb-2 h-1 rounded-full bg-white/10"
            style={index <= step ? { backgroundColor: 'var(--brand)' } : undefined} />
          <span className="mr-1.5 font-mono opacity-70">0{index + 1}</span>{name}
        </li>
      ))}
    </ol>
  );
}

function StoreBadge({ ctx }: { ctx: DeviceContext }) {
  return (
    <div className="flex items-center gap-2.5 rounded-2xl bg-white/[0.06] py-1.5 pl-1.5 pr-3 ring-1 ring-inset ring-white/10">
      {ctx.logoUrl ? <img src={ctx.logoUrl} alt="" className="h-8 w-8 rounded-xl object-cover" />
        : <div className="flex h-8 w-8 items-center justify-center rounded-xl bg-white/10"><Store className="h-4 w-4" /></div>}
      <div className="leading-tight">
        <p className="max-w-[40vw] truncate text-xs font-semibold">{ctx.storeName}</p>
        <p className="text-[11px] text-slate-400">{ctx.register ? `Caixa ${ctx.register.number} · ${ctx.register.name}` : ctx.deviceName}</p>
      </div>
    </div>
  );
}

function PairScreen({ api, notice, onPaired }: { api: PdvDeviceApi; notice?: string; onPaired: () => void }) {
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const ready = code.length === 8;
  const submit = async (e: React.FormEvent) => {
    e.preventDefault(); if (!ready || busy) return;
    setBusy(true); setErr(null);
    try { await api.redeem(code); onPaired(); }
    catch (x) { setErr(toPdvError(x).message); setBusy(false); }
  };
  return (
    <form onSubmit={submit} className={panel} aria-label="Conectar aparelho">
      <div className="flex h-12 w-12 items-center justify-center rounded-2xl bg-emerald-500/15 text-emerald-300 ring-1 ring-inset ring-emerald-400/30"><KeyRound className="h-6 w-6" /></div>
      <h1 className="mt-5 text-2xl font-bold tracking-tight">Conectar este aparelho</h1>
      <p className="mt-1 text-sm text-slate-300">No painel da loja, abra <strong className="text-white">Configurações → Caixas e aparelhos → Conectar aparelho</strong> e digite o código aqui.</p>
      {notice && <p role="status" className="mt-4 flex gap-2 rounded-2xl bg-amber-400/10 px-3.5 py-3 text-sm text-amber-200 ring-1 ring-inset ring-amber-300/20"><Unplug className="mt-0.5 h-4 w-4 shrink-0" />{notice}</p>}
      <label className="mt-6 block">
        <span className="sr-only">Código de 8 caracteres</span>
        <input aria-label="Código de pareamento" autoFocus autoComplete="one-time-code" autoCapitalize="characters" spellCheck={false} inputMode="text"
          value={code.length > 4 ? `${code.slice(0, 4)}-${code.slice(4)}` : code} onChange={e => { setCode(normalizePairingInput(e.target.value)); setErr(null); }}
          placeholder="ABCD-EFGH" className={`${field} text-center font-mono text-xl sm:text-3xl font-bold uppercase tracking-[0.18em] placeholder:text-slate-600`} />
      </label>
      {err && <p role="alert" className="mt-3 text-sm font-medium text-rose-300">{err}</p>}
      <button type="submit" disabled={!ready || busy} className={`${primary} mt-6`}>
        {busy ? <Loader2 className="h-5 w-5 animate-spin" /> : <>Conectar <ArrowRight className="h-5 w-5" /></>}
      </button>
      <p className="mt-4 text-center text-[11px] text-slate-500">O código vale 10 minutos e só pode ser usado uma vez.</p>
    </form>
  );
}

function LoginScreen({ api, ctx, onLogged, onForget }: { api: PdvDeviceApi; ctx: DeviceContext; onLogged: (operator: Operator) => void; onForget: () => void }) {
  const [owner, setOwner] = useState(false);
  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [confirmForget, setConfirmForget] = useState(false);
  const submit = async (e: React.FormEvent) => {
    e.preventDefault(); if (busy || !username.trim() || !password) return;
    void fullscreen();
    setBusy(true); setErr(null);
    try { const operator = owner && api.loginOwner ? await api.loginOwner(ctx.tenantId, username.trim(), password) : await api.login(ctx.slug, username.trim().toLowerCase(), password); setPassword(''); onLogged(operator); }
    catch (x) { setErr(toPdvError(x).message); setBusy(false); }
  };
  return (
    <form onSubmit={submit} className={panel} aria-label="Entrar no caixa">
      <div className="flex h-12 w-12 items-center justify-center rounded-2xl bg-white/10"><UserRound className="h-6 w-6" /></div>
      <h1 className="mt-5 text-2xl font-bold tracking-tight">{owner ? 'Dono da loja' : 'Quem vai operar?'}</h1>
      {api.loginOwner && <button type="button" disabled={busy} className="my-3 text-emerald-300" onClick={()=>{ setOwner(!owner); setUsername(''); setPassword(''); setErr(null); }}>{owner ? 'Entrar como operador' : 'Entrar como dono da loja'}</button>}
      <a className="block underline mb-2" href="/#/painel/est-team" target="_blank" rel="noopener">Criar operador</a>
      <p className="mt-1 text-sm text-slate-300">{owner ? 'Entre com e-mail e senha' : 'Entre com o seu usuário de funcionário'}{ctx.register ? <> no <strong className="text-white">Caixa {ctx.register.number}</strong></> : ''}.</p>
      <div className="mt-6 space-y-3">
        <input aria-label={owner ? "E-mail" : "Usuário"} autoFocus autoCapitalize="none" autoComplete="username" spellCheck={false} className={field} placeholder={owner ? "E-mail" : "Usuário"}
          value={username} onChange={e => setUsername(e.target.value)} />
        <input aria-label="Senha" type="password" autoComplete="current-password" className={field} placeholder="Senha" value={password} onChange={e => setPassword(e.target.value)} />
      </div>
      {err && <p role="alert" className="mt-3 text-sm font-medium text-rose-300">{err}</p>}
      <button type="submit" disabled={busy || !username.trim() || !password} className={`${primary} mt-6`}>
        {busy ? <Loader2 className="h-5 w-5 animate-spin" /> : 'Entrar'}
      </button>
      <div className="mt-5 flex justify-center">
        {confirmForget
          ? <span className="flex items-center gap-3 text-xs text-slate-300">Desconectar este aparelho da loja?
              <button type="button" className="font-semibold text-rose-300 hover:text-rose-200" onClick={onForget}>Sim</button>
              <button type="button" className="font-semibold text-slate-400 hover:text-white" onClick={() => setConfirmForget(false)}>Não</button></span>
          : <button type="button" className={link} onClick={() => setConfirmForget(true)}><Unplug className="h-3.5 w-3.5" /> Esquecer este aparelho</button>}
      </div>
    </form>
  );
}

const QUICK = [0, 50, 100, 200];

function OpenScreen({ failure, api, token, ctx, operator, info, onOpened, onLogout }: {
  failure: (error: unknown) => boolean; api: PdvDeviceApi; token: string; ctx: DeviceContext; operator: Operator; info: MySession; onOpened: (s: CashSession) => void; onLogout: () => void;
}) {
  const [amount, setAmount] = useState('');
  const [registerId, setRegisterId] = useState<string | null>(ctx.register?.id ?? info.registers?.find(r => !r.busy)?.id ?? null);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const value = parseBRL(amount);
  const blocked = !info.canOpen || (!!ctx.register && !!info.registerBusyBy);
  const valid = value !== null && value >= 0 && value <= 100000 && !!registerId && !blocked;
  const submit = async (e: React.FormEvent) => {
    e.preventDefault(); if (!valid || busy) return;
    setBusy(true); setErr(null);
    try { onOpened(await api.openSession(token, value!, ctx.register ? null : registerId)); }
    catch (x) { if (failure(x)) return; setErr(toPdvError(x).message); setBusy(false); }
  };
  const first = operator.name.split(' ')[0];
  return (
    <form onSubmit={submit} className={panel} aria-label="Abrir caixa">
      <div className="flex items-start justify-between">
        <div className="flex h-12 w-12 items-center justify-center rounded-2xl bg-emerald-500/15 text-emerald-300 ring-1 ring-inset ring-emerald-400/30"><Wallet className="h-6 w-6" /></div>
        <button type="button" className={link} onClick={onLogout}><LogOut className="h-3.5 w-3.5" /> Trocar operador</button>
      </div>
      <h1 className="mt-5 text-2xl font-bold tracking-tight">Olá, {first}! Vamos abrir o caixa</h1>
      {!info.canOpen ? (
        <p role="alert" className="mt-4 rounded-2xl bg-rose-500/10 px-3.5 py-3 text-sm text-rose-200 ring-1 ring-inset ring-rose-400/20">Seu usuário não tem permissão para abrir caixa. Fale com o gerente.</p>
      ) : ctx.register && info.registerBusyBy ? (
        <p role="alert" className="mt-4 rounded-2xl bg-amber-400/10 px-3.5 py-3 text-sm text-amber-200 ring-1 ring-inset ring-amber-300/20">O Caixa {ctx.register.number} já está aberto por {info.registerBusyBy}. Peça para fechar antes de abrir com o seu usuário.</p>
      ) : (
        <p className="mt-1 text-sm text-slate-300">Conte o dinheiro da gaveta e informe o fundo de troco.</p>
      )}
      {!ctx.register && info.registers && (
        <fieldset className="mt-5">
          <legend className="mb-2 text-xs font-semibold uppercase tracking-wider text-slate-400">Caixa</legend>
          <div className="grid grid-cols-2 gap-2">
            {info.registers.length === 0 && <p className="col-span-2 text-sm text-slate-400">Nenhum caixa ativo. Peça ao gerente para criar um.</p>}
            {info.registers.map(r => (
              <button key={r.id} type="button" disabled={r.busy} aria-pressed={registerId === r.id} onClick={() => setRegisterId(r.id)}
                className={`rounded-2xl px-3 py-3 text-left ring-1 ring-inset transition ${registerId === r.id ? 'bg-emerald-500/15 ring-emerald-400/60' : 'bg-white/[0.04] ring-white/10 hover:bg-white/[0.08]'} disabled:cursor-not-allowed disabled:opacity-40`}>
                <span className="block text-sm font-semibold">Caixa {r.number}</span>
                <span className="block truncate text-xs text-slate-400">{r.busy ? 'Ocupado' : r.name}</span>
              </button>
            ))}
          </div>
        </fieldset>
      )}
      <label className="mt-5 block">
        <span className="mb-2 block text-xs font-semibold uppercase tracking-wider text-slate-400">Fundo de troco</span>
        <div className="relative">
          <span className="pointer-events-none absolute left-4 top-1/2 -translate-y-1/2 text-xl font-semibold text-slate-400">R$</span>
          <input aria-label="Fundo de troco" inputMode="decimal" disabled={blocked} className={`${field} pl-14 text-2xl font-bold tabular-nums`} placeholder="0,00"
            value={amount} onChange={e => { setAmount(e.target.value.replace(/[^\d.,]/g, '')); setErr(null); }} />
        </div>
      </label>
      <div className="mt-3 grid grid-cols-4 gap-2">
        {QUICK.map(v => (
          <button key={v} type="button" disabled={blocked} onClick={() => setAmount(v.toFixed(2).replace('.', ','))}
            className="rounded-xl bg-white/[0.06] py-2 text-sm font-semibold text-slate-200 ring-1 ring-inset ring-white/10 transition hover:bg-white/[0.12] disabled:opacity-40">
            {v === 0 ? 'Sem fundo' : formatBRL(v).replace(',00', '')}
          </button>
        ))}
      </div>
      {amount && value === null && <p className="mt-2 text-xs text-rose-300">Valor inválido. Use até 2 casas decimais.</p>}
      {err && <p role="alert" className="mt-3 text-sm font-medium text-rose-300">{err}</p>}
      <button type="submit" disabled={!valid || busy} className={`${primary} mt-6`}>
        {busy ? <Loader2 className="h-5 w-5 animate-spin" /> : <>Abrir caixa{value !== null && valid ? ` com ${formatBRL(value)}` : ''}</>}
      </button>
    </form>
  );
}

function Unlock({ api, ctx, operator, onUnlock, logout }: {
  api: PdvDeviceApi; ctx: DeviceContext; operator: Operator;
  onUnlock: (operator: Operator) => void; logout: () => void;
}) {
  const [password, setPassword] = useState(!!operator.ownerEmail);
  const [value, setValue] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const valid = password ? !!value : /^\d{4,6}$/.test(value);
  const submit = async (event: React.FormEvent) => {
    event.preventDefault();
    if (!valid || busy || navigator.onLine === false) return;
    void fullscreen();
    setBusy(true);
    setError('');
    setValue('');
    try {
      if (operator.ownerEmail && api.loginOwner) {
        const logged = await api.loginOwner(ctx.tenantId, operator.ownerEmail, value);
        if (logged.userId !== operator.userId) return logout();
        return onUnlock(logged);
      }
      const username = await api.username(ctx.tenantId, operator.userId);
      if (password) {
        const logged = await api.login(ctx.slug, username, value);
        if (logged.userId !== operator.userId) return logout();
      } else {
        const result = await api.verifyPin(ctx.tenantId, username, value);
        if (!result.ok || result.user_id !== operator.userId) {
          setError(pinMessage(result.reason));
          return;
        }
      }
      onUnlock(operator);
    } catch (e) { setError(toPdvError(e).message); }
    finally { setBusy(false); }
  };
  return (
    <form className={panel} onSubmit={submit}>
      <KeyRound className="mb-5 text-emerald-300" size={36} />
      <h1 className="text-2xl font-bold">PDV bloqueado</h1>
      <p className="mb-6 mt-1 text-slate-300">{operator.name} · {ctx.storeName}</p>
      <input key={String(password)} autoFocus className={field} type="password" autoComplete="off"
        aria-label={password ? 'Senha' : 'PIN'} placeholder={password ? 'Sua senha' : 'PIN de 4 a 6 dígitos'}
        inputMode={password ? 'text' : 'numeric'} value={value} disabled={busy}
        onChange={e => setValue(password ? e.target.value : e.target.value.replace(/\D/g, '').slice(0, 6))} />
      {error && <p className="mt-3 text-sm text-rose-200" role="alert">{error}</p>}
      <button type="submit" className={primary + ' mt-5'} disabled={!valid || busy}>
        {busy ? <Loader2 className="animate-spin" /> : 'Desbloquear'}
      </button>
      <div className="mt-3 flex flex-wrap justify-between gap-2">
        <button type="button" hidden={!!operator.ownerEmail} className={link} disabled={busy} onClick={() => {
          setValue(''); setError(''); setPassword(!password);
        }}>{password ? 'Usar PIN' : 'Sem PIN? Usar senha'}</button>
        <button type="button" disabled={busy} className={link} onClick={logout}>Trocar operador</button>
      </div>
    </form>
  );
}
