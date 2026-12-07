import React, { useCallback, useEffect, useState } from 'react';
import { AlertCircle, Loader2, Receipt } from 'lucide-react';
import { useAuth } from '../../context/AuthContext';
import { useToast } from '../../context/ToastContext';
import { productRepository } from '../../repositories/productRepository';
import { categoryRepository } from '../../repositories/categoryRepository';
import type { Category, Product } from '../../types';
import type { FiscalSettingsRow } from '../../../supabase/functions/_shared/fiscal/types';
import { templateValues } from '../../../supabase/functions/_shared/fiscal/templates';
import { fiscalRepository, type AccountantInvite, type CategoryFiscalDefault, type ProductFiscalRow, type PublicFiscalDocument } from '../../lib/fiscal/fiscalRepository';
import { NotaFiscalWizard, type WizardActions } from '../../components/establishment/fiscal/NotaFiscalWizard';
import '../../components/establishment/fiscal/fiscal.css';

interface Loaded {
  settings: FiscalSettingsRow | null;
  products: Product[];
  categories: Category[];
  fiscal: Record<string, ProductFiscalRow>;
  categoryDefaults: Record<string, CategoryFiscalDefault>;
  invites: AccountantInvite[];
  lastTest: PublicFiscalDocument | null;
}

export const NotaFiscalPage: React.FC = () => {
  const { activeTenant, activeRole, securityContext } = useAuth();
  const { showToast } = useToast();
  const tenantId = activeTenant?.id;
  const [data, setData] = useState<Loaded | null>(null);
  const [state, setState] = useState<'loading' | 'ready' | 'unavailable' | 'error'>('loading');
  const isOwner = activeRole === 'OWNER' || activeRole === 'CEO' || activeRole === 'SUPER_ADMIN';

  const load = useCallback(async () => {
    if (!tenantId) return;
    setState(s => (s === 'ready' ? s : 'loading'));
    try {
      const settings = await fiscalRepository.getSettings(tenantId);
      if (settings === 'unavailable') { setState('unavailable'); return; }
      const [products, categories, fiscal, categoryDefaults, invites, tests] = await Promise.all([
        productRepository.getProducts(securityContext, tenantId),
        categoryRepository.getCategories(securityContext, tenantId),
        fiscalRepository.productFiscal(tenantId),
        fiscalRepository.categoryDefaults(tenantId),
        isOwner ? fiscalRepository.invites(tenantId) : Promise.resolve([]),
        fiscalRepository.recentTests(tenantId),
      ]);
      setData({ settings, products, categories, fiscal, categoryDefaults, invites, lastTest: tests[0] || null });
      setState('ready');
    } catch { setState('error'); }
  }, [tenantId, securityContext, isOwner]);
  useEffect(() => { void load(); }, [load]);

  if (state === 'loading' || !tenantId) return <div className="nf-root p-10 grid place-items-center text-slate-500"><Loader2 className="w-6 h-6 nf-spin" /></div>;
  if (state === 'unavailable') return (
    <div className="nf-root p-4 md:p-6"><div className="nf-card p-8 text-center max-w-xl mx-auto">
      <div className="w-14 h-14 rounded-2xl bg-green-50 text-green-700 grid place-items-center mx-auto"><Receipt className="w-7 h-7" /></div>
      <h2 className="font-extrabold text-[20px] mt-4">Nota fiscal chegando</h2>
      <p className="text-slate-500 mt-2">A emissão de nota fiscal ainda está sendo liberada neste ambiente. Assim que estiver pronta, o passo a passo aparece aqui.</p>
    </div></div>
  );
  if (state === 'error' || !data) return (
    <div className="nf-root p-4 md:p-6"><div className="nf-card p-8 text-center max-w-xl mx-auto">
      <AlertCircle className="w-8 h-8 text-red-600 mx-auto" />
      <h2 className="font-extrabold text-[18px] mt-3">Não foi possível carregar a nota fiscal</h2>
      <button type="button" className="nf-btn nf-btn-primary mt-4" onClick={() => void load()}>Tentar de novo</button>
    </div></div>
  );

  const actions: WizardActions = {
    notify: (title, type = 'info', message) => showToast(title, type, message),
    saveSettings: async patch => {
      const row = await fiscalRepository.saveSettings(tenantId, patch);
      setData(d => (d ? { ...d, settings: row } : d));
      return row;
    },
    saveToken: async (env, token) => { await fiscalRepository.saveToken(tenantId, env, token); await load(); },
    removeToken: async env => { await fiscalRepository.removeToken(tenantId, env); await load(); },
    testInvoice: async () => { const doc = await fiscalRepository.testInvoice(tenantId); await load(); return doc; },
    applyTemplate: async (categoryId, template, overwrite) => {
      const n = await fiscalRepository.applyTemplate(tenantId, categoryId, template.key, templateValues(template, data.settings?.regime_tributario), overwrite);
      await load();
      return n;
    },
    saveProduct: async row => { await fiscalRepository.saveProductFiscal(tenantId, [row]); setData(d => (d ? { ...d, fiscal: { ...d.fiscal, [row.product_id]: row } } : d)); showToast('Dados fiscais salvos', 'success'); },
    invite: async (email, name) => { await fiscalRepository.invite(tenantId, email, name); setData(d => (d ? { ...d } : d)); const invites = await fiscalRepository.invites(tenantId); setData(d => (d ? { ...d, invites } : d)); showToast('Convite registrado', 'success', 'Nenhum e-mail foi enviado: avise seu contador.'); },
    revokeInvite: async id => { await fiscalRepository.revokeInvite(tenantId, id); setData(d => (d ? { ...d, invites: d.invites.filter(i => i.id !== id) } : d)); },
  };

  return (
    <div className="p-4 md:p-6 max-w-[1240px] mx-auto">
      <NotaFiscalWizard key={tenantId} settings={data.settings} products={data.products} categories={data.categories} fiscal={data.fiscal}
        categoryDefaults={data.categoryDefaults} invites={data.invites} lastTest={data.lastTest} isOwner={isOwner} actions={actions} />
    </div>
  );
};

export default NotaFiscalPage;
