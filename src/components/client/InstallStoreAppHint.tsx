import React, { useCallback, useEffect, useRef, useState, useSyncExternalStore } from 'react';
import { Share, X, MoreVertical, Download } from 'lucide-react';
import { StoreLogo } from './StoreLogo';
import { InstallProgress } from '../pwa/InstallProgress';
import {
  OPEN_APP_BUTTON_LABEL,
  clearPersistedInstallStart,
  persistInstallStart,
  progressAt,
  readPersistedInstallStart,
} from '../../lib/pwa/installProgress';
import { consumeOpenAttempt, rememberOpenAttempt, openInstalledApp, detectInstalledApp } from '../../lib/pwa/openInstalledApp';
import { storeStartUrl } from '../../lib/pwa/storeManifest';
import {
  detectPlatform, isStandalone, supportsNativeInstall,
  isMarkedInstalled, markInstalled, getDeferredPrompt, clearDeferredPrompt, subscribeInstall, wasAppInstalledEvent,
  decideInvite, readInvite, recordInvite, recordAccepted, isEditableFocused, onInviteTrigger, activeKey,
  InviteKind, InviteTrigger, INVITE_ACTIVE_MS, inviteSurface,
  InstallPhase, INSTALL_MIN_MS, installPhaseCopy, nextInstallPhase,
} from '../../lib/pwa/installState';

interface Props {
  tenantId: string; storeName: string; color: string; logoUrl?: string; hidden?: boolean; busy?: boolean;
  /** Distância (px) da borda inferior: mantém o convite acima da navegação inferior/barra da sacola. */
  bottomOffset?: number;
  audience?: 'customer' | 'driver' | 'waiter' | 'kitchen';
  startPath?: string;
}

/**
 * Convite de instalação do app da loja. Prioriza a instalação nativa do Chrome (evento beforeinstallprompt);
 * instruções manuais somente em navegadores sem suporte à API. Volta nos momentos-chave até instalação real
 * (appinstalled / modo standalone). Nunca bloqueia a compra.
 */
/** URL inicial da loja atual (/app/<slug>/?source=pwa), usada pelo botão "Abrir app". */
function currentStartPath(): string {
  const m = window.location.pathname.match(/^\/app\/([^/]+)/);
  return m ? storeStartUrl(decodeURIComponent(m[1])) : '/';
}
/** Somente fora de produção: ?pwa_test_phase=open força a barra "Abrir app" (capturas). */
function testOpenBar(): boolean {
  if (import.meta.env.PROD) return false;
  try { return new URLSearchParams(window.location.search).get('pwa_test_phase') === 'open'; } catch { return false; }
}
/** Somente para capturas/testes fora de produção: ?pwa_test_phase=installing|slow|finishing|done. */
function testPhase(): InstallPhase | null {
  if (import.meta.env.PROD) return null;
  try { const v = new URLSearchParams(window.location.search).get('pwa_test_phase'); return v === 'installing' || v === 'slow' || v === 'finishing' || v === 'done' ? v : null; } catch { return null; }
}

/** Tempo máximo esperando o Chrome liberar o convite nativo depois do toque em Instalar. */
export const PROMPT_WAIT_MS = 8000;

/** App do entregador: garante o manifesto próprio mesmo após navegação interna (sem recarregar). */
export function ensureDriverManifest(d: Document) {
  let link = d.querySelector<HTMLLinkElement>('link[rel="manifest"]');
  if (!link) { link = d.createElement('link'); link.rel = 'manifest'; d.head.appendChild(link); }
  if (link.getAttribute('href') !== '/driver.webmanifest') link.setAttribute('href', '/driver.webmanifest');
}

