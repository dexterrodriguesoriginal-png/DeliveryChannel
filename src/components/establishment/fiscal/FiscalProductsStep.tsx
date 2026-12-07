import React, { useMemo, useState } from 'react';
import { createPortal } from 'react-dom';
import { Check, ChevronRight, Loader2, Search, UserPlus, Wand2, X, Mail, Trash2 } from 'lucide-react';
import type { Category, Product } from '../../../types';
import type { ProductFiscalData, RegimeTributario } from '../../../../supabase/functions/_shared/fiscal/types';
import { CSOSN_OPTIONS, CST_OPTIONS, ORIGEM_OPTIONS, UNIDADE_OPTIONS, formatNcm, onlyDigits, productFiscalIssues, usesCsosn, type FiscalIssue } from '../../../../supabase/functions/_shared/fiscal/validation';
import { FISCAL_TEMPLATES, suggestTemplate, templateValues, type FiscalTemplate } from '../../../../supabase/functions/_shared/fiscal/templates';
import type { AccountantInvite, CategoryFiscalDefault, ProductFiscalRow } from '../../../lib/fiscal/fiscalRepository';
import { NcmSearch } from './NcmSearch';
import { Note, Switch } from './FiscalUi';

const FIELD_LABEL: Partial<Record<keyof ProductFiscalData, string>> = { ncm: 'NCM', cest: 'CEST', cfop: 'CFOP', icms_cst: 'CSOSN/CST', origem: 'origem', unidade: 'unidade', aliquota_icms: 'alíquota ICMS', pis_cst: 'PIS', cofins_cst: 'COFINS' };
const issueChips = (issues: FiscalIssue[]) => [...new Set(issues.map(i => FIELD_LABEL[i.field] || String(i.field)))];

export interface FiscalProductsStepProps {
  regime: RegimeTributario | null;
  products: Product[];
  categories: Category[];
  fiscal: Record<string, ProductFiscalRow>;
  categoryDefaults: Record<string, CategoryFiscalDefault>;
  invites: AccountantInvite[];
  canInvite: boolean;
  onApplyTemplate: (categoryId: string, template: FiscalTemplate, overwrite: boolean) => Promise<number>;
  onSaveProduct: (row: ProductFiscalRow) => Promise<void>;
  onInvite: (email: string, name: string) => Promise<void>;
  onRevokeInvite: (id: string) => Promise<void>;
}

