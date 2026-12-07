import React, { useEffect, useMemo, useState } from 'react';
import { ArrowLeft, ArrowRight, Check, FileCheck2, Loader2, PartyPopper, Receipt, Rocket, Save } from 'lucide-react';
import type { Category, Product } from '../../../types';
import type { FiscalEnvironment, FiscalSettingsRow } from '../../../../supabase/functions/_shared/fiscal/types';
import { formatCnpj, isValidCnpj, onlyDigits } from '../../../../supabase/functions/_shared/fiscal/validation';
import type { FiscalTemplate } from '../../../../supabase/functions/_shared/fiscal/templates';
import type { AccountantInvite, CategoryFiscalDefault, FiscalSettingsPatch, ProductFiscalRow, PublicFiscalDocument } from '../../../lib/fiscal/fiscalRepository';
import { BUSINESS_KIND_REGIME, WIZARD_STEPS, daysUntil, maxReachableStep, overallStatus, productsReadiness, progressPercent, stepDone } from '../../../lib/fiscal/wizard';
import { DocCard, ExtLink, Note, Seg, Switch, Tick, TokenCard } from './FiscalUi';
import { FiscalProductsStep } from './FiscalProductsStep';
import './fiscal.css';

export const FISCAL_LINKS = {
  focusPlans: 'https://focusnfe.com.br/precos/',
  focusPanel: 'https://app.focusnfe.com.br/',
  focusDocs: 'https://focusnfe.com.br/doc/',
  nfcePortalSp: 'https://www.nfce.fazenda.sp.gov.br/NFCePortal/',
  nfceSefazSp: 'https://portal.fazenda.sp.gov.br/servicos/nfce',
  cadesp: 'https://www.cadesp.fazenda.sp.gov.br/',
  iti: 'https://www.gov.br/iti/pt-br/assuntos/certificado-digital',
};

export interface WizardActions {
  saveSettings: (patch: FiscalSettingsPatch) => Promise<FiscalSettingsRow>;
  saveToken: (env: FiscalEnvironment, token: string) => Promise<void>;
  removeToken: (env: FiscalEnvironment) => Promise<void>;
  testInvoice: () => Promise<PublicFiscalDocument>;
  applyTemplate: (categoryId: string, template: FiscalTemplate, overwrite: boolean) => Promise<number>;
  saveProduct: (row: ProductFiscalRow) => Promise<void>;
  invite: (email: string, name: string) => Promise<void>;
  revokeInvite: (id: string) => Promise<void>;
  notify: (title: string, type?: 'success' | 'error' | 'info' | 'warning', message?: string) => void;
}

export interface NotaFiscalWizardProps {
  settings: FiscalSettingsRow | null;
  products: Product[];
  categories: Category[];
  fiscal: Record<string, ProductFiscalRow>;
  categoryDefaults: Record<string, CategoryFiscalDefault>;
  invites: AccountantInvite[];
  lastTest?: PublicFiscalDocument | null;
  isOwner: boolean;
  initialStep?: number;
  actions: WizardActions;
}

const fmtDate = (iso?: string | null) => (iso ? new Date(iso).toLocaleDateString('pt-BR', { timeZone: 'America/Sao_Paulo' }) : '');