export const InstallStoreAppHint: React.FC<Props> = ({ tenantId, storeName, color, logoUrl, hidden, busy, bottomOffset, audience = 'customer', startPath }) => {
  // Com bottomOffset, a posição vem do estilo (acima da navegação); sem ele, mantém bottom-2/bottom-3.
  const offsetStyle: React.CSSProperties | undefined = bottomOffset != null
    ? { bottom: `calc(${Math.max(0, Math.round(bottomOffset))}px + env(safe-area-inset-bottom, 0px))` }
    : undefined;
  const deferred = useSyncExternalStore(subscribeInstall, getDeferredPrompt, () => null);
  const appInstalledEvt = useSyncExternalStore(subscribeInstall, wasAppInstalledEvent, () => false);
  const [installed, setInstalled] = useState(() => isMarkedInstalled(localStorage, tenantId) || (audience === 'customer' && (isStandalone(window) || wasAppInstalledEvent())));
  const [invite, setInvite] = useState<{ kind: InviteKind; trigger: InviteTrigger } | null>(null);
  const [help, setHelp] = useState(false);
  const [nativeNotice, setNativeNotice] = useState(false);
  // Clique em Instalar antes do Chrome liberar o convite nativo: espera em vez de mostrar erro.
  const [waitingPrompt, setWaitingPrompt] = useState<number | null>(null);
  const prompting = useRef(false);
  useEffect(() => { if (deferred) { setHelp(false); setNativeNotice(false); } }, [deferred]);
  // O convite nativo chegou durante a espera: dispara na sequência (ainda dentro do gesto, quando possível).
  useEffect(() => {
    if (waitingPrompt == null || !deferred) return;
    setWaitingPrompt(null);
    void runPrompt(deferred);
  }, [waitingPrompt, deferred]);
  useEffect(() => {
    if (waitingPrompt == null) return;
    const id = window.setTimeout(() => { setWaitingPrompt(null); setNativeNotice(true); setHelp(true); }, PROMPT_WAIT_MS);
    return () => window.clearTimeout(id);
  }, [waitingPrompt]);
  const barDismissed = false; // barra não é mais dispensável: fica até instalar
  const [installStart, setInstallStart] = useState<number | null>(() => {
    const persisted = readPersistedInstallStart(sessionStorage, tenantId);
    if (persisted != null) return persisted;
    const at = readInvite(localStorage, tenantId).acceptedAt;
    return at != null && Date.now() - at < INSTALL_MIN_MS ? persistInstallStart(sessionStorage, tenantId, at) : null;
  });
  const [phase, setPhase] = useState<InstallPhase>(() => {
    const tp = testPhase();
    if (tp) return tp;
    if (installStart != null) return progressAt(Date.now() - installStart) >= 100 ? 'done' : 'installing';
    return 'idle';
  });
  const [doneClosed, setDoneClosed] = useState(false);
  const [appDetected, setAppDetected] = useState(() => testOpenBar());
  const [openBarClosed, setOpenBarClosed] = useState(false);
  const [openHelp, setOpenHelp] = useState(false);
  useEffect(() => { if (consumeOpenAttempt(sessionStorage, tenantId)) setOpenHelp(true); }, [tenantId]);
  const standalone = isStandalone(window);
  const platform = detectPlatform(navigator.userAgent);
  const blockedRef = useRef(false);
  blockedRef.current = !!hidden || !!busy;

  // Instalado só por appinstalled ou execução em modo standalone (nunca por clique/fechamento).
  useEffect(() => {
    if (standalone || appInstalledEvt) { markInstalled(localStorage, tenantId); setInstalled(true); }
    if (appInstalledEvt && !standalone) {
      const start = persistInstallStart(sessionStorage, tenantId, Date.now());
      setInstallStart(s => s ?? start);
      setPhase(p => (p === 'done' ? 'done' : 'installing'));
    }
  }, [standalone, appInstalledEvt, tenantId]);
  // Durante a instalação: app detectado (getInstalledRelatedApps) ou modo standalone também confirmam.
  useEffect(() => {
    if (phase !== 'installing' && phase !== 'slow' || testPhase()) return;
    let alive = true;
    const check = () => {
      if (isStandalone(window)) { markInstalled(localStorage, tenantId); setInstalled(true); return; }
      detectInstalledApp().then(v => { if (alive && v === true) { markInstalled(localStorage, tenantId); setInstalled(true); } }).catch(() => {});
    };
    const id = window.setInterval(check, 2000);
    const onVis = () => { if (document.visibilityState === 'visible') check(); };
    document.addEventListener('visibilitychange', onVis);
    window.addEventListener('focus', check);
    check();
    return () => { alive = false; window.clearInterval(id); document.removeEventListener('visibilitychange', onVis); window.removeEventListener('focus', check); };
  }, [phase, tenantId]);
  // Visitas posteriores no navegador: detecta o app já instalado (Chrome Android, via related_applications).
  useEffect(() => {
    if (standalone || appInstalledEvt) return;
    let alive = true;
    const check = () => {
      detectInstalledApp().then(v => {
        if (!alive || wasAppInstalledEvent()) return;
        if (v === true) {
          markInstalled(localStorage, tenantId);
          setInstalled(true);
          setAppDetected(true);
          setInvite(null);
        } else if (v === false && audience === 'customer' && !testOpenBar()) {
          try { localStorage.removeItem(`deliverychannel_pwa_installed_${tenantId}`); } catch { /* ignora */ }
          setInstalled(false);
          setAppDetected(false);
          setOpenBarClosed(false);
        }
      });
    };
    const onVisible = () => { if (document.visibilityState === 'visible') check(); };
    check();
    document.addEventListener('visibilitychange', onVisible);
    return () => { alive = false; document.removeEventListener('visibilitychange', onVisible); };
  }, [standalone, appInstalledEvt, tenantId, audience]);
  const openApp = () => {
    rememberOpenAttempt(sessionStorage, tenantId);
    openInstalledApp(startPath || currentStartPath(), {
      location: window.location, document, userAgent: navigator.userAgent,
      setTimeout: (fn, ms) => window.setTimeout(fn, ms),
      onStillVisible: () => setOpenHelp(true),
    });
  };
  const openHint = openHelp && <p data-testid="open-app-hint" role="status" className="mt-1.5 text-xs text-neutral-400 leading-snug">Abra pelo ícone {storeName} na tela inicial do celular</p>;
  const openButton = (
    <button type="button" onClick={openApp} data-testid="open-installed-app"
      className="shrink-0 rounded-full bg-[#a8c7fa] px-4 py-1.5 text-sm font-semibold text-[#062e6f] transition active:scale-95 active:brightness-90 hover:brightness-105">{OPEN_APP_BUTTON_LABEL}</button>
  );

  // Diagnóstico: avisa no console quando o manifesto da loja não carrega (sem ele o Chrome não oferece instalação).
  useEffect(() => {
    const href = document.querySelector<HTMLLinkElement>('link[rel="manifest"]')?.href;
    if (!href || href.startsWith('data:') || typeof fetch !== 'function') return;
    fetch(href, { credentials: 'same-origin' }).then(r => {
      if (!r.ok) console.warn(`[PWA] Manifesto da loja indisponível (HTTP ${r.status}): ${href}. O Chrome não oferecerá a instalação nativa.`);
    }).catch(err => console.warn('[PWA] Falha ao buscar o manifesto da loja:', href, err));
  }, [tenantId, audience]);
  // Se o app foi removido do aparelho, o navegador volta a oferecer beforeinstallprompt: volta a convidar.
  useEffect(() => {
    if (deferred && installed && !standalone && !appInstalledEvt) {
      try { localStorage.removeItem(`deliverychannel_pwa_installed_${tenantId}`); } catch { /* ignora */ }
      setInstalled(false);
      if (audience === 'customer') { setAppDetected(false); setOpenBarClosed(false); }
    }
  }, [deferred, installed, standalone, appInstalledEvt, tenantId, audience]);

  const tryInvite = useCallback((trigger: InviteTrigger) => {
    const kind = decideInvite({
      now: Date.now(), trigger, record: readInvite(localStorage, tenantId), audience: audience === 'driver' ? 'driver' : 'customer',
      installed: (audience === 'customer' ? installed : isMarkedInstalled(localStorage, tenantId)) || wasAppInstalledEvent(), standalone: isStandalone(window),
      busy: blockedRef.current || isEditableFocused(document),
    });
    if (!kind) return;
    recordInvite(localStorage, tenantId, Date.now());
    setHelp(false);
    setInvite({ kind, trigger });
  }, [tenantId, audience, installed]);

  // Cada carregamento/visita: convite após a identidade da loja carregar (pequeno atraso).
  useEffect(() => { const id = window.setTimeout(() => tryInvite('visit'), 1200); return () => window.clearTimeout(id); }, [tryInvite]);
  useEffect(() => onInviteTrigger(tryInvite), [tryInvite]);
  // Fecha convites abertos se o checkout/form abrir.
  useEffect(() => { if (hidden || busy) setInvite(null); }, [hidden, busy]);

  // Navegação ativa: aba visível + interação nos últimos 30 s; a cada 3 min ativos, tenta convidar.
  useEffect(() => {
    if (installed || standalone) return;
    const key = activeKey(tenantId);
    let lastAct = Date.now();
    const act = () => { lastAct = Date.now(); };
    const evs = ['pointerdown', 'keydown', 'scroll', 'touchstart'] as const;
    evs.forEach(e => window.addEventListener(e, act, { passive: true }));
    const id = window.setInterval(() => {
      if (document.visibilityState !== 'visible' || Date.now() - lastAct > 30000) return;
      let ms = 0;
      try { ms = Number(sessionStorage.getItem(key)) || 0; } catch { /* ignora */ }
      ms += 5000;
      if (ms >= INVITE_ACTIVE_MS) { ms = 0; tryInvite('active'); }
      try { sessionStorage.setItem(key, String(ms)); } catch { /* ignora */ }
    }, 5000);
    return () => { window.clearInterval(id); evs.forEach(e => window.removeEventListener(e, act)); };
  }, [installed, standalone, tenantId, tryInvite]);

  const effectivePhase: InstallPhase = phase === 'idle' && appInstalledEvt && !standalone ? 'installing' : phase;
  const copy = installPhaseCopy(effectivePhase, storeName, audience);
  if (copy && !hidden && (effectivePhase !== 'done' || !doneClosed)) {
    const tp = testPhase();
    const forceElapsedMs = tp ? (tp === 'done' || tp === 'finishing' ? INSTALL_MIN_MS : 25_000) : null;
    return (
      <InstallProgress
        appId={tenantId}
        appName={storeName}
        startPath={startPath || currentStartPath()}
        startedAt={installStart}
        forceElapsedMs={forceElapsedMs}
        logo={<StoreLogo logoUrl={logoUrl} name={storeName} color={color} className="w-10 h-10 shrink-0 rounded-xl" />}
        subtitle={copy.subtitle}
        onComplete={() => setPhase('done')}
        onClose={() => {
          setDoneClosed(true);
          setPhase('idle');
          clearPersistedInstallStart(sessionStorage, tenantId);
        }}
        className={offsetStyle ? '' : 'bottom-2'}
        style={offsetStyle}
      />
    );
  }

  // App já instalado (marca local ou detectado) e aberto no navegador: barra "Abrir o app" no lugar de "Instalar".
  if (!standalone && !hidden && !openBarClosed && (appDetected || (installed && effectivePhase === 'idle'))) {
    return (
      <div data-testid="open-app-bar" role="region" aria-label={`Abrir app ${storeName}`} className={`fixed inset-x-0 z-[120] px-3 flex justify-center pointer-events-none ${offsetStyle ? '' : 'bottom-2'}`} style={offsetStyle}>
        <div className="pointer-events-auto w-full max-w-sm rounded-2xl bg-[#2b2b2e] text-white shadow-[0_8px_24px_rgba(0,0,0,0.35)] ring-1 ring-white/5 px-3 py-2.5">
          <div className="flex items-center gap-3">
            <StoreLogo logoUrl={logoUrl} name={storeName} color={color} className="w-10 h-10 shrink-0 rounded-xl" />
            <div className="min-w-0 flex-1">
              <p className="text-[15px] font-semibold leading-tight break-words">{storeName}</p>
              <p className="text-xs text-neutral-400 leading-tight mt-0.5">{audience === 'driver' ? 'Você já tem o app do entregador.' : 'Você já tem o app. Peça por ele.'}</p>
            </div>
            {openButton}
            <button type="button" aria-label="Fechar" onClick={() => setOpenBarClosed(true)} className="shrink-0 -mr-1 p-1 text-neutral-400 hover:text-white"><X className="h-4 w-4" /></button>
          </div>
          {openHint}
        </div>
      </div>
    );
  }

  const surface = inviteSurface({ installed, standalone, hidden: !!hidden, inviteOpen: !!invite, nativeAvailable: !!deferred, barDismissed });
  if (surface === 'none') return null;

  const closeModal = () => { setInvite(null); setHelp(false); };
  const install = async () => {
    if (prompting.current) return;
    const ev = getDeferredPrompt();
    if (!ev) {
      if (!supportsNativeInstall(window)) { setHelp(true); return; }
      if (audience === 'driver') ensureDriverManifest(document);
      setNativeNotice(false);
      setWaitingPrompt(Date.now());
      return;
    }
    return runPrompt(ev);
  };
  async function runPrompt(ev: NonNullable<ReturnType<typeof getDeferredPrompt>>) {
    if (prompting.current) return;
    prompting.current = true;
    setHelp(false);
    setNativeNotice(false);
    let choice;
    try {
      // Sem await ou tela intermediária antes de prompt(): preserva a ativação do clique.
      const result = ev.prompt();
      clearDeferredPrompt(); // o evento só pode ser usado uma vez
      await result;
      choice = await ev.userChoice;
    } catch {
      clearDeferredPrompt();
      setNativeNotice(true);
      return;
    } finally { prompting.current = false; }
    if (choice?.outcome === 'accepted') {
      const now = Date.now();
      recordAccepted(localStorage, tenantId, now);
      const start = persistInstallStart(sessionStorage, tenantId, now);
      setDoneClosed(false);
      setInstallStart(start);
      setPhase(p => nextInstallPhase(p, 'accepted'));
      closeModal();
      return;
    }
    setPhase(p => nextInstallPhase(p, 'dismissed'));
    closeModal();
  }

  const steps = platform === 'android-chrome' || platform === 'android-other';
  const instructions = (
    <div data-testid="install-instructions" className="mt-3 rounded-xl bg-white/5 border border-white/10 p-3.5 text-[13px] leading-snug text-neutral-200 text-left">
      {steps && <>
        <p className="text-[15px] font-semibold text-white mb-2.5">Instale em 2 toques</p>
        {platform === 'android-other' && <p className="mb-2 text-neutral-300">Funciona melhor no <b>Google Chrome</b>.</p>}
        <ol className="space-y-2">
          <li className="flex items-center gap-2.5"><span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-full bg-white/10"><MoreVertical className="h-4 w-4" /></span><span><b>1.</b> Toque em <b>⋮</b> no canto superior direito</span></li>
          <li className="flex items-center gap-2.5"><span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-full bg-white/10"><Download className="h-4 w-4" /></span><span><b>2.</b> Toque em <b>“Instalar app”</b></span></li>
        </ol>
        <p data-testid="install-not-shortcut" className="mt-2 text-xs text-neutral-300">Se o Chrome perguntar, escolha <b>“Instalar”</b> (não “Criar atalho”): assim o app recebe as novidades da loja.</p>
      </>}
      {platform === 'ios-safari' && <p className="flex flex-wrap items-center gap-1">No Safari, toque em <Share className="inline h-4 w-4" /> <b>Compartilhar</b> e depois em <b>Adicionar à Tela de Início</b>.</p>}
      {platform === 'ios-other' && <p>No iPhone, a instalação é feita pelo <b>Safari</b>. Abra este link no Safari, toque em <b>Compartilhar</b> → <b>Adicionar à Tela de Início</b>.</p>}
      {platform === 'desktop' && <p>Abra este link no navegador do seu celular (Chrome no Android ou Safari no iPhone) para instalar {audience === 'driver' ? 'o app do entregador' : 'o app da loja'}.</p>}
      <p className="mt-3 text-xs text-neutral-400">É rápido, gratuito e não ocupa quase nada de espaço.</p>
      <button type="button" data-testid="install-help-ok" onClick={() => setHelp(false)}
        className="mt-3 w-full rounded-full bg-white/10 py-2 text-sm font-semibold text-white active:scale-[0.98] active:bg-white/20 transition">Entendi</button>
    </div>
  );

  const card = surface !== 'fallback-bar';
  const t = invite?.trigger;
  const line = audience === 'driver' ? 'Instale o app do entregador para receber as corridas mais rápido' : !card ? 'Mais praticidade para pedir de novo.' : t === 'order' ? 'Acompanhe seu pedido pelo app' : t === 'cart' ? 'Peça mais rápido da próxima vez' : 'Abra a loja com um toque na tela inicial';
  return (
    <div data-testid={card ? 'install-store-app-card' : 'install-store-app-banner'} data-surface={surface} data-trigger={t}
      role={card ? 'dialog' : 'region'} aria-label={`Instalar app ${storeName}`}
      className={`fixed inset-x-0 z-[120] px-3 pointer-events-none flex justify-center ${offsetStyle ? '' : card ? 'bottom-3' : 'bottom-2'}`} style={offsetStyle}>
      <div className="pointer-events-auto w-full max-w-sm rounded-2xl bg-[#2b2b2e] text-white shadow-[0_8px_24px_rgba(0,0,0,0.35)] ring-1 ring-white/5 px-3 py-2.5">
        <div className="flex items-center gap-3">
          <StoreLogo logoUrl={logoUrl} name={storeName} color={color} className="w-10 h-10 shrink-0 rounded-xl" />
          <div className="min-w-0 flex-1">
            <p className="text-[15px] font-semibold leading-tight break-words">{storeName}</p>
            <p className="text-xs text-neutral-400 leading-tight mt-0.5">{line}</p>
          </div>
          {phase !== 'installing' && <button type="button" onClick={install} data-testid="install-primary" aria-pressed={help}
            className={`shrink-0 rounded-full px-4 py-1.5 text-sm font-semibold transition active:scale-95 active:brightness-90 hover:brightness-105 ${help ? 'bg-[#7fa6e8] text-[#041e49] ring-2 ring-white/30' : 'bg-[#a8c7fa] text-[#062e6f]'}`}>Instalar</button>}
          {card ? <button type="button" aria-label="Fechar" data-testid="install-continue" onClick={closeModal}
            className="shrink-0 -mr-1 p-1 text-neutral-400 hover:text-white"><X className="h-4 w-4" /></button>
            : help ? <button type="button" aria-label="Fechar instruções" onClick={() => setHelp(false)}
            className="shrink-0 -mr-1 p-1 text-neutral-400 hover:text-white"><X className="h-4 w-4" /></button> : null}
        </div>
        {help && instructions}
        {waitingPrompt != null && (
          <div data-testid="install-waiting" role="status" aria-live="polite" className="mt-2">
            <p className="text-xs text-neutral-300">Preparando a instalação…</p>
            <div className="mt-1.5 h-1.5 overflow-hidden rounded-full bg-white/10"><div className="h-full w-1/3 animate-pulse rounded-full bg-[#a8c7fa]" /></div>
          </div>
        )}
        {nativeNotice && <p role="status" data-testid="install-native-notice" className="mt-2 text-xs text-neutral-300">{help ? 'Não deu para iniciar a instalação automática neste navegador. Siga os passos abaixo.' : 'Não foi possível iniciar a instalação. Toque em Instalar de novo.'}</p>}
      </div>
    </div>
  );
};