export const FiscalProductsStep: React.FC<FiscalProductsStepProps> = props => {
  const { regime, products, categories, fiscal } = props;
  const [filter, setFilter] = useState<'missing' | 'all'>('missing');
  const [search, setSearch] = useState('');
  const [editing, setEditing] = useState<Product | null>(null);
  const active = useMemo(() => products.filter(p => p.isActive !== false), [products]);
  const issuesOf = (p: Product) => productFiscalIssues(fiscal[p.id], regime);
  const ready = active.filter(p => issuesOf(p).length === 0).length;
  const pct = active.length ? Math.round((ready / active.length) * 100) : 0;
  const visible = active
    .filter(p => (filter === 'all' ? true : issuesOf(p).length > 0))
    .filter(p => !search.trim() || p.name.toLowerCase().includes(search.trim().toLowerCase()))
    .slice(0, 60);
  const cats = categories.filter(c => active.some(p => p.categoryId === c.id));

  return (
    <div className="grid gap-6">
      <div className="flex flex-wrap items-center gap-4 rounded-[20px] bg-[#f6f8f7] p-4">
        <div className="nf-ring" style={{ ['--p' as any]: pct }}><span>{pct}%</span></div>
        <div className="min-w-0 flex-1">
          <div className="font-extrabold text-[16px]">{ready} de {active.length} produtos prontos para a nota</div>
          <div className="text-[13px] text-slate-500 mt-0.5">Comece pelos modelos por categoria: eles preenchem quase tudo de uma vez. Depois ajuste o que faltar.</div>
        </div>
      </div>

      <section>
        <h3 className="font-extrabold text-[15px] mb-1">1. Modelos por categoria</h3>
        <p className="text-[13px] text-slate-500 mb-3">Os modelos são um ponto de partida para lojas do Simples em SP. Peça para o seu contador conferir.</p>
        <div className="grid gap-3 md:grid-cols-2">
          {cats.map(c => <CategoryTemplateCard key={c.id} category={c} products={active.filter(p => p.categoryId === c.id)} regime={regime} fiscal={fiscal}
            saved={props.categoryDefaults[c.id]?.template_key || null} onApply={props.onApplyTemplate} />)}
          {cats.length === 0 && <Note tone="info">Cadastre produtos no cardápio para preencher os dados fiscais.</Note>}
        </div>
      </section>

      <section>
        <div className="flex flex-wrap items-end justify-between gap-3 mb-3">
          <div>
            <h3 className="font-extrabold text-[15px]">2. Ajuste produto por produto</h3>
            <p className="text-[13px] text-slate-500">Toque em um produto para ver o que falta.</p>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <div className="nf-seg" role="group" aria-label="Filtro de produtos">
              <button type="button" aria-pressed={filter === 'missing'} onClick={() => setFilter('missing')}>Faltando dados ({active.length - ready})</button>
              <button type="button" aria-pressed={filter === 'all'} onClick={() => setFilter('all')}>Todos</button>
            </div>
            <div className="relative"><Search className="w-4 h-4 absolute left-3 top-1/2 -translate-y-1/2 text-slate-400" />
              <input className="nf-input h-[46px] pl-9 w-52" placeholder="Buscar produto" value={search} onChange={e => setSearch(e.target.value)} aria-label="Buscar produto" /></div>
          </div>
        </div>
        <div className="grid gap-2">
          {visible.map(p => {
            const issues = issuesOf(p);
            const f = fiscal[p.id];
            return (
              <button key={p.id} type="button" className="nf-row" onClick={() => setEditing(p)}>
                <span className="min-w-0">
                  <span className="block font-bold truncate">{p.name}</span>
                  <span className="block text-[12.5px] text-slate-500 truncate">{categories.find(c => c.id === p.categoryId)?.name || 'Sem categoria'}{f?.ncm ? ` · NCM ${formatNcm(f.ncm)}` : ''}{f?.cfop ? ` · CFOP ${f.cfop}` : ''}</span>
                </span>
                <span className="flex flex-wrap gap-1 justify-end">
                  {issues.length === 0 ? <span className="nf-chip" data-ok="true"><Check className="w-3 h-3" />Pronto</span>
                    : issueChips(issues).slice(0, 3).map(l => <span key={l} className="nf-chip" data-ok="false">falta {l}</span>)}
                </span>
                <ChevronRight className="w-4 h-4 text-slate-400 hidden sm:block" />
              </button>
            );
          })}
          {visible.length === 0 && <Note tone="ok">{filter === 'missing' ? 'Nenhum produto faltando dados. Tudo pronto!' : 'Nenhum produto encontrado.'}</Note>}
        </div>
      </section>

      <AccountantCard invites={props.invites} canInvite={props.canInvite} onInvite={props.onInvite} onRevoke={props.onRevokeInvite} />

      {editing && <ProductFiscalDrawer product={editing} regime={regime} initial={fiscal[editing.id]} onClose={() => setEditing(null)}
        onSave={async row => { await props.onSaveProduct(row); setEditing(null); }} />}
    </div>
  );
};