export const NotaFiscalWizard: React.FC<NotaFiscalWizardProps> = ({ settings, products, categories, fiscal, categoryDefaults, invites, lastTest, isOwner, initialStep, actions }) => {
  const regime = settings?.regime_tributario ?? null;
  const readiness = useMemo(() => productsReadiness(products, fiscal, regime), [products, fiscal, regime]);
  const done = useMemo(() => stepDone(settings, readiness), [settings, readiness]);
  const reachable = maxReachableStep(done, settings?.current_step || 1);
  const [step, setStep] = useState(() => Math.min(initialStep || settings?.current_step || 1, 7));
  const [draft, setDraft] = useState<FiscalSettingsPatch>({});
  const [saving, setSaving] = useState<'next' | 'later' | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [test, setTest] = useState<PublicFiscalDocument | null>(lastTest || null);
  const [testing, setTesting] = useState(false);
  useEffect(() => { setDraft({}); setError(null); }, [step]);

  const v = <K extends keyof FiscalSettingsRow>(k: K): FiscalSettingsRow[K] | undefined => (k in draft ? (draft as any)[k] : settings?.[k]);
  const set = (patch: FiscalSettingsPatch) => setDraft(d => ({ ...d, ...patch }));
  const pct = progressPercent(done);
  const status = overallStatus(settings);
  const optedOut = settings?.needs_invoice === 'no' && step === 1 && !('needs_invoice' in draft);

  const canContinue = (() => {
    switch (step) {
      case 1: if (v('needs_invoice') === 'no') return true; return !!v('needs_invoice') && v('needs_invoice') !== 'unsure' && !!v('business_kind') && (!!settings?.legal_notice_accepted_at || !!draft.accept_legal_notice);
      case 2: { const d = daysUntil(v('certificate_valid_until') as string | null); return d !== null && d >= 0; }
      case 3: return isValidCnpj(v('cnpj')) && onlyDigits(v('inscricao_estadual')).length >= 8 && !!String(v('razao_social') || '').trim() && !!v('sefaz_nfce_enabled');
      case 4: return !!settings?.focus_homolog_connected_at && !!v('certificate_in_focus') && !!v('csc_in_focus');
      case 5: return done[5];
      case 6: return done[6];
      default: return true;
    }
  })();

  const persist = async (mode: 'next' | 'later') => {
    if (!isOwner) { if (mode === 'next') setStep(s => Math.min(7, s + 1)); return; }
    setSaving(mode); setError(null);
    try {
      const patch: FiscalSettingsPatch = { ...draft };
      if (patch.business_kind) patch.regime_tributario = BUSINESS_KIND_REGIME[patch.business_kind];
      const goingTo = mode === 'next' ? Math.min(7, step + 1) : step;
      const optingOut = patch.needs_invoice === 'no';
      await actions.saveSettings({ ...patch, current_step: optingOut ? 1 : Math.max(goingTo, settings?.current_step || 1) });
      setDraft({});
      if (mode === 'later') actions.notify('Progresso salvo', 'success', 'Você pode voltar quando quiser: continuamos deste passo.');
      else if (!optingOut) setStep(goingTo);
    } catch (e: any) { setError(e?.message || 'Não foi possível salvar.'); }
    finally { setSaving(null); }
  };

  const meta = WIZARD_STEPS[step - 1];
  return (
    <div className="nf-root grid grid-cols-1 gap-5">
      <header className="nf-hero">
        <div className="relative z-[1] flex flex-wrap items-start justify-between gap-4">
          <div className="flex items-start gap-4 min-w-0">
            <div className="nf-hero-icon"><Receipt className="w-6 h-6" /></div>
            <div className="min-w-0">
              <h1 className="text-[24px] font-extrabold leading-tight tracking-tight">Nota fiscal no caixa</h1>
              <p className="text-white/80 text-[14px] mt-1 max-w-[56ch]">NFC-e emitida pela conta da sua loja na Focus NFe. Sem planilha e sem complicação: siga os passos, salve e volte quando quiser.</p>
            </div>
          </div>
          <span className="nf-pill" data-tone={status.tone === 'idle' ? 'idle' : status.tone}>{status.label}</span>
        </div>
        <div className="relative z-[1] mt-5">
          <div className="flex items-center justify-between text-[12.5px] font-bold text-white/85 mb-2"><span>Passo {step} de 7 · {meta.short}</span><span>{pct}% concluído</span></div>
          <div className="nf-progress" role="progressbar" aria-valuenow={pct} aria-valuemin={0} aria-valuemax={100} aria-label="Progresso da configuração"><i style={{ width: `${Math.max(pct, 3)}%` }} /></div>
        </div>
      </header>

      <div className="nf-layout">
        <nav className="nf-card nf-steps" aria-label="Passos">
          {WIZARD_STEPS.map(s => (
            <button key={s.n} type="button" className="nf-step" data-active={s.n === step} data-done={done[s.n]} disabled={s.n > reachable && !done[s.n]}
              onClick={() => setStep(s.n)} aria-current={s.n === step ? 'step' : undefined}>
              <span className="nf-dot">{done[s.n] && s.n !== step ? <Check className="w-4 h-4" /> : s.n}</span>
              <span className="nf-step-text min-w-0"><span className="block text-[13.5px] font-bold leading-tight">{s.short}</span>
                <span className="block text-[11.5px] text-slate-500">{done[s.n] ? 'Concluído' : s.n === step ? 'Agora' : s.n <= reachable ? 'Pendente' : 'Depois'}</span></span>
            </button>
          ))}
        </nav>

        <section className="nf-card nf-panel" key={step} aria-labelledby="nf-step-title">
          <div className="nf-kicker">Passo {step}</div>
          <h2 className="nf-title" id="nf-step-title">{meta.title}</h2>

          {optedOut ? <OptedOut onChange={() => set({ needs_invoice: 'yes' })} /> : (
            <div className="mt-5 grid gap-5">
              {step === 1 && <StepNeed v={v} set={set} acceptedAt={settings?.legal_notice_accepted_at || null} accept={!!draft.accept_legal_notice} />}
              {step === 2 && <StepCertificate v={v} set={set} />}
              {step === 3 && <StepSefaz v={v} set={set} />}
              {step === 4 && <StepFocus v={v} set={set} settings={settings} actions={actions} disabled={!isOwner} />}
              {step === 5 && <FiscalProductsStep regime={regime} products={products} categories={categories} fiscal={fiscal} categoryDefaults={categoryDefaults}
                invites={invites} canInvite={isOwner} onApplyTemplate={actions.applyTemplate} onSaveProduct={actions.saveProduct} onInvite={actions.invite} onRevokeInvite={actions.revokeInvite} />}
              {step === 6 && <StepTest settings={settings} readiness={readiness} test={test} testing={testing} disabled={!isOwner}
                onTest={async () => { setTesting(true); try { setTest(await actions.testInvoice()); } catch (e: any) { actions.notify('Não deu para emitir o teste', 'error', e?.message); } finally { setTesting(false); } }} />}
              {step === 7 && <StepLive settings={settings} actions={actions} disabled={!isOwner} />}
            </div>
          )}

          {error && <Note tone="bad" className="mt-4">{error}</Note>}
          {!isOwner && step !== 5 && <Note tone="info" className="mt-4">Só o dono da loja pode mudar estes passos. Você pode ajustar os dados fiscais dos produtos no passo 5.</Note>}

          {!optedOut && (
            <div className="nf-footer">
              <button type="button" className="nf-btn nf-btn-ghost" disabled={step === 1} onClick={() => setStep(s => Math.max(1, s - 1))}><ArrowLeft className="w-4 h-4" />Voltar</button>
              <div className="flex flex-wrap gap-2 justify-end">
                {step < 7 && isOwner && Object.keys(draft).length > 0 && (
                  <button type="button" className="nf-btn nf-btn-soft" onClick={() => persist('later')} disabled={saving !== null}>
                    {saving === 'later' ? <Loader2 className="w-4 h-4 nf-spin" /> : <Save className="w-4 h-4" />}Salvar e continuar depois</button>
                )}
                {step < 7 && (
                  <button type="button" className="nf-btn nf-btn-primary" onClick={() => (Object.keys(draft).length || (isOwner && (settings?.current_step || 1) <= step) ? persist('next') : setStep(s => s + 1))}
                    disabled={saving !== null || !canContinue}>
                    {saving === 'next' ? <Loader2 className="w-4 h-4 nf-spin" /> : null}{draft.needs_invoice === 'no' ? 'Salvar' : 'Salvar e continuar'}{draft.needs_invoice !== 'no' && <ArrowRight className="w-4 h-4" />}
                  </button>
                )}
              </div>
            </div>
          )}
        </section>
      </div>
    </div>
  );
};

