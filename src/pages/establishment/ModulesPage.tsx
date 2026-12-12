import {useAppearanceAccess} from '../../pdv/appearance/access';
import React, { useEffect, useMemo, useRef, useState } from 'react';
import {
  AlertTriangle, ArrowRight, Bike, CalendarCheck, CalendarClock, ChartLine, Check, ChefHat, Clapperboard, ConciergeBell, CreditCard,
  FileText, Footprints, Gift, LoaderCircle, Lock, MessageCircle, MonitorSmartphone, Percent, Plug, PlusCircle, Printer, QrCode,
  ReceiptText, Repeat, Replace, Scale, ScanBarcode, Shirt, ShoppingBag, Sparkles, Store, Truck, Utensils, Wallet, Wand2,
} from 'lucide-react';
import { useAuth } from '../../context/AuthContext';
import { useToast } from '../../context/ToastContext';
import { BUSINESS_TYPES, BusinessType, MODULES, presetModuleKeys } from '../../lib/modules';
import { tenantModuleRepository } from '../../repositories/tenantModuleRepository';
import { useToolAccess } from '../../hooks/useToolAccess';
import { TOOLS_CHANGED_EVENT } from '../../lib/tools/events';
import { Button } from '../../components/ui/Button';
import { SalonSetupPanel } from '../../components/establishment/SalonSetupPanel';
import { salonPermissions } from '../../components/establishment/salonSetup';
import {
  APP_INCLUDED_FEATURES, TOOL_BUNDLES, TOOL_CATALOG, TOOL_STORE_CATEGORIES, getTool,
  type ToolBundle, type ToolDefinition, type ToolKey, type ToolStoreCategoryId,
} from '../../lib/tools/catalog';
import { BUILD_PHASE_ALL_TOOLS_FREE, canToggleTools, TOOL_NAV_ITEMS, type ToolAccessDecision } from '../../lib/tools/access';

const ICONS: Record<string, React.ComponentType<{ className?: string }>> = {
  Bike, CalendarCheck, CalendarClock, ChartLine, ChefHat, Clapperboard, ConciergeBell, CreditCard, FileText, Footprints, Gift,
  MessageCircle, MonitorSmartphone, Percent, Plug, PlusCircle, Printer, QrCode, ReceiptText, Repeat, Replace, Scale, ScanBarcode,
  Shirt, ShoppingBag, Store, Truck, Utensils, Wallet,
};

const ToolIcon: React.FC<{ name: string; soon?: boolean; size?: 'md' | 'lg' }> = ({ name, soon, size = 'md' }) => {
  const Icon = ICONS[name] || Sparkles;
  return (
    <span className={`grid shrink-0 place-items-center rounded-2xl ring-1 ${size === 'lg' ? 'h-12 w-12' : 'h-11 w-11'} ${
      soon ? 'bg-slate-50 text-slate-400 ring-slate-100' : 'bg-gradient-to-br from-emerald-50 to-emerald-100/60 text-emerald-700 ring-emerald-100'
    }`}>
      <Icon className={size === 'lg' ? 'h-6 w-6' : 'h-5 w-5'} />
    </span>
  );
};

const STATUS_LABEL: Record<ToolAccessDecision['status'], string> = { active: 'Ativo', available: 'Disponível', soon: 'Em breve' };

const StatusBadge: React.FC<{ status: ToolAccessDecision['status'] }> = ({ status }) => (
  <span
    data-testid="tool-status"
    className={`inline-flex items-center gap-1 rounded-full px-2 py-0.5 text-[10.5px] font-bold ${
      status === 'active' ? 'bg-emerald-600 text-white' : status === 'available' ? 'bg-emerald-50 text-emerald-800 ring-1 ring-emerald-200' : 'bg-slate-100 text-slate-500'
    }`}
  >
    {status === 'active' && <Check className="h-3 w-3" />}
    {STATUS_LABEL[status]}
  </span>
);

/** Preço reservado: nenhuma ferramenta tem preço definido ainda. */
const PriceTag: React.FC = () => (
  <span data-testid="tool-price" className="inline-flex items-center rounded-full bg-amber-50 px-2 py-0.5 text-[10.5px] font-semibold text-amber-800 ring-1 ring-amber-100">
    Preço em breve
  </span>
);