const CategoryTemplateCard: React.FC<{ category: Category; products: Product[]; regime: RegimeTributario | null; fiscal: Record<string, ProductFiscalRow>; saved: string | null;
  onApply: FiscalProductsStepProps['onApplyTemplate'] }> = ({ category, products, regime, fiscal, saved, onApply }) => {
  const suggested = suggestTemplate(category.name);
  const [picked, setPicked] = useState<string>(saved || suggested?.key || '');
  const [overwrite, setOverwrite] = useState(false);
  const [busy, setBusy] = useState(false);
  const [done, setDone] = useState<number | null>(null);
  const [showAll, setShowAll] = useState(false);
  const ready = products.filter(p => productFiscalIssues(fiscal[p.id], regime).length === 0).length;
  const template = FISCAL_TEMPLATES.find(t => t.key === picked);
  const options = showAll ? FISCAL_TEMPLATES : FISCAL_TEMPLATES.filter(t => t.key === picked || t.key === suggested?.key).concat(picked || suggested ? [] : FISCAL_TEMPLATES.slice(0, 3));
  return (
    <div className="nf-cat">
      <div className="flex items-center justify-between gap-2">
        <div className="min-w-0"><div className="font-bold truncate">{category.name}</div><div className="text-[12.5px] text-slate-500">{ready}/{products.length} prontos</div></div>
        {ready === products.length && products.length > 0 && <span className="nf-chip" data-ok="true"><Check className="w-3 h-3" />Categoria pronta</span>}
      </div>
      <div className="flex flex-wrap gap-1.5">
        {options.map(t => <button key={t.key} type="button" className="nf-tpl" aria-pressed={picked === t.key} onClick={() => setPicked(t.key)}><span aria-hidden>{t.emoji}</span>{t.label}</button>)}
        <button type="button" className="nf-tpl text-slate-500" onClick={() => setShowAll(v => !v)}>{showAll ? 'Menos' : 'Outros modelos'}</button>
      </div>
      {template && (
        <div className="text-[12.5px] text-slate-600 leading-relaxed">
          {(() => { const v = templateValues(template, regime); return <>NCM <b className="nf-mono">{v.ncm ? formatNcm(v.ncm) : '—'}</b> · CFOP <b>{v.cfop}</b> · {usesCsosn(regime) ? 'CSOSN' : 'CST'} <b>{v.icms_cst}</b>{v.cest ? <> · CEST <b>{v.cest}</b></> : null}</>; })()}
          {template.hint && <div className="text-slate-500 mt-0.5">{template.hint}</div>}
        </div>
      )}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <label className="flex items-center gap-2 text-[12.5px] text-slate-600"><Switch checked={overwrite} onChange={setOverwrite} label="Substituir o que já foi preenchido" />Substituir o que já foi preenchido</label>
        <button type="button" className="nf-btn nf-btn-primary h-10" disabled={!template || busy || products.length === 0}
          onClick={async () => { if (!template) return; setBusy(true); try { setDone(await onApply(category.id, template, overwrite)); } finally { setBusy(false); } }}>
          {busy ? <Loader2 className="w-4 h-4 nf-spin" /> : <Wand2 className="w-4 h-4" />}Aplicar a {products.length} {products.length === 1 ? 'produto' : 'produtos'}
        </button>
      </div>
      {done !== null && <div className="text-[12.5px] font-bold text-green-700">Pronto: {done} {done === 1 ? 'produto atualizado' : 'produtos atualizados'}.</div>}
    </div>
  );
};