type Getter = <K extends keyof FiscalSettingsRow>(k: K) => FiscalSettingsRow[K] | undefined;
type Setter = (patch: FiscalSettingsPatch) => void;

const Choice: React.FC<{ on: boolean; onClick: () => void; emoji: string; title: string; text: string }> = ({ on, onClick, emoji, title, text }) => (
  <button type="button" className="nf-choice" data-on={on} aria-pressed={on} onClick={onClick}>
    {on && <span className="nf-check"><Check className="w-3.5 h-3.5" /></span>}
    <span className="nf-choice-emoji" aria-hidden>{emoji}</span>
    <span className="block font-extrabold mt-2">{title}</span>
    <span className="block text-[13px] text-slate-500 mt-1 leading-snug">{text}</span>
  </button>
);

const OptedOut: React.FC<{ onChange: () => void }> = ({ onChange }) => (
  <div className="mt-6 grid place-items-center text-center py-8">
    <div className="w-16 h-16 rounded-3xl bg-slate-100 grid place-items-center text-3xl" aria-hidden>🙌</div>
    <h3 className="font-extrabold text-[18px] mt-4">Tudo certo: sua loja não emite nota por aqui</h3>
    <p className="text-slate-500 text-[14px] mt-2 max-w-[48ch]">O caixa continua funcionando normalmente, sem perguntar CPF nem emitir NFC-e. Se a situação da loja mudar, é só voltar aqui.</p>
    <button type="button" className="nf-btn nf-btn-soft mt-5" onClick={onChange}>Minha loja precisa emitir nota</button>
  </div>
);