const Switch: React.FC<{ checked: boolean; label: string; disabled?: boolean; busy?: boolean; onChange: () => void }> = ({ checked, label, disabled, busy, onChange }) => (
  <button
    type="button"
    role="switch"
    aria-checked={checked}
    aria-label={`${checked ? 'Desativar' : 'Ativar'} ${label}`}
    disabled={disabled}
    onClick={onChange}
    className={`relative inline-flex h-6 w-11 shrink-0 items-center rounded-full transition-colors focus:outline-none focus-visible:ring-2 focus-visible:ring-emerald-500/40 disabled:cursor-not-allowed disabled:opacity-50 ${
      checked ? 'bg-emerald-600' : 'bg-gray-300'
    }`}
  >
    {busy
      ? <LoaderCircle className="absolute left-1/2 h-4 w-4 -translate-x-1/2 animate-spin text-white" />
      : <span className={`inline-flex h-4 w-4 transform items-center justify-center rounded-full bg-white shadow transition-transform ${checked ? 'translate-x-6' : 'translate-x-1'}`}>
          {checked && <Check className="h-3 w-3 text-emerald-700" />}
        </span>}
  </button>
);

type Filter = 'all' | 'active' | ToolStoreCategoryId;

export const ModulesPage: React.FC<{ onNavigate?: (tab: string) => void; onNavigateRoute?: (tab: string, sub?: string) => void }> = ({ onNavigate, onNavigateRoute }) => {
  const { activeTenant, activeRole } = useAuth();
  const appearance = useAppearanceAccess(activeTenant?.id, activeRole);
  const { showToast } = useToast();
  const toolAccess = useToolAccess();
  const { decide, setActivation, modulesAvailable, modulesLoading } = toolAccess;
  const refreshModules = toolAccess.modulesState.refresh;
  const currentTenant = useRef(activeTenant?.id);
  currentTenant.current = activeTenant?.id;
  const [businessType, setBusinessType] = useState<BusinessType>('OUTRO');
  const [savedBusinessType, setSavedBusinessType] = useState<BusinessType | null>(null);
  const [savingKey, setSavingKey] = useState<string | null>(null);
  const [savingPreset, setSavingPreset] = useState(false);
  const [showSalonSetup, setShowSalonSetup] = useState(false);
  const [filter, setFilter] = useState<Filter>('all');
  const canChange = canToggleTools(activeRole);
  const salonAccess = salonPermissions(activeRole);

  useEffect(() => {
    let mounted = true;
    if (!activeTenant?.id || !modulesAvailable) return;
    tenantModuleRepository.getForTenant(activeTenant.id).then(snapshot => {
      if (!mounted) return;
      setSavedBusinessType(snapshot.businessType);
      setBusinessType(snapshot.businessType || 'OUTRO');
    }).catch(error => {
      showToast({ type: 'error', title: 'Falha ao carregar ferramentas', message: error.message || 'Tente novamente.' });
    });
    return () => { mounted = false; };
  }, [activeTenant?.id, modulesAvailable, showToast]);

  const decisions = useMemo(() => new Map(TOOL_CATALOG.map(tool => [tool.key, decide(tool.key)])), [decide]);
  const counts = useMemo(() => {
    let active = 0, available = 0, soon = 0;
    for (const d of decisions.values()) { if (d.status === 'active') active++; else if (d.status === 'available') available++; else soon++; }
    return { active, available, soon };
  }, [decisions]);

  if (!activeTenant || !modulesAvailable) return null;

  const openTab = (tab: string, sub?: string) => {
    if (sub && onNavigateRoute) onNavigateRoute(tab, sub);
    else onNavigate?.(tab);
  };

  const toggle = async (tool: ToolDefinition, nextEnabled?: boolean): Promise<boolean> => {
    if (!canChange || savingKey || tool.availability !== 'ready') return false;
    const tenantId = activeTenant.id;
    const current = decisions.get(tool.key)!;
    const enable = nextEnabled ?? !current.activated;
    setSavingKey(tool.key);
    try {
      const result = await setActivation(tool.key, enable);
      if (currentTenant.current !== tenantId) return false;
      const also = result.alsoEnabled.map(key => getTool(key).label);
      showToast({
        type: 'success',
        title: enable ? `${tool.label} ativado` : `${tool.label} desativado`,
        message: enable
          ? `${also.length ? `${also.join(', ')} também foi ligado. ` : ''}A ferramenta já aparece em Minhas ferramentas.`
          : 'Seus dados e histórico foram preservados. Ao reativar, tudo volta.',
      });
      return true;
    } catch (error) {
      if (currentTenant.current === tenantId) {
        showToast({ type: 'error', title: 'Não foi possível alterar a ferramenta', message: error instanceof Error ? error.message : 'Tente novamente.' });
      }
      return false;
    } finally {
      if (currentTenant.current === tenantId) setSavingKey(null);
    }
  };

  const enableBundle = async (bundle: ToolBundle) => {
    if (!canChange || savingKey) return;
    const pending = bundle.tools.filter(key => getTool(key).availability === 'ready' && !decisions.get(key)?.activated);
    for (const key of pending) {
      const ok = await toggle(getTool(key), true);
      if (!ok) return;
    }
  };

  const handleApplyPreset = async () => {
    if (!canChange || savedBusinessType === businessType || savingPreset) return;
    const label = BUSINESS_TYPES.find(type => type.key === businessType)?.label || businessType;
    if (!window.confirm(`Aplicar a sugestão de ferramentas para ${label}? As ferramentas existentes não serão desativadas.`)) return;
    setSavingPreset(true);
    try {
      await tenantModuleRepository.applyPreset(activeTenant.id, businessType);
      setSavedBusinessType(businessType);
      await refreshModules({ silent: true });
      window.dispatchEvent(new Event(TOOLS_CHANGED_EVENT));
      showToast({ type: 'success', title: 'Sugestão aplicada', message: 'As ferramentas sugeridas foram ligadas. Nenhuma ferramenta existente foi desativada.' });
    } catch (error) {
      showToast({ type: 'error', title: 'Falha ao aplicar a sugestão', message: error instanceof Error ? error.message : 'Tente novamente.' });
    } finally {
      setSavingPreset(false);
    }
  };

  const toolActions = (tool: ToolDefinition, d: ToolAccessDecision) => {
    if (!d.usable) return null;
    const actions: Array<{ label: string; onClick: () => void; testId: string }> = [];
    for (const item of TOOL_NAV_ITEMS.filter(nav => nav.tool === tool.key)) {
      if (item.target.kind === 'path') {
        if (item.roles?.includes(activeRole as never)) actions.push({ label: 'Abrir app', testId: `tool-open-${item.id}`, onClick: () => window.location.assign((item.target as { path: string }).path) });
      } else if (!(tool.configure && item.target.tab === tool.configure.tab && item.target.sub === tool.configure.sub)) {
        const target = item.target;
        actions.push({ label: `Abrir ${item.label}`, testId: `tool-open-${item.id}`, onClick: () => openTab(target.tab, target.sub) });
      }
    }
    if (tool.key === 'kds' && decide('pickup').usable) {
      actions.push({ label: 'TV de chamada', testId: 'tool-open-tv', onClick: () => openTab('est-marketing', 'pickup-qr') });
    }
    if (tool.key === 'pos' && appearance) actions.push({ label: 'Aparência do PDV', testId: 'tool-configure-pdv', onClick: () => openTab('est-pdv-appearance') });
    if (tool.configure && activeRole === 'OWNER') {
      const configure = tool.configure;
      actions.push({ label: configure.label, testId: `tool-configure-${tool.key}`, onClick: () => openTab(configure.tab, configure.sub) });
    }
    if (tool.key === 'dine_in' && salonAccess.canManageSalon) {
      actions.push({ label: showSalonSetup ? 'Fechar configuração' : 'Configurar salão', testId: 'tool-configure-dine_in', onClick: () => setShowSalonSetup(value => !value) });
    }
    if (!actions.length) return null;
    return (
      <div className="flex flex-wrap gap-1.5">
        {actions.map(action => (
          <button key={action.testId} type="button" data-testid={action.testId} onClick={action.onClick}
            className="inline-flex items-center gap-1 rounded-lg border border-emerald-200 bg-white px-2.5 py-1.5 text-[11.5px] font-bold text-emerald-800 transition hover:border-emerald-300 hover:bg-emerald-50">
            {action.label}<ArrowRight className="h-3 w-3" />
          </button>
        ))}
      </div>
    );
  };

  const renderCard = (tool: ToolDefinition) => {
    const d = decisions.get(tool.key)!;
    const soon = d.status === 'soon';
    const busy = savingKey === tool.key;
    const missing = (tool.requires || []).filter(dep => !decisions.get(dep)?.activated);
    return (
      <article
        key={tool.key}
        data-testid={`tool-card-${tool.key}`}
        className={`group relative flex flex-col gap-3 rounded-2xl border bg-white p-4 shadow-2xs transition-all duration-200 ${
          d.status === 'active' ? 'border-emerald-200 ring-1 ring-emerald-100' : soon ? 'border-gray-200/80' : 'border-gray-200/80 hover:-translate-y-0.5 hover:border-emerald-200 hover:shadow-md'
        }`}
      >
        <div className="flex items-start gap-3">
          <ToolIcon name={tool.icon} soon={soon} />
          <div className="min-w-0 flex-1">
            <div className="flex flex-wrap items-center gap-1.5">
              <h3 className={`text-[14px] font-black tracking-tight ${soon ? 'text-gray-600' : 'text-gray-900'}`}>{tool.label}</h3>
              <StatusBadge status={d.status} />
            </div>
            <p className="mt-1 text-[12.5px] leading-snug text-gray-600">{tool.tagline}</p>
          </div>
        </div>
        <ul className="space-y-1">
          {tool.highlights.map(item => (
            <li key={item} className="flex items-start gap-1.5 text-[12px] leading-snug text-gray-600">
              <Check className={`mt-0.5 h-3.5 w-3.5 shrink-0 ${soon ? 'text-slate-300' : 'text-emerald-600'}`} />{item}
            </li>
          ))}
        </ul>
        {!soon && missing.length > 0 && (
          <p className="rounded-lg bg-sky-50 px-2.5 py-1.5 text-[11.5px] text-sky-800" data-testid={`tool-requires-${tool.key}`}>
            Funciona junto com {missing.map(dep => getTool(dep).label).join(', ')}.{tool.key === 'waiter' && canChange ? ' Ao ativar, ligamos para você.' : ''}
          </p>
        )}
        {toolActions(tool, d)}
        <div className="mt-auto flex items-center justify-between gap-3 border-t border-gray-100 pt-3">
          <PriceTag />
          {soon ? (
            <span className="inline-flex items-center gap-1 text-[11.5px] font-semibold text-slate-400"><Lock className="h-3 w-3" /> Chega em breve</span>
          ) : (
            <label className="flex items-center gap-2">
              <span data-testid="tool-enable-label" className={`text-[12px] font-bold ${d.activated ? 'text-emerald-700' : 'text-gray-500'}`}>{d.activated ? 'Habilitado' : 'Habilitar'}</span>
              <Switch checked={d.activated} label={tool.label} busy={busy}
                disabled={!canChange || modulesLoading || Boolean(savingKey)}
                onChange={() => void toggle(tool)} />
            </label>
          )}
        </div>
      </article>
    );
  };

  const visibleCategories = TOOL_STORE_CATEGORIES.filter(category => filter === 'all' || filter === 'active' || filter === category.id);
  const toolsFor = (category: ToolStoreCategoryId) => TOOL_CATALOG.filter(tool =>
    tool.category === category && (filter !== 'active' || decisions.get(tool.key)?.status === 'active'))
    // Prontas primeiro; "Em breve" no fim de cada categoria (ordem estável do catálogo).
    .sort((a, b) => Number(a.availability !== 'ready') - Number(b.availability !== 'ready'));
  const presetLabels = presetModuleKeys(businessType).map(key => MODULES.find(module => module.key === key)?.label).filter(Boolean);
  const filters: Array<{ id: Filter; label: string }> = [
    { id: 'all', label: 'Todas' },
    { id: 'active', label: `Ativas (${counts.active})` },
    ...TOOL_STORE_CATEGORIES.map(category => ({ id: category.id as Filter, label: category.label })),
  ];

  return (
    <div className="mx-auto max-w-6xl space-y-6 pb-10" data-testid="tools-page">
      {/* Vitrine */}
      <header className="relative overflow-hidden rounded-3xl border border-emerald-100 bg-gradient-to-br from-emerald-700 via-emerald-700 to-emerald-900 p-5 text-white shadow-sm sm:p-7">
        <div className="pointer-events-none absolute -right-16 -top-16 h-56 w-56 rounded-full bg-white/10 blur-2xl" aria-hidden="true" />
        <div className="pointer-events-none absolute -bottom-20 right-24 h-40 w-40 rounded-full bg-emerald-400/20 blur-2xl" aria-hidden="true" />
        <div className="relative flex flex-col gap-5 sm:flex-row sm:items-end sm:justify-between">
          <div className="max-w-xl">
            <span className="inline-flex items-center gap-1.5 rounded-full bg-white/15 px-2.5 py-1 text-[11px] font-bold uppercase tracking-wider text-emerald-50 ring-1 ring-white/20">
              <Store className="h-3.5 w-3.5" /> Loja de ferramentas
            </span>
            <h1 className="mt-3 text-2xl font-black tracking-tight sm:text-3xl">Monte a operação da sua loja</h1>
            <p className="mt-2 text-[13.5px] leading-relaxed text-emerald-50/90">
              O aplicativo da loja já está incluso. Ligue só as ferramentas que você usa — elas aparecem na hora em Minhas ferramentas, no menu.
            </p>
          </div>
          <dl className="grid grid-cols-3 gap-2 sm:min-w-[300px]">
            {[
              { label: 'Ativas', value: counts.active },
              { label: 'Disponíveis', value: counts.available },
              { label: 'Em breve', value: counts.soon },
            ].map(stat => (
              <div key={stat.label} className="rounded-2xl bg-white/10 px-3 py-2.5 text-center ring-1 ring-white/15 backdrop-blur-sm">
                <dt className="text-[10.5px] font-semibold uppercase tracking-wider text-emerald-100/80">{stat.label}</dt>
                <dd className="mt-0.5 text-xl font-black" data-testid={`tools-count-${stat.label}`}>{stat.value}</dd>
              </div>
            ))}
          </dl>
        </div>
        {BUILD_PHASE_ALL_TOOLS_FREE && (
          <p className="relative mt-5 inline-flex items-center gap-2 rounded-xl bg-white/10 px-3 py-2 text-[12px] font-medium text-emerald-50 ring-1 ring-white/15" data-testid="tools-launch-note">
            <Sparkles className="h-4 w-4 shrink-0 text-amber-300" />
            Fase de lançamento: todas as ferramentas prontas estão liberadas. Os preços serão anunciados em breve.
          </p>
        )}
      </header>

      {!canChange && (
        <div className="flex items-center gap-2 rounded-2xl border border-amber-200 bg-amber-50 p-3 text-[12.5px] text-amber-800" role="status">
          <AlertTriangle className="h-4 w-4 shrink-0" />
          <span>Modo somente leitura. Apenas o proprietário pode ligar ou desligar as ferramentas.</span>
        </div>
      )}

      {/* Incluso no app */}
      <section aria-labelledby="tools-included" className="rounded-2xl border border-gray-200/80 bg-white p-4">
        <div className="flex flex-col gap-3 md:flex-row md:items-center">
          <div className="md:w-56 md:shrink-0">
            <h2 id="tools-included" className="text-[13px] font-black text-gray-900">Já incluso no seu aplicativo</h2>
            <p className="text-[12px] text-gray-500">Sem ferramenta à parte.</p>
          </div>
          <div className="flex flex-wrap gap-1.5">
            {APP_INCLUDED_FEATURES.map(feature => (
              <button key={feature.tab} type="button" onClick={() => onNavigate?.(feature.tab)}
                className="inline-flex items-center gap-1 rounded-full bg-gray-50 px-2.5 py-1 text-[11.5px] font-semibold text-gray-700 ring-1 ring-gray-200 transition hover:bg-emerald-50 hover:text-emerald-800 hover:ring-emerald-200">
                <Check className="h-3 w-3 text-emerald-600" />{feature.label}
              </button>
            ))}
          </div>
        </div>
      </section>

      {/* Pacotes */}
      <section aria-labelledby="tools-bundles">
        <div className="mb-3 flex items-end justify-between gap-3">
          <div>
            <h2 id="tools-bundles" className="text-[15px] font-black text-gray-900">Pacotes prontos</h2>
            <p className="text-[12.5px] text-gray-500">Combinações pensadas para cada tipo de operação.</p>
          </div>
        </div>
        <div className="grid gap-3 md:grid-cols-2">
          {TOOL_BUNDLES.map(bundle => {
            const pending = bundle.tools.filter(key => !decisions.get(key)?.activated);
            const complete = pending.length === 0;
            const busy = !!savingKey && bundle.tools.includes(savingKey as ToolKey);
            return (
              <article key={bundle.id} data-testid={`bundle-${bundle.id}`}
                className="relative flex flex-col gap-4 overflow-hidden rounded-2xl border border-emerald-100 bg-gradient-to-br from-white via-white to-emerald-50/70 p-5 shadow-2xs">
                <div className="flex items-start gap-3">
                  <ToolIcon name={bundle.icon} size="lg" />
                  <div className="min-w-0 flex-1">
                    <div className="flex flex-wrap items-center gap-1.5">
                      <h3 className="text-[16px] font-black tracking-tight text-gray-900">{bundle.label}</h3>
                      {complete && <StatusBadge status="active" />}
                    </div>
                    <p className="mt-1 text-[12.5px] text-gray-600">{bundle.tagline}</p>
                    <p className="mt-1 text-[11.5px] font-semibold text-emerald-700">Ideal para {bundle.idealFor.toLowerCase()}</p>
                  </div>
                </div>
                <ul className="grid gap-1.5 sm:grid-cols-2">
                  {bundle.tools.map(key => {
                    const on = decisions.get(key)?.activated;
                    return (
                      <li key={key} className="flex items-center gap-2 rounded-xl bg-white/80 px-2.5 py-2 text-[12px] font-semibold text-gray-700 ring-1 ring-gray-100">
                        <span className={`grid h-5 w-5 shrink-0 place-items-center rounded-full ${on ? 'bg-emerald-600 text-white' : 'bg-gray-100 text-gray-400'}`}>
                          <Check className="h-3 w-3" />
                        </span>
                        {getTool(key).label}
                      </li>
                    );
                  })}
                  {bundle.extras.map(extra => (
                    <li key={extra} className="flex items-center gap-2 rounded-xl bg-white/80 px-2.5 py-2 text-[12px] font-semibold text-gray-700 ring-1 ring-gray-100">
                      <span className="grid h-5 w-5 shrink-0 place-items-center rounded-full bg-emerald-50 text-emerald-600"><Sparkles className="h-3 w-3" /></span>
                      {extra}
                    </li>
                  ))}
                </ul>
                <div className="mt-auto flex flex-wrap items-center justify-between gap-3">
                  <PriceTag />
                  {complete ? (
                    <span className="text-[12px] font-bold text-emerald-700">Tudo ligado na sua loja</span>
                  ) : canChange ? (
                    <Button type="button" size="sm" variant="primary" isLoading={busy} disabled={Boolean(savingKey) || modulesLoading}
                      data-testid={`bundle-enable-${bundle.id}`} onClick={() => void enableBundle(bundle)}>
                      Ligar pacote ({pending.length})
                    </Button>
                  ) : (
                    <span className="text-[12px] font-semibold text-gray-500">{pending.length} para ligar</span>
                  )}
                </div>
              </article>
            );
          })}
        </div>
      </section>

      {/* Filtros */}
      <nav aria-label="Categorias de ferramentas" className="-mx-1 flex gap-1.5 overflow-x-auto px-1 pb-1 scrollbar-thin">
        {filters.map(item => (
          <button key={item.id} type="button" onClick={() => setFilter(item.id)} aria-pressed={filter === item.id}
            data-testid={`tools-filter-${item.id}`}
            className={`shrink-0 rounded-full px-3 py-1.5 text-[12px] font-bold transition ${
              filter === item.id ? 'bg-gray-900 text-white shadow-sm' : 'bg-white text-gray-600 ring-1 ring-gray-200 hover:bg-gray-50'
            }`}>
            {item.label}
          </button>
        ))}
      </nav>

      {visibleCategories.map(category => {
        const tools = toolsFor(category.id);
        if (!tools.length) return null;
        return (
          <section key={category.id} aria-labelledby={`tools-${category.id}`} data-testid={`tools-group-${category.id}`}>
            <div className="mb-3">
              <h2 id={`tools-${category.id}`} className="text-[15px] font-black text-gray-900">{category.label}</h2>
              <p className="text-[12.5px] text-gray-500">{category.description}</p>
            </div>
            <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
              {tools.map(renderCard)}
            </div>
            {category.id === 'salao' && showSalonSetup && (
              <div className="mt-3">
                <SalonSetupPanel
                  tenantId={activeTenant.id}
                  tenantName={activeTenant.name}
                  tenantSlug={activeTenant.slug}
                  canManageTables={salonAccess.canManageSalon}
                  canConfigure={salonAccess.canManageSalon}
                  canConfigureDeliveryCode={activeRole === 'OWNER'}
                  canManageServiceFeeModule={salonAccess.canManageServiceFeeModule}
                  canRegenerateQr={salonAccess.canRegenerateQr}
                  onConfigSaved={() => refreshModules({ silent: true })}
                />
              </div>
            )}
          </section>
        );
      })}

      {filter === 'active' && counts.active === 0 && (
        <div className="rounded-2xl border border-dashed border-emerald-200 bg-emerald-50/40 p-8 text-center" data-testid="tools-active-empty">
          <Sparkles className="mx-auto h-8 w-8 text-emerald-600" />
          <p className="mt-2 text-[14px] font-black text-gray-900">Nenhuma ferramenta ligada ainda</p>
          <p className="mt-1 text-[12.5px] text-gray-500">Seu aplicativo já está no ar. Comece pelo PDV ou pela Cozinha.</p>
          <button type="button" onClick={() => setFilter('all')} className="mt-3 text-[12.5px] font-bold text-emerald-700 hover:underline">Ver todas as ferramentas</button>
        </div>
      )}

      {/* Sugestão por tipo de negócio */}
      <section aria-labelledby="tools-preset" className="rounded-2xl border border-gray-200/80 bg-white p-4 sm:p-5">
        <div className="flex flex-col gap-4 md:flex-row md:items-center">
          <div className="flex items-start gap-3 md:w-72 md:shrink-0">
            <span className="grid h-10 w-10 shrink-0 place-items-center rounded-xl bg-violet-50 text-violet-700 ring-1 ring-violet-100"><Wand2 className="h-5 w-5" /></span>
            <div>
              <h2 id="tools-preset" className="text-[13.5px] font-black text-gray-900">Sugestão por tipo de negócio</h2>
              <p className="text-[12px] text-gray-500">Ligamos o essencial para o seu segmento. Nada é desligado.</p>
            </div>
          </div>
          <div className="flex flex-1 flex-col gap-2">
            <div className="flex flex-col gap-2 sm:flex-row sm:items-center">
              <label htmlFor="modules-business-type" className="sr-only">Tipo de negócio</label>
              <select
                id="modules-business-type"
                value={businessType}
                disabled={!canChange || savingPreset}
                onChange={event => setBusinessType(event.target.value as BusinessType)}
                className="min-h-10 flex-1 rounded-xl border border-gray-300 bg-white px-3 text-[13px] disabled:bg-gray-100"
              >
                {BUSINESS_TYPES.map(type => <option key={type.key} value={type.key}>{type.label}</option>)}
              </select>
              {canChange && (
                <Button type="button" variant="primary" size="sm" disabled={savedBusinessType === businessType || savingPreset} isLoading={savingPreset} onClick={handleApplyPreset}>
                  Confirmar sugestão
                </Button>
              )}
            </div>
            <p className="text-[11.5px] text-gray-500">Sugestão: {presetLabels.join(', ')}.</p>
          </div>
        </div>
      </section>

      <p className="rounded-2xl border border-sky-100 bg-sky-50 p-3 text-[12px] text-sky-900">
        Desativar uma ferramenta não apaga dados: ela some do menu e do aplicativo, mas o histórico continua nos relatórios. Ao reativar, tudo volta.
      </p>
    </div>
  );
};