export const ProductFiscalDrawer: React.FC<{ product: Product; regime: RegimeTributario | null; initial?: ProductFiscalData; onClose: () => void; onSave: (row: ProductFiscalRow) => Promise<void> }> = ({ product, regime, initial, onClose, onSave }) => {
  const [v, setV] = useState<ProductFiscalData>(() => ({ origem: 0, unidade: 'UN', ...(initial || {}) }));
  const [advanced, setAdvanced] = useState(regime === 3);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const set = (k: keyof ProductFiscalData, value: unknown) => setV(prev => ({ ...prev, [k]: value === '' ? null : value }));
  const issues = productFiscalIssues(v, regime);
  const bad = (k: keyof ProductFiscalData) => issues.find(i => i.field === k)?.message;
  const cstOptions = usesCsosn(regime) ? CSOSN_OPTIONS : CST_OPTIONS;
  // Portal: o painel do passo tem animação com transform, que prenderia o drawer "fixed" dentro dele.
  return createPortal(
    <div className="nf-root">
      <div className="nf-drawer-backdrop" onClick={onClose} />
      <aside className="nf-drawer" role="dialog" aria-modal="true" aria-label={`Dados fiscais de ${product.name}`}>
        <header className="flex items-start justify-between gap-3 p-5 border-b border-slate-200 bg-white">
          <div className="min-w-0"><div className="nf-kicker">Dados fiscais</div><div className="font-extrabold text-[18px] truncate">{product.name}</div></div>
          <button type="button" className="nf-btn nf-btn-ghost h-9 w-9 p-0" onClick={onClose} aria-label="Fechar"><X className="w-5 h-5" /></button>
        </header>
        <div className="flex-1 overflow-y-auto p-5 grid gap-4 content-start">
          <div><label className="nf-label">NCM — o “código do produto” na Receita</label>
            <NcmSearch value={v.ncm || ''} onChange={c => set('ncm', c)} productName={product.name} invalid={!!bad('ncm')} />
            {bad('ncm') && <p className="nf-help text-red-700">{bad('ncm')}</p>}</div>
          <div className="nf-grid-2">
            <div><label className="nf-label" htmlFor="nf-cfop">CFOP</label>
              <select id="nf-cfop" className="nf-select" value={v.cfop || ''} onChange={e => set('cfop', e.target.value)} aria-invalid={!!bad('cfop')}>
                <option value="">Escolha</option>
                <option value="5102">5102 — Venda normal</option>
                <option value="5405">5405 — Venda com imposto já pago (ST)</option>
                <option value="5101">5101 — Venda de produção própria</option>
                <option value="5401">5401 — Produção própria com ST</option>
              </select>
              {bad('cfop') && <p className="nf-help text-red-700">{bad('cfop')}</p>}</div>
            <div><label className="nf-label" htmlFor="nf-cst">{usesCsosn(regime) ? 'CSOSN' : 'CST do ICMS'}</label>
              <select id="nf-cst" className="nf-select" value={v.icms_cst || ''} onChange={e => set('icms_cst', e.target.value)} aria-invalid={!!bad('icms_cst')}>
                <option value="">Escolha</option>
                {cstOptions.map(o => <option key={o.code} value={o.code}>{o.label}</option>)}
              </select>
              {bad('icms_cst') && <p className="nf-help text-red-700">{bad('icms_cst')}</p>}</div>
          </div>
          <div><label className="nf-label" htmlFor="nf-cest">CEST {bad('cest') ? '' : <span className="font-normal text-slate-400">(só para produtos com ST)</span>}</label>
            <input id="nf-cest" className="nf-input nf-mono" inputMode="numeric" placeholder="0000000" value={v.cest || ''} onChange={e => set('cest', onlyDigits(e.target.value).slice(0, 7))} aria-invalid={!!bad('cest')} />
            {bad('cest') && <p className="nf-help text-red-700">{bad('cest')}</p>}</div>
          <div className="nf-grid-2">
            <div><label className="nf-label" htmlFor="nf-origem">Origem</label>
              <select id="nf-origem" className="nf-select" value={String(v.origem ?? '')} onChange={e => set('origem', e.target.value === '' ? null : Number(e.target.value))}>
                {ORIGEM_OPTIONS.map(o => <option key={o.code} value={o.code}>{o.label}</option>)}
              </select></div>
            <div><label className="nf-label" htmlFor="nf-un">Unidade</label>
              <select id="nf-un" className="nf-select" value={v.unidade || ''} onChange={e => set('unidade', e.target.value)}>
                {UNIDADE_OPTIONS.map(u => <option key={u} value={u}>{u}</option>)}
              </select></div>
          </div>
          <button type="button" className="text-left text-[13px] font-bold text-slate-600 hover:text-slate-900" onClick={() => setAdvanced(a => !a)} aria-expanded={advanced}>
            {advanced ? '▾' : '▸'} Alíquotas e PIS/COFINS {regime === 3 ? '(obrigatório no Regime Normal)' : '(opcional — o contador informa)'}
          </button>
          {advanced && (
            <div className="nf-grid-3">
              {([['aliquota_icms', 'ICMS %'], ['pis_cst', 'CST PIS'], ['aliquota_pis', 'PIS %'], ['cofins_cst', 'CST COFINS'], ['aliquota_cofins', 'COFINS %']] as const).map(([k, label]) => (
                <div key={k}><label className="nf-label" htmlFor={`nf-${k}`}>{label}</label>
                  <input id={`nf-${k}`} className="nf-input" inputMode="decimal" value={(v[k] as any) ?? ''} aria-invalid={!!bad(k)}
                    onChange={e => set(k, k.endsWith('_cst') ? onlyDigits(e.target.value).slice(0, 2) : e.target.value.replace(',', '.').replace(/[^0-9.]/g, ''))} /></div>
              ))}
            </div>
          )}
          {issues.length > 0 ? <Note tone="warn">Para emitir, falta: {issueChips(issues).join(', ')}.</Note> : <Note tone="ok">Tudo certo para emitir a nota deste produto.</Note>}
          {error && <Note tone="bad">{error}</Note>}
        </div>
        <footer className="p-4 border-t border-slate-200 bg-white flex justify-end gap-2">
          <button type="button" className="nf-btn nf-btn-ghost" onClick={onClose}>Cancelar</button>
          <button type="button" className="nf-btn nf-btn-primary" disabled={busy} onClick={async () => {
            setBusy(true); setError(null);
            try { await onSave({ ...v, product_id: product.id }); } catch (e: any) { setError(e?.message || 'Não foi possível salvar.'); } finally { setBusy(false); }
          }}>{busy ? <Loader2 className="w-4 h-4 nf-spin" /> : <Check className="w-4 h-4" />}Salvar</button>
        </footer>
      </aside>
    </div>,
    document.body,
  );
};