const StepNeed: React.FC<{ v: Getter; set: Setter; acceptedAt: string | null; accept: boolean }> = ({ v, set, acceptedAt, accept }) => (
  <>
    <p className="nf-lead">A nota é opcional no Delivery Channel. Cada loja decide e usa a sua própria conta no emissor: nós não cobramos nada pela nota e não passamos dinheiro de imposto.</p>
    <div className="nf-choice-grid">
      <Choice on={v('needs_invoice') === 'yes'} onClick={() => set({ needs_invoice: 'yes' })} emoji="🧾" title="Sim, preciso emitir" text="Vendo para o consumidor e preciso entregar a NFC-e." />
      <Choice on={v('needs_invoice') === 'no'} onClick={() => set({ needs_invoice: 'no' })} emoji="🙅" title="Não preciso" text="Ex.: sou MEI e vendo só para pessoa física." />
      <Choice on={v('needs_invoice') === 'unsure'} onClick={() => set({ needs_invoice: 'unsure' })} emoji="🤔" title="Não sei" text="Vou ver a regra antes de decidir." />
    </div>
    {v('needs_invoice') === 'unsure' && (
      <Note tone="info"><b>Regra geral:</b> o MEI que vende para pessoa física (consumidor final) não é obrigado a emitir nota. Empresas do Simples Nacional ou do Regime Normal que vendem no varejo em São Paulo precisam emitir a NFC-e (obrigatória para o varejo paulista desde 01/01/2026). Na dúvida, confirme com seu contador e volte aqui.</Note>
    )}
    {v('needs_invoice') !== 'no' && (
      <div>
        <div className="nf-label">Como sua empresa é registrada?</div>
        <div className="nf-choice-grid">
          <Choice on={v('business_kind') === 'mei'} onClick={() => set({ business_kind: 'mei' })} emoji="🧑‍🍳" title="MEI" text="Microempreendedor individual." />
          <Choice on={v('business_kind') === 'simples'} onClick={() => set({ business_kind: 'simples' })} emoji="🏪" title="Simples Nacional" text="A maioria das lojas pequenas e médias." />
          <Choice on={v('business_kind') === 'normal'} onClick={() => set({ business_kind: 'normal' })} emoji="🏢" title="Lucro Presumido ou Real" text="Regime Normal. O contador informa as alíquotas." />
        </div>
      </div>
    )}
    {v('needs_invoice') !== 'no' && (
      <div className="nf-legal">
        <div className="font-extrabold text-[14.5px] text-amber-900">Aviso importante (só aparece uma vez)</div>
        <p className="text-[13.5px] text-amber-950/80 mt-1.5 leading-relaxed">A emissão das notas, os dados fiscais dos produtos e o pagamento dos impostos são responsabilidade da sua loja. O Delivery Channel apenas envia os dados da venda para a <b>sua</b> conta na Focus NFe. Não somos contabilidade: confirme os dados fiscais com seu contador.</p>
        {acceptedAt ? <div className="mt-3 text-[13px] font-bold text-green-800 flex items-center gap-1.5"><Check className="w-4 h-4" />Aviso aceito em {fmtDate(acceptedAt)}</div>
          : <div className="mt-3"><Tick checked={accept} onChange={c => set({ accept_legal_notice: c })} title="Li e entendi: a responsabilidade fiscal é da minha loja." /></div>}
      </div>
    )}
  </>
);

