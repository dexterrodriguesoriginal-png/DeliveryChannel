// @vitest-environment happy-dom
import React from 'react';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
vi.mock('../../src/lib/supabase', () => ({ supabase: {}, isSupabaseConfigured: false }));
import { NotaFiscalWizard, type WizardActions } from '../../src/components/establishment/fiscal/NotaFiscalWizard';
import { PosFiscalStep } from '../../src/components/establishment/fiscal/PosFiscalStep';
import { maxReachableStep, overallStatus, productsReadiness, progressPercent, stepDone } from '../../src/lib/fiscal/wizard';
import type { FiscalSettingsRow } from '../../supabase/functions/_shared/fiscal/types';
import type { PublicFiscalDocument } from '../../src/lib/fiscal/fiscalRepository';
import type { Category, Product } from '../../src/types';

afterEach(cleanup);

const base: FiscalSettingsRow = {
  tenant_id: 't', needs_invoice: null, business_kind: null, legal_notice_accepted_at: null, cnpj: null, razao_social: null, inscricao_estadual: null, uf: 'SP',
  regime_tributario: null, certificate_in_focus: false, certificate_valid_until: null, sefaz_nfce_enabled: false, csc_in_focus: false, contingency_in_focus: false,
  focus_homolog_connected_at: null, focus_homolog_hint: null, focus_prod_connected_at: null, focus_prod_hint: null, test_invoice_ok_at: null,
  environment: 'homologacao', live_enabled: false, live_enabled_at: null, ask_cpf: 'always', auto_emit: true, current_step: 1,
};
const products = [
  { id: 'p1', name: 'Cerveja Lata 350ml', categoryId: 'c1', isActive: true, price: 6 },
  { id: 'p2', name: 'X-Salada', categoryId: 'c2', isActive: true, price: 20 },
] as Product[];
const categories = [{ id: 'c1', name: 'Cervejas' }, { id: 'c2', name: 'Lanches' }] as Category[];
const ready = { ncm: '22030000', cest: '0302100', cfop: '5405', icms_cst: '500', origem: 0, unidade: 'UN' };

function actions(over: Partial<WizardActions> = {}): WizardActions {
  return {
    saveSettings: vi.fn(async p => ({ ...base, ...p } as FiscalSettingsRow)), saveToken: vi.fn(async () => {}), removeToken: vi.fn(async () => {}),
    testInvoice: vi.fn(), applyTemplate: vi.fn(async () => 1), saveProduct: vi.fn(async () => {}), invite: vi.fn(async () => {}), revokeInvite: vi.fn(async () => {}),
    notify: vi.fn(), ...over,
  };
}
const wizard = (settings: FiscalSettingsRow | null, a = actions(), extra: Partial<React.ComponentProps<typeof NotaFiscalWizard>> = {}) =>
  render(<NotaFiscalWizard settings={settings} products={products} categories={categories} fiscal={{}} categoryDefaults={{}} invites={[]} isOwner actions={a} {...extra} />);

describe('regras do passo a passo', () => {
  it('calcula passos concluídos, progresso e até onde dá para ir', () => {
    const s = { ...base, needs_invoice: 'yes', business_kind: 'simples', legal_notice_accepted_at: '2026-12-07', certificate_valid_until: '2027-10-01', cnpj: '11222333000181', inscricao_estadual: '110042490114', razao_social: 'Loja', sefaz_nfce_enabled: true } as FiscalSettingsRow;
    const r = productsReadiness(products, { p1: ready }, 1);
    expect(r).toEqual({ total: 2, ready: 1 });
    const done = stepDone(s, r, new Date('2026-12-07T12:00:00Z'));
    expect(done).toEqual({ 1: true, 2: true, 3: true, 4: false, 5: false, 6: false, 7: false });
    expect(progressPercent(done)).toBe(43);
    expect(maxReachableStep(done, 2)).toBe(4);
    expect(stepDone({ ...s, certificate_valid_until: '2026-12-01' }, r, new Date('2026-12-07T12:00:00Z'))[2]).toBe(false);
    expect(overallStatus(null).label).toBe('Não configurada');
    expect(overallStatus({ ...s, live_enabled: true, environment: 'producao' }).label).toBe('Ligada no caixa');
    expect(overallStatus({ ...s, needs_invoice: 'no' }).label).toBe('Loja sem nota');
  });
});