const AccountantCard: React.FC<{ invites: AccountantInvite[]; canInvite: boolean; onInvite: (email: string, name: string) => Promise<void>; onRevoke: (id: string) => Promise<void> }> = ({ invites, canInvite, onInvite, onRevoke }) => {
  const [email, setEmail] = useState('');
  const [name, setName] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const valid = /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email.trim());
  return (
    <section className="rounded-[20px] border border-slate-200 p-5 bg-gradient-to-br from-white to-slate-50">
      <div className="flex items-start gap-3">
        <div className="w-10 h-10 rounded-xl bg-slate-900 text-white grid place-items-center"><UserPlus className="w-5 h-5" /></div>
        <div className="min-w-0 flex-1">
          <h3 className="font-extrabold text-[15px]">Convidar meu contador</h3>
          <p className="text-[13px] text-slate-500 mt-0.5">O contador poderá revisar só as telas fiscais, sem ver vendas, clientes ou dinheiro.</p>
        </div>
      </div>
      {canInvite ? (
        <div className="mt-4 grid gap-2 sm:grid-cols-[1fr_1fr_auto]">
          <input className="nf-input" placeholder="Nome (opcional)" value={name} onChange={e => setName(e.target.value)} aria-label="Nome do contador" maxLength={80} />
          <input className="nf-input" type="email" placeholder="email@contabilidade.com.br" value={email} onChange={e => setEmail(e.target.value)} aria-label="E-mail do contador" />
          <button type="button" className="nf-btn nf-btn-dark" disabled={!valid || busy} onClick={async () => {
            setBusy(true); setError(null);
            try { await onInvite(email.trim(), name.trim()); setEmail(''); setName(''); } catch (e: any) { setError(e?.message || 'Não foi possível convidar.'); } finally { setBusy(false); }
          }}>{busy ? <Loader2 className="w-4 h-4 nf-spin" /> : <Mail className="w-4 h-4" />}Convidar</button>
        </div>
      ) : <p className="text-[13px] text-slate-500 mt-3">Só o dono da loja pode convidar o contador.</p>}
      {error && <p className="text-[13px] text-red-700 font-semibold mt-2">{error}</p>}
      {invites.length > 0 && (
        <ul className="mt-3 grid gap-2">
          {invites.map(i => (
            <li key={i.id} className="flex items-center justify-between gap-2 rounded-xl bg-white border border-slate-200 px-3 py-2 text-[13.5px]">
              <span className="min-w-0 truncate"><b>{i.name || i.email}</b>{i.name ? <span className="text-slate-500"> · {i.email}</span> : null} <span className="nf-chip ml-1" data-ok="false">aguardando</span></span>
              {canInvite && <button type="button" className="nf-btn nf-btn-ghost h-8 w-8 p-0" aria-label={`Cancelar convite de ${i.email}`} onClick={() => onRevoke(i.id)}><Trash2 className="w-4 h-4" /></button>}
            </li>
          ))}
        </ul>
      )}
      <p className="text-[12px] text-slate-400 mt-3">Em breve: o acesso do contador ainda está sendo liberado. Por enquanto guardamos o convite e nenhum e-mail é enviado; avise seu contador diretamente.</p>
    </section>
  );
};