const StepCertificate: React.FC<{ v: Getter; set: Setter }> = ({ v, set }) => {
  const days = daysUntil(v('certificate_valid_until') as string | null);
  return (
    <>
      <p className="nf-lead">O certificado digital A1 (e-CNPJ) é a “assinatura” da sua empresa na internet. É um arquivo <b>.pfx</b> com uma senha, válido por 1 ano, comprado em uma certificadora autorizada.</p>
      <ol className="nf-howto">
        <li>Compre um <b>e-CNPJ A1</b> em uma certificadora (Serasa, Certisign, Valid, Soluti e outras). Veja a lista oficial: <ExtLink href={FISCAL_LINKS.iti}>gov.br/iti</ExtLink>.</li>
        <li>Faça a validação (por vídeo ou presencial) e baixe o arquivo <b>.pfx</b>. Guarde o arquivo e a senha em lugar seguro.</li>
        <li>Você <b>não</b> envia o certificado aqui. No passo 4 ele vai direto para a sua conta da Focus NFe, que guarda o arquivo com segurança.</li>
      </ol>
      <div className="max-w-xs">
        <label className="nf-label" htmlFor="nf-cert-date">Até quando o certificado vale?</label>
        <input id="nf-cert-date" type="date" className="nf-input" value={(v('certificate_valid_until') as string) || ''} onChange={e => set({ certificate_valid_until: e.target.value || null })} aria-invalid={days !== null && days < 0} />
        <p className="nf-help">Está no e-mail da certificadora. Avisamos antes de vencer.</p>
      </div>
      {days !== null && days < 0 && <Note tone="bad">Este certificado já venceu. Renove na certificadora antes de continuar.</Note>}
      {days !== null && days >= 0 && days <= 30 && <Note tone="warn">Faltam {days} dias para o certificado vencer. Renove logo para a nota não parar.</Note>}
      {days !== null && days > 30 && <Note tone="ok">Certificado válido por mais {days} dias.</Note>}
    </>
  );
};