describe('NotaFiscalWizard', () => {
  it('passo 1: só continua com resposta, tipo de empresa e aviso aceito; salva o regime e avança', async () => {
    const a = actions();
    wizard(null, a);
    expect(screen.getByRole('progressbar').getAttribute('aria-valuenow')).toBe('0');
    const next = screen.getByRole('button', { name: /^Salvar e continuar$/ });
    expect(next).toHaveProperty('disabled', true);
    fireEvent.click(screen.getByRole('button', { name: /Sim, preciso emitir/ }));
    fireEvent.click(screen.getByRole('button', { name: /Simples Nacional/ }));
    expect(next).toHaveProperty('disabled', true);
    fireEvent.click(screen.getByRole('checkbox', { name: /responsabilidade fiscal é da minha loja/ }));
    expect(next).toHaveProperty('disabled', false);
    await act(async () => { fireEvent.click(next); });
    expect(a.saveSettings).toHaveBeenCalledWith({ needs_invoice: 'yes', business_kind: 'simples', accept_legal_notice: true, regime_tributario: 1, current_step: 2 });
    expect(await screen.findByRole('heading', { name: 'Certificado digital A1' })).toBeTruthy();
  });

  it('“Não sei” explica a regra e não deixa avançar; “Não preciso” salva sem pedir aviso', async () => {
    const a = actions();
    wizard(null, a);
    fireEvent.click(screen.getByRole('button', { name: /Não sei/ }));
    expect(screen.getByText(/MEI que vende para pessoa física/)).toBeTruthy();
    expect(screen.getByRole('button', { name: /^Salvar e continuar$/ })).toHaveProperty('disabled', true);
    fireEvent.click(screen.getByRole('button', { name: /Não preciso/ }));
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: /^Salvar$/ })); });
    expect(a.saveSettings).toHaveBeenCalledWith({ needs_invoice: 'no', current_step: 1 });
  });

  it('loja que não precisa de nota vê um estado tranquilo', () => {
    wizard({ ...base, needs_invoice: 'no' });
    expect(screen.getByText(/sua loja não emite nota por aqui/)).toBeTruthy();
  });

  it('“Salvar e continuar depois” guarda o rascunho sem avançar', async () => {
    const a = actions();
    wizard({ ...base, needs_invoice: 'yes', business_kind: 'simples', legal_notice_accepted_at: '2026-12-01T10:00:00Z', current_step: 2 }, a);
    fireEvent.change(screen.getByLabelText('Até quando o certificado vale?'), { target: { value: '2027-11-30' } });
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: /continuar depois/ })); });
    expect(a.saveSettings).toHaveBeenCalledWith({ certificate_valid_until: '2027-11-30', current_step: 2 });
    expect(a.notify).toHaveBeenCalledWith('Progresso salvo', 'success', expect.any(String));
    expect(screen.getByRole('heading', { name: 'Certificado digital A1' })).toBeTruthy();
  });

  it('passo 4: token como senha, verificado e nunca mostrado de volta (só os 4 últimos)', async () => {
    const a = actions();
    const s = { ...base, current_step: 4 } as FiscalSettingsRow;
    const view = wizard(s, a, { initialStep: 4 });
    const input = screen.getByLabelText('Token de homologação') as HTMLInputElement;
    expect(input.type).toBe('password');
    fireEvent.change(input, { target: { value: 'HOMOLOGTOKEN123456' } });
    await act(async () => { fireEvent.click(within(input.closest('.nf-token') as HTMLElement).getByRole('button', { name: 'Conectar' })); });
    expect(a.saveToken).toHaveBeenCalledWith('homologacao', 'HOMOLOGTOKEN123456');
    view.rerender(<NotaFiscalWizard settings={{ ...s, focus_homolog_connected_at: '2026-12-07T12:00:00Z', focus_homolog_hint: '3456' }} products={products} categories={categories} fiscal={{}} categoryDefaults={{}} invites={[]} isOwner actions={a} initialStep={4} />);
    expect(screen.getByText('•••• 3456')).toBeTruthy();
    expect(document.body.innerHTML).not.toContain('HOMOLOGTOKEN123456');
  });

  it('passo 5: mostra o que falta, aplica modelo por categoria e edita produto', async () => {
    const a = actions();
    wizard({ ...base, regime_tributario: 1, current_step: 5 }, a, { initialStep: 5, fiscal: { p1: { product_id: 'p1', ...ready } } });
    expect(screen.getByText('1 de 2 produtos prontos para a nota')).toBeTruthy();
    expect(screen.getAllByText('falta NCM').length).toBeGreaterThan(0);
    const lanches = screen.getAllByText('Lanches').map(e => e.closest('.nf-cat')).find(Boolean) as HTMLElement;
    expect(within(lanches).getByRole('button', { name: /refeições/i }).getAttribute('aria-pressed')).toBe('true');
    await act(async () => { fireEvent.click(within(lanches).getByRole('button', { name: /Aplicar a 1 produto/ })); });
    expect(a.applyTemplate).toHaveBeenCalledWith('c2', expect.objectContaining({ key: 'refeicoes' }), false);
    fireEvent.click(screen.getByRole('button', { name: /X-Salada/ }));
    const drawer = screen.getByRole('dialog', { name: /Dados fiscais de X-Salada/ });
    fireEvent.click(within(drawer).getByRole('button', { name: /Sugestão: 2106\.90\.90/ }));
    fireEvent.change(within(drawer).getByLabelText('CFOP'), { target: { value: '5102' } });
    fireEvent.change(within(drawer).getByLabelText('CSOSN'), { target: { value: '102' } });
    expect(within(drawer).getByText('Tudo certo para emitir a nota deste produto.')).toBeTruthy();
    await act(async () => { fireEvent.click(within(drawer).getByRole('button', { name: 'Salvar' })); });
    expect(a.saveProduct).toHaveBeenCalledWith(expect.objectContaining({ product_id: 'p2', ncm: '21069090', cfop: '5102', icms_cst: '102', origem: 0, unidade: 'UN' }));
  });

  it('passo 5: convite do contador só registra (sem e-mail) e avisa isso', async () => {
    const a = actions();
    wizard({ ...base, current_step: 5 }, a, { initialStep: 5 });
    expect(screen.getByText(/nenhum e-mail é enviado/)).toBeTruthy();
    fireEvent.change(screen.getByLabelText('E-mail do contador'), { target: { value: 'ana@contab.com.br' } });
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: /Convidar/ })); });
    expect(a.invite).toHaveBeenCalledWith('ana@contab.com.br', '');
  });

  it('passo 7: não liga o caixa sem teste aprovado; produção exige token de produção', async () => {
    const a = actions();
    wizard({ ...base, current_step: 7 }, a, { initialStep: 7 });
    expect(screen.getByRole('switch', { name: 'Ligar a nota fiscal no caixa' })).toHaveProperty('disabled', true);
    fireEvent.click(screen.getByRole('button', { name: 'Valendo (produção)' }));
    expect(a.saveSettings).not.toHaveBeenCalled();
    expect(a.notify).toHaveBeenCalledWith('Conecte o token de produção', 'warning', expect.any(String));
  });
});