const StepSefaz: React.FC<{ v: Getter; set: Setter }> = ({ v, set }) => {
  const cnpj = String(v('cnpj') || '');
  const cnpjBad = onlyDigits(cnpj).length === 14 && !isValidCnpj(cnpj);
  return (
    <>
      <p className="nf-lead">Em São Paulo, a loja precisa da Inscrição Estadual (IE) e de um credenciamento para a NFC-e na Sefaz. Lá você também gera o <b>CSC</b>, o código que assina o QR Code da nota.</p>
      <div className="nf-grid-2">
        <div><label className="nf-label" htmlFor="nf-cnpj">CNPJ</label>
          <input id="nf-cnpj" className="nf-input nf-mono" inputMode="numeric" placeholder="00.000.000/0000-00" value={formatCnpj(cnpj)} onChange={e => set({ cnpj: onlyDigits(e.target.value).slice(0, 14) })} aria-invalid={cnpjBad} />
          {cnpjBad && <p className="nf-help text-red-700">CNPJ inválido. Confira os números.</p>}</div>
        <div><label className="nf-label" htmlFor="nf-ie">Inscrição Estadual (IE)</label>
          <input id="nf-ie" className="nf-input nf-mono" inputMode="numeric" placeholder="Somente números" value={(v('inscricao_estadual') as string) || ''} onChange={e => set({ inscricao_estadual: onlyDigits(e.target.value).slice(0, 14) })} />
          <p className="nf-help">Não sabe? Consulte no <ExtLink href={FISCAL_LINKS.cadesp}>Cadesp</ExtLink>.</p></div>
      </div>
      <div><label className="nf-label" htmlFor="nf-razao">Razão social</label>
        <input id="nf-razao" className="nf-input" placeholder="Nome registrado da empresa" value={(v('razao_social') as string) || ''} onChange={e => set({ razao_social: e.target.value.slice(0, 120) })} /></div>
      <ol className="nf-howto">
        <li>Abra o <ExtLink href={FISCAL_LINKS.nfcePortalSp}>Portal da NFC-e SP</ExtLink> no computador onde o certificado A1 está instalado.</li>
        <li>Clique em <b>Credenciamento › Com validade jurídica</b>, escolha o certificado, marque o seu CNPJ, preencha nome, e-mail e telefone e clique em <b>Solicitar Credenciamento</b>.</li>
        <li>Depois, em <b>Gerenciar Cód. Segurança</b>, gere o CSC de <b>teste</b> e o de <b>validade jurídica</b> (botão <b>Novo Cód. Segurança</b>).</li>
        <li>Anote o <b>ID</b> (ex.: 000001) e o <b>CSC</b> (código longo) de cada um. Você vai colar esses códigos na Focus no próximo passo.</li>
      </ol>
      <Tick checked={!!v('sefaz_nfce_enabled')} onChange={c => set({ sefaz_nfce_enabled: c })} title="Já fiz o credenciamento da NFC-e e gerei o CSC">
        Mais informações no <ExtLink href={FISCAL_LINKS.nfceSefazSp}>site da Sefaz SP</ExtLink>.
      </Tick>
    </>
  );
};

const StepFocus: React.FC<{ v: Getter; set: Setter; settings: FiscalSettingsRow | null; actions: WizardActions; disabled: boolean }> = ({ v, set, settings, actions, disabled }) => (
  <>
    <p className="nf-lead">A Focus NFe é o emissor que conversa com a Sefaz. A conta é da sua loja e a mensalidade é paga direto para a Focus. Aqui no painel você só conecta os tokens.</p>
    <ol className="nf-howto">
      <li>Crie a conta da sua loja na Focus NFe. Planos e preços: <ExtLink href={FISCAL_LINKS.focusPlans}>focusnfe.com.br/precos</ExtLink>.</li>
      <li>No <ExtLink href={FISCAL_LINKS.focusPanel}>painel da Focus</ExtLink>, cadastre sua empresa (CNPJ e IE) e envie o <b>certificado A1 (.pfx) com a senha</b>.</li>
      <li>Na mesma empresa, preencha o <b>ID e o CSC da NFC-e</b> de homologação (teste) e de produção, que você gerou na Sefaz.</li>
      <li>Ainda na página da empresa, copie o <b>token de homologação</b> e cole abaixo. O de <b>produção</b> pode ficar para o último passo.</li>
    </ol>
    <div className="grid gap-2">
      <Tick checked={!!v('certificate_in_focus')} onChange={c => set({ certificate_in_focus: c })} title="Enviei o certificado A1 para a Focus" />
      <Tick checked={!!v('csc_in_focus')} onChange={c => set({ csc_in_focus: c })} title="Preenchi o ID e o CSC da NFC-e na Focus" />
    </div>
    <div className="grid gap-3">
      <TokenCard title="Token de homologação" subtitle="Usado nas notas de teste, sem valor fiscal." hint={settings?.focus_homolog_hint || null} connectedAt={settings?.focus_homolog_connected_at || null}
        badge={<span className="nf-pill" data-tone="blue">Teste</span>} disabled={disabled}
        onSave={async t => { await actions.saveToken('homologacao', t); actions.notify('Focus NFe conectada', 'success', 'Token de homologação verificado e guardado com segurança.'); }}
        onRemove={() => actions.removeToken('homologacao')} />
      <TokenCard title="Token de produção" subtitle="Usado nas notas de verdade. Opcional agora." hint={settings?.focus_prod_hint || null} connectedAt={settings?.focus_prod_connected_at || null}
        badge={<span className="nf-pill" data-tone="green">Valendo</span>} disabled={disabled}
        onSave={async t => { await actions.saveToken('producao', t); actions.notify('Token de produção conectado', 'success'); }}
        onRemove={() => actions.removeToken('producao')} />
    </div>
    <Note tone="info">Conferimos o token direto na Focus antes de salvar. Ele fica guardado cifrado no servidor e só é usado para emitir as suas notas. Depois de salvo, ninguém consegue ver o token, nem aqui no painel.</Note>
  </>
);

const StepTest: React.FC<{ settings: FiscalSettingsRow | null; readiness: { total: number; ready: number }; test: PublicFiscalDocument | null; testing: boolean; disabled: boolean; onTest: () => void }> = ({ settings, readiness, test, testing, disabled, onTest }) => {
  const checks = [
    { ok: isValidCnpj(settings?.cnpj), label: 'CNPJ e IE preenchidos (passo 3)' },
    { ok: !!settings?.focus_homolog_connected_at, label: 'Token de homologação conectado (passo 4)' },
    { ok: readiness.ready > 0, label: 'Pelo menos um produto com dados fiscais completos (passo 5)' },
  ];
  const ready = checks.every(c => c.ok);
  return (
    <>
      <p className="nf-lead">A nota de teste vai para a Sefaz em <b>homologação</b>: é igual a uma nota real, mas <b>sem valor fiscal</b>. Se algo estiver errado, mostramos o motivo em português simples.</p>
      <ul className="grid gap-2">
        {checks.map(c => (
          <li key={c.label} className="flex items-center gap-2.5 text-[14px]"><span className={`w-6 h-6 rounded-full grid place-items-center ${c.ok ? 'bg-green-100 text-green-700' : 'bg-slate-100 text-slate-400'}`}>{c.ok ? <Check className="w-3.5 h-3.5" /> : '·'}</span>{c.label}</li>
        ))}
      </ul>
      <div className="flex flex-wrap items-center gap-3">
        <button type="button" className="nf-btn nf-btn-primary h-12 px-6 text-[15px]" disabled={!ready || testing || disabled} onClick={onTest}>
          {testing ? <><Loader2 className="w-5 h-5 nf-spin" />Emitindo nota de teste…</> : <><FileCheck2 className="w-5 h-5" />{settings?.test_invoice_ok_at ? 'Emitir outro teste' : 'Emitir nota de teste'}</>}
        </button>
        {settings?.test_invoice_ok_at && <span className="nf-pill" data-tone="green"><Check className="w-3.5 h-3.5" />Teste aprovado em {fmtDate(settings.test_invoice_ok_at)}</span>}
      </div>
      {test && <DocCard doc={test} />}
    </>
  );
};