const doc = (over: Partial<PublicFiscalDocument> = {}): PublicFiscalDocument => ({
  id: 'd1', tenant_id: 't', order_id: 'o1', kind: 'sale', environment: 'homologacao', ref: 'dcv-1', status: 'authorized', contingency: false, attempts: 1,
  created_at: '2026-12-07T15:00:00Z', authorized_at: '2026-12-07T15:00:02Z', numero: '12', serie: '1', danfe_url: 'https://homologacao.focusnfe.com.br/d.html', qrcode_url: 'https://q', ...over,
} as PublicFiscalDocument);
const pos = { module_enabled: true, live: true, environment: 'homologacao' as const, ask_cpf: 'always' as const, auto_emit: true, queued: 0 };
const T0 = new Date('2026-12-07T15:05:00Z').getTime();

describe('PosFiscalStep (nota no fim da venda)', () => {
  it('emite sozinho após a venda paga e mostra DANFE e QR', async () => {
    const repo = { emit: vi.fn(async () => doc()), status: vi.fn(), cancel: vi.fn() };
    render(<PosFiscalStep tenantId="t" sale={{ id: 'o1', totalAmount: 30, paymentStatus: 'PAID' }} pos={pos} cpf="52998224725" repo={repo} now={() => T0} onNewSale={vi.fn()} onClose={vi.fn()} />);
    expect(await screen.findByText('Nota autorizada')).toBeTruthy();
    expect(repo.emit).toHaveBeenCalledWith('t', 'o1', '52998224725');
    expect(screen.getByRole('link', { name: /Ver nota \(DANFE\)/ }).getAttribute('href')).toBe('https://homologacao.focusnfe.com.br/d.html');
    expect(screen.getByText('Modo teste')).toBeTruthy();
  });

  it('Pix pendente: pede confirmação, confirma e então emite', async () => {
    const repo = { emit: vi.fn(async () => doc()), status: vi.fn(), cancel: vi.fn() };
    const confirm = vi.fn(async () => {});
    render(<PosFiscalStep tenantId="t" sale={{ id: 'o1', totalAmount: 30, paymentStatus: 'PENDING' }} pos={pos} repo={repo} now={() => T0} onConfirmPix={confirm} onNewSale={vi.fn()} onClose={vi.fn()} />);
    expect(screen.getByText('Confirme o Pix para emitir a nota')).toBeTruthy();
    expect(repo.emit).not.toHaveBeenCalled();
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: /Pix recebido/ })); });
    expect(confirm).toHaveBeenCalledWith('o1');
    expect(await screen.findByText('Nota autorizada')).toBeTruthy();
  });

  it('Sefaz fora do ar: avisa que a venda está salva e acompanha a fila até autorizar', async () => {
    const repo = { emit: vi.fn(async () => doc({ status: 'queued', friendly_message: 'A Sefaz está fora do ar. A venda está salva.', next_attempt_at: new Date(T0 + 1000).toISOString(), danfe_url: null, qrcode_url: null, numero: null })),
      status: vi.fn(async () => doc()), cancel: vi.fn() };
    render(<PosFiscalStep tenantId="t" sale={{ id: 'o1', totalAmount: 30, paymentStatus: 'PAID' }} pos={pos} repo={repo} now={() => T0} pollMs={5} onNewSale={vi.fn()} onClose={vi.fn()} />);
    expect(await screen.findByText(/Na fila/)).toBeTruthy();
    expect(screen.getByText(/Pode seguir vendendo/)).toBeTruthy();
    expect(screen.getByText(/A venda está salva/)).toBeTruthy();
    await waitFor(() => expect(screen.getByText('Nota autorizada')).toBeTruthy(), { timeout: 3000 });
    expect(repo.status).toHaveBeenCalledWith('t', 'd1');
  });

  it('rejeição mostra o motivo simples e permite tentar de novo', async () => {
    const repo = { emit: vi.fn(async () => doc({ status: 'rejected', friendly_message: 'X-Salada: falta NCM', danfe_url: null, qrcode_url: null })), status: vi.fn(), cancel: vi.fn() };
    render(<PosFiscalStep tenantId="t" sale={{ id: 'o1', totalAmount: 30, paymentStatus: 'PAID' }} pos={pos} repo={repo} now={() => T0} onNewSale={vi.fn()} onClose={vi.fn()} />);
    expect(await screen.findByText('X-Salada: falta NCM')).toBeTruthy();
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: /Tentar de novo/ })); });
    expect(repo.emit).toHaveBeenCalledTimes(2);
  });

  it('cancela dentro de 30 minutos com motivo; depois do prazo o botão some', async () => {
    const repo = { emit: vi.fn(async () => doc()), status: vi.fn(), cancel: vi.fn(async () => doc({ status: 'cancelled' })) };
    const { unmount } = render(<PosFiscalStep tenantId="t" sale={{ id: 'o1', totalAmount: 30, paymentStatus: 'PAID' }} pos={pos} repo={repo} now={() => T0} onNewSale={vi.fn()} onClose={vi.fn()} />);
    fireEvent.click(await screen.findByRole('button', { name: /Cancelar nota/ }));
    const confirm = screen.getByRole('button', { name: /Confirmar cancelamento/ });
    fireEvent.change(screen.getByLabelText(/Motivo do cancelamento/), { target: { value: 'erro' } });
    expect(confirm).toHaveProperty('disabled', true);
    fireEvent.change(screen.getByLabelText(/Motivo do cancelamento/), { target: { value: 'Cliente desistiu da compra no caixa' } });
    await act(async () => { fireEvent.click(confirm); });
    expect(repo.cancel).toHaveBeenCalledWith('t', 'd1', 'Cliente desistiu da compra no caixa');
    expect(await screen.findByText('Nota cancelada')).toBeTruthy();
    unmount();
    render(<PosFiscalStep tenantId="t" sale={{ id: 'o1', totalAmount: 30, paymentStatus: 'PAID' }} pos={pos} repo={{ ...repo, emit: vi.fn(async () => doc()) }} now={() => T0 + 31 * 60_000} onNewSale={vi.fn()} onClose={vi.fn()} />);
    expect(await screen.findByText('Nota autorizada')).toBeTruthy();
    expect(screen.queryByRole('button', { name: /Cancelar nota/ })).toBeNull();
  });

  it('sem emissão automática, espera o caixa tocar em “Emitir nota fiscal”', async () => {
    const repo = { emit: vi.fn(async () => doc()), status: vi.fn(), cancel: vi.fn() };
    render(<PosFiscalStep tenantId="t" sale={{ id: 'o1', totalAmount: 30, paymentStatus: 'PAID' }} pos={{ ...pos, auto_emit: false }} repo={repo} now={() => T0} onNewSale={vi.fn()} onClose={vi.fn()} />);
    expect(repo.emit).not.toHaveBeenCalled();
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: 'Emitir nota fiscal' })); });
    expect(repo.emit).toHaveBeenCalled();
  });
});