const StepLive: React.FC<{ settings: FiscalSettingsRow | null; actions: WizardActions; disabled: boolean }> = ({ settings, actions, disabled }) => {
  const [busy, setBusy] = useState(false);
  const save = async (patch: FiscalSettingsPatch, ok?: string) => {
    setBusy(true);
    try { await actions.saveSettings(patch); if (ok) actions.notify(ok, 'success'); }
    catch (e: any) { actions.notify('Não foi possível salvar', 'error', e?.message); }
    finally { setBusy(false); }
  };
  const live = !!settings?.live_enabled;
  const prod = settings?.environment === 'producao';
  return (
    <>
      <p className="nf-lead">Escolha como o caixa vai se comportar. Você pode mudar isso a qualquer momento.</p>
      <div className="grid gap-3">
        <div className="rounded-[18px] border border-slate-200 p-4 flex flex-wrap items-center justify-between gap-3">
          <div><div className="font-bold">Perguntar “CPF na nota?”</div><div className="text-[13px] text-slate-500">O campo de CPF aparece no fim da venda.</div></div>
          <Seg label="Quando perguntar CPF" value={settings?.ask_cpf || 'always'} onChange={x => save({ ask_cpf: x })}
            options={[{ value: 'always', label: 'Sempre perguntar' }, { value: 'on_request', label: 'Só se o cliente pedir' }]} />
        </div>
        <div className="rounded-[18px] border border-slate-200 p-4 flex items-center justify-between gap-3">
          <div><div className="font-bold">Emitir sozinho depois da venda paga</div><div className="text-[13px] text-slate-500">Desligado, o caixa mostra o botão “Emitir nota” para você decidir em cada venda.</div></div>
          <Switch label="Emitir sozinho depois da venda paga" checked={settings?.auto_emit ?? true} onChange={x => save({ auto_emit: x })} disabled={busy || disabled} />
        </div>
        <div className="rounded-[18px] border border-slate-200 p-4 grid gap-3">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div><div className="font-bold">Ambiente</div><div className="text-[13px] text-slate-500">Em teste, as notas saem sem valor fiscal. Em produção, valem de verdade.</div></div>
            <Seg label="Ambiente" value={settings?.environment || 'homologacao'} onChange={x => {
              if (x === 'producao' && !settings?.focus_prod_connected_at) { actions.notify('Conecte o token de produção', 'warning', 'Cole o token de produção da Focus logo abaixo.'); return; }
              void save({ environment: x }, x === 'producao' ? 'Notas de verdade ativadas' : 'Voltamos para o modo teste');
            }} options={[{ value: 'homologacao', label: 'Teste' }, { value: 'producao', label: 'Valendo (produção)' }]} />
          </div>
          {!settings?.focus_prod_connected_at && (
            <TokenCard title="Token de produção" subtitle="Necessário para emitir notas de verdade." hint={null} connectedAt={null} badge={<span className="nf-pill" data-tone="green">Valendo</span>} disabled={disabled}
              onSave={async t => { await actions.saveToken('producao', t); actions.notify('Token de produção conectado', 'success'); }} onRemove={() => actions.removeToken('producao')} />
          )}
        </div>
      </div>
      <div className={`rounded-[22px] p-5 flex flex-wrap items-center justify-between gap-4 ${live ? 'bg-green-50 border border-green-200' : 'bg-slate-900 text-white'}`}>
        <div className="flex items-center gap-3">
          <div className={`w-12 h-12 rounded-2xl grid place-items-center ${live ? 'bg-green-600 text-white' : 'bg-white/10'}`}>{live ? <PartyPopper className="w-6 h-6" /> : <Rocket className="w-6 h-6" />}</div>
          <div>
            <div className="font-extrabold text-[16px]">{live ? (prod ? 'Nota fiscal ligada no caixa' : 'Caixa emitindo notas de teste') : 'Ligar a nota fiscal no caixa'}</div>
            <div className={`text-[13px] ${live ? 'text-green-800' : 'text-white/70'}`}>{live ? 'Depois de cada venda paga, a nota sai pela sua conta na Focus.' : settings?.test_invoice_ok_at ? 'Tudo pronto. Ligue quando quiser.' : 'Emita uma nota de teste com sucesso antes (passo 6).'}</div>
          </div>
        </div>
        <Switch label="Ligar a nota fiscal no caixa" checked={live} disabled={busy || disabled || (!live && !settings?.test_invoice_ok_at)}
          onChange={x => save({ live_enabled: x }, x ? 'Nota fiscal ligada no caixa' : 'Nota fiscal desligada no caixa')} />
      </div>
    </>
  );
};
