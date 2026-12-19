// @vitest-environment happy-dom
import { models } from '../design/models';
import { keyBuffer, type Delivery } from '../screensaver/keyBuffer';
import { scaleApi } from '../../repositories/pdvScaleRepository';
vi.mock('../../repositories/pdvScaleRepository', () => ({
  scaleApi: {
    device: vi.fn(async () => ({
      enabled: true,
      prefix: '2',
      pluDigits: 5,
      valueDigits: 6,
      valueKind: 'WEIGHT',
    })),
  },
}));
import {pixApi} from '../payment/pixRepository';
vi.mock('../payment/pixRepository',()=>({pixApi:{provider:vi.fn(async()=>undefined),resume:vi.fn(async()=>({sale:null,reviews:null})),charge:vi.fn(),confirm:vi.fn(),cancel:vi.fn()}}));
import { SaleScreen } from './SaleScreen';
import { add, emptyCart } from './cart';
import { createPdvSale, type PdvSaleSummary } from '../../repositories/pdvSaleRepository';
import { PdvError } from '../pdvErrors';
vi.mock('../../repositories/pdvSaleRepository', () => ({ createPdvSale: vi.fn() }));
import React from 'react';
import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { PdvShell } from '../shell/PdvShell';
import type { PdvDeviceApi } from '../device/pdvDeviceApi';
import { loadCatalog, previewCoupon, type Product } from './pdvCatalogApi';
import { newSaleKey } from './saleInput';
vi.mock('./pdvCatalogApi', () => ({ loadCatalog: vi.fn(), previewCoupon: vi.fn() }));
vi.mock('./saleInput', async (importOriginal) => ({
  ...(await importOriginal<typeof import('./saleInput')>()),
  newSaleKey: vi.fn(() => crypto.randomUUID()),
}));
const bread: Product = {
  id: 'p',
  name: 'Pão',
  category: 'Padaria',
  listPriceCents: 1000,
  priceCents: 1000,
  sku: 'P1',
  codes: ['789'],
  categoryId: '1',
  categoryOrder: 0,
  categoryImage: null,
  categoryColor: null,
  photo: null,
  soldByWeight: true,
  groups: [],
  unit: 'kg',
};
const milk = {
  ...bread,
  id: 'm',
  sku: 'L1',
  name: 'Leite',
  category: 'Bebidas',
  categoryId: '2',
  categoryOrder: 1,
  codes: ['123456'],
  soldByWeight: false,
  unit: 'un',
};
const operator = { userId: 'u', name: 'Lia' };
const api = {
  loadPaired: () => ({ token: 'device' }),
  context: async () => ({ tenantId: 't', deviceId: 'd', storeName: 'Loja', slug: 'loja' }),
  currentOperator: vi.fn(async () => operator),
  canSell: async () => true,
  mySession: async () => ({ session: { id: 's', register: { number: 1 } } }),
  username: async () => 'lia',
  verifyPin: async () => ({ ok: true, user_id: 'u' }),
  login: async () => operator,
  logout: vi.fn(async () => {}),
} as unknown as PdvDeviceApi;
const key = (key: string, target: EventTarget = window) =>
  fireEvent.keyDown(target as HTMLElement, { key, cancelable: true });
const click = (text: string) => fireEvent.click(screen.getByText(text));
const input = () => screen.getByLabelText('Referência + Enter') as HTMLInputElement;
const type = (target: HTMLElement, value: string) => fireEvent.change(target, { target: { value } });
const scan = (text: string) => {
  type(input(), text);
  key('Enter', input());
};
async function unlock() {
  type(await screen.findByLabelText('PIN'), '1234');
  click('Desbloquear');
  await screen.findByTestId('pdv-ready');
  const start = screen.queryByText('Nova Venda (PDV)');
  if (start && start.tagName === 'BUTTON') fireEvent.click(start);
  await screen.findByLabelText('Referência + Enter');
  await waitFor(() => expect(screen.queryByLabelText('Carregando produtos')).toBeNull());
}
async function mount() {
  render(<PdvShell api={api} />);
  await unlock();
}
function viewport(width: number) {
  (window as unknown as { happyDOM: { setViewport: (size: { width: number }) => void } }).happyDOM.setViewport({ width });
}
beforeEach(() => {
  viewport(1366);
  vi.clearAllMocks();
  vi.stubGlobal('fetch', vi.fn().mockResolvedValue({ json: async () => ({}) }));
  vi.mocked(loadCatalog).mockResolvedValue([bread, milk]);
});
afterEach(() => {
  vi.useRealTimers();
  cleanup();
  vi.unstubAllGlobals();
});
it('recupera o catálogo e conserva o texto desconhecido', async () => {
  vi.mocked(loadCatalog).mockRejectedValueOnce(new Error());
  await mount();
  click('Tentar de novo');
  await waitFor(() => expect(screen.queryByLabelText('Carregando produtos')).toBeNull());
  expect(loadCatalog).toHaveBeenCalledTimes(2);
  scan('999');
  expect(input().value).toBe('999');
  expect(screen.getByText(/Produto não encontrado/)).toBeTruthy();
  scan('0,350*P1');
  expect(screen.getByText(/0,350 kg/, { selector: ".sale-line small" })).toBeTruthy();
});
it('aceita leitor rápido sem foco, bloqueia atalhos em modal e preserva a chave no bloqueio', async () => {
  await mount();
  input().blur();
  for (const c of '3*123456') {
    const target = document.activeElement as HTMLElement;
    if (key(c, target) && target === input()) type(target, input().value + c);
  }
  key('Enter', input());
  expect(screen.getByText(/3 un/, { selector: ".sale-line small" })).toBeTruthy();
  expect(key('F3')).toBe(false);
  expect(key('F5')).toBe(true);
  key('Escape');
  fireEvent.click(screen.getByText("Quantidade", { selector: "button" }));
  type(screen.getByRole('dialog').querySelector('input')!, '2');
  click('Confirmar');
  expect(screen.getByText(/2 un/, { selector: ".sale-line small" })).toBeTruthy();
  click('Bloquear');
  expect(key('F5')).toBe(true);
  await unlock();
  expect(screen.getByText(/2 un/, { selector: ".sale-line small" })).toBeTruthy();
  scan('123456');
  expect(newSaleKey).toHaveBeenCalledTimes(1);
  expect(key('F5')).toBe(false);
  expect(screen.getByRole('dialog', { name: 'Pagamento' })).toBeTruthy();
  key('Escape');
  key('F11');
  click('Cancelar');
  key('F2');
  click('Confirmar');
  expect(screen.getByText('Pedido vazio')).toBeTruthy();
  scan('123456');
  expect(newSaleKey).toHaveBeenCalledTimes(2);
  cleanup();
  expect(key('F11')).toBe(true);
});
it('troca operador com confirmação e descarta a venda', async () => {
  await mount();
  scan('123456');
  click('Sair (trocar operador)');
  click('Cancelar');
  expect(api.logout).not.toHaveBeenCalled();
  click('Sair (trocar operador)');
  click('Deixar aberto e sair');
  await unlock();
  expect(screen.getByText('Pedido vazio')).toBeTruthy();
  scan('123456');
  expect(newSaleKey).toHaveBeenCalledTimes(2);
});
it('abre grade por tecla ou botão, pede peso, recalcula e remove cupom', async () => {
  vi.mocked(previewCoupon).mockResolvedValue({
    valid: true,
    discount: 1,
    message: 'Cupom aplicado.',
  } as Awaited<ReturnType<typeof previewCoupon>>);
  await mount();
  key('F9');
  click('Padaria');
  click('Pão');
  type(screen.getByRole('dialog').querySelector('input')!, '0,350');
  click('Confirmar');
  click('Voltar');
  key('F7');
  type(screen.getByRole('dialog').querySelector('input')!, 'teste');
  click('Confirmar');
  await screen.findByText(/Cupom aplicado/);
  expect(screen.getByText(/2,50/)).toBeTruthy();
  scan('123456');
  await waitFor(() => expect(previewCoupon).toHaveBeenCalledTimes(2));
  click('Remover cupom');
  expect(screen.getByText(/13,50/, { selector: ".sale-total" })).toBeTruthy();
  key('F11');
  click('Confirmar');
  expect(screen.queryByText('Leite')).toBeNull();
});
it('navega nas sugestões e exige a opção obrigatória antes de inserir', async () => {
  vi.mocked(loadCatalog).mockResolvedValueOnce([
    {
      ...milk,
      groups: [
        {
          id: 'g',
          active: true,
          name: 'Sabor',
          minSelect: 1,
          maxSelect: 1,
          options: [{ id: 'a', active: true, name: 'Cacau', extraPriceCents: 100 }],
        } as Product['groups'][number],
      ],
    },
  ]);
  await mount();
  type(input(), 'lei');
  key('ArrowDown', input());
  key('Enter', input());
  click('Confirmar');
  expect(screen.getByRole('dialog')).toBeTruthy();
  click('Escolher');
  click('Confirmar');
  expect(screen.getByText(/1 × Cacau/, { selector: ".sale-line small" })).toBeTruthy();
  expect(document.querySelector('.sale-total')?.textContent).toContain('11,00');
});

const selectedTab = () => screen.getByRole('tab', { selected: true });

it('navega pelas categorias e recupera a aba depois de buscar em todas', async () => {
  await mount();
  key('F9');
  expect(selectedTab().textContent).toContain('Todos');
  key('End', selectedTab());
  expect(selectedTab().textContent).toContain('Bebidas');
  expect(document.activeElement).toBe(selectedTab());
  key('ArrowLeft', selectedTab());
  expect(screen.queryByText('Leite')).toBeNull();
  key('Home', selectedTab());
  key('ArrowRight', selectedTab());
  expect(selectedTab().textContent).toContain('Padaria');
  input().focus();
  type(input(), 'lei');
  expect(screen.getByText('Buscando em todas as categorias')).toBeTruthy();
  expect(screen.getByText('Leite')).toBeTruthy();
  type(input(), '');
  expect(selectedTab().textContent).toContain('Padaria');
  expect(screen.queryByText('Leite')).toBeNull();
  scan('123456');
  expect(screen.getByText(/1 un ×/)).toBeTruthy();
  key('F9');
  expect(screen.queryByRole('tablist')).toBeNull();
});

it('preserva a aba ao atualizar e volta a Todos se ela sumir', async () => {
  await mount();
  click('Ver produtos');
  click('Padaria');
  expect(document.activeElement).toBe(input());
  fireEvent.click(screen.getByLabelText('Atualizar catálogo'));
  await screen.findByText('Padaria');
  expect(selectedTab().textContent).toContain('Padaria');
  vi.mocked(loadCatalog).mockResolvedValueOnce([milk]);
  fireEvent.click(screen.getByLabelText('Atualizar catálogo'));
  await screen.findByText('Leite');
  expect(selectedTab().textContent).toContain('Todos');
});

it('substitui fotos com erro e adiciona apenas uma unidade por toque', async () => {
  vi.mocked(loadCatalog).mockResolvedValueOnce([bread, {
    ...milk, photo: 'https://example.org/leite', categoryImage: 'https://example.org/bebidas',
  }]);
  await mount();
  key('F9');
  const photo = () => document.querySelector<HTMLImageElement>('.sale-photo img')!;
  expect(screen.getByText('Pão').closest('button')?.querySelector('.sale-photo svg')).toBeTruthy();
  expect(photo().src).toBe('https://example.org/leite');
  fireEvent.error(photo());
  expect(photo().src).toBe('https://example.org/bebidas');
  fireEvent.error(photo());
  expect(photo()).toBeNull();
  expect(screen.getByText('B')).toBeTruthy();
  click('Leite');
  expect(screen.getByText(/1 un ×/)).toBeTruthy();
});

it('orienta a busca sem resultado e o cadastro no catálogo vazio', async () => {
  await mount();
  key('F9');
  type(input(), 'uva');
  expect(screen.getByText('Nenhum produto encontrado para “uva”')).toBeTruthy();
  vi.mocked(loadCatalog).mockResolvedValueOnce([]);
  fireEvent.click(screen.getByLabelText('Atualizar catálogo'));
  await screen.findByText('Nenhum produto cadastrado.');
  expect(screen.getByText('Cadastre produtos no painel da loja.')).toBeTruthy();
});

it('abre os adicionais pelo cartão antes de inserir', async () => {
  vi.mocked(loadCatalog).mockResolvedValueOnce([{ ...milk, groups: [{
    id: 'g', active: true, name: 'Sabor', minSelect: 1, maxSelect: 1,
    options: [{ id: 'a', active: true, name: 'Cacau', extraPriceCents: 100 }],
  } as Product['groups'][number]] }]);
  await mount();
  key('F9');
  click('Leite');
  expect(screen.getByRole('dialog', { name: 'Adicionais' })).toBeTruthy();
  expect(screen.getByText('Pedido vazio')).toBeTruthy();
});

const current = () => screen.queryByRole('region', { name: 'Item atual' });
const advance = (ms: number) => act(() => { vi.advanceTimersByTime(ms); });

it('reinicia os cinco segundos ao editar e mantém a busca em foco', async () => {
  await mount();
  vi.useFakeTimers();
  scan('123456');
  expect(current()?.querySelector('h1')?.textContent).toBe('Leite');
  expect(current()?.querySelector('.sale-saving')).toBeNull();
  expect(current()?.querySelector('.sale-photo svg')).toBeTruthy();
  advance(4500);
  key('F3');
  type(screen.getByRole('dialog').querySelector('input')!, '2');
  click('Confirmar');
  advance(4999);
  expect(current()?.querySelector('[aria-live="polite"]')?.textContent).toMatch(/Leite, 2 un, subtotal.*20,00/);
  expect(document.activeElement).toBe(input());
  advance(1);
  expect(current()).toBeNull();
  expect(document.querySelector('.sale-logo')).toBeTruthy();
});

it('prioriza a busca e F9, troca a seleção e volta ao repouso ao esvaziar', async () => {
  await mount();
  vi.useFakeTimers();
  scan('123456');
  scan('0,350*P1');
  expect(current()?.querySelector('h1')?.textContent).toBe('Pão');
  click('Leite');
  type(input(), 'pão');
  expect(current()).toBeNull();
  key('Escape');
  expect(current()?.querySelector('h1')?.textContent).toBe('Leite');
  key('F9');
  expect(current()).toBeNull();
  fireEvent.click(screen.getByText('Leite', { selector: '.sale-product-name' }));
  expect(current()).toBeNull();
  key('F9');
  expect(current()?.textContent).toContain('2 un');
  key('F2');
  click('Confirmar');
  expect(current()).toBeNull();
});

it('mostra economia e substitui a foto quebrada do item pela categoria', async () => {
  vi.mocked(loadCatalog).mockResolvedValueOnce([{ ...milk, listPriceCents: 1250, photo: '/leite.jpg' }]);
  await mount();
  scan('123456');
  expect(current()?.querySelector('.sale-saving')?.textContent).toMatch(/−20%.*2,50/);
  const photo = current()!.querySelector('img')!;
  expect(photo.getAttribute('src')).toBe('/leite.jpg');
  fireEvent.error(photo);
  expect(current()?.querySelector('.sale-photo b')?.textContent).toBe('B');
});

const sell = vi.mocked(createPdvSale);
const summary = {
  order_number: 42, subtotal: 10, total_amount: 10, discount: 0, payment_status: 'PAID',
  payments: [{ method: 'CASH', amount: 10, received: 20, change: 10 }], replayed: true,
} as PdvSaleSummary;
const payButton = () => screen.getByRole('button', { name: /Finalizar venda/ }) as HTMLButtonElement;
async function checkout() {
  await mount();
  scan('123456');
  key('F5');
}
it('avisa sem itens, prende o foco, divide e devolve o foco à referência', async () => {
  await mount();
  key('F5');
  expect(screen.getByText(/Adicione itens antes/)).toBeTruthy();
  scan('123456');
  click('Fechamento');
  expect(screen.getByText(/^PIX$/).closest('button')?.disabled).toBe(true);
  expect((screen.getByLabelText('Valor recebido') as HTMLInputElement).value).toContain('10,00');
  type(screen.getByLabelText('Valor recebido'), '9');
  expect(screen.getByText(/recebido é menor/)).toBeTruthy();
  expect(payButton().disabled).toBe(true);
  type(screen.getByLabelText('Valor recebido'), '20');
  expect(screen.getByText(/Troco.*10,00/)).toBeTruthy();
  key('3');
  type(screen.getByLabelText('Valor a pagar'), '4');
  expect(payButton().disabled).toBe(true);
  click('Adicionar outra forma');
  expect((screen.getByLabelText('Valor recebido') as HTMLInputElement).value).toContain('6,00');
  expect(payButton().disabled).toBe(false);
  payButton().focus();
  key('Tab');
  expect(document.activeElement).toBe(screen.getByText(/Voltar · Esc/));
  key('F11');
  key('Escape');
  expect(document.activeElement).toBe(input());
});
it('só envia uma vez, repete a mesma tentativa e imprime a venda recuperada', async () => {
  let fail!: (error: Error) => void;
  sell.mockImplementationOnce(() => new Promise((_, reject) => { fail = reject; })).mockResolvedValueOnce(summary);
  await checkout();
  type(screen.getByLabelText('Valor recebido'), '20');
  const button = payButton();
  fireEvent.click(button);
  fireEvent.click(button);
  key('Enter');
  expect(screen.getByRole('dialog').getAttribute('aria-busy')).toBe('true');
  expect(sell).toHaveBeenCalledTimes(1);
  expect(document.body.textContent).not.toContain('device');
  fail(new PdvError('timeout', 'NETWORK'));
  await screen.findByText('Tentar de novo');
  key('Escape');
  expect(screen.getByLabelText('Valor recebido').closest('fieldset')?.disabled).toBe(true);
  click('Tentar de novo');
  await screen.findByText('Venda concluída');
  expect(sell.mock.calls[1][0]).toBe(sell.mock.calls[0][0]);
  expect(sell.mock.calls[0][0].payments).toEqual([{ method:'CASH', amount:10, received:20 }]);
  expect(screen.getByText('Pedido vazio')).toBeTruthy();
  const receipt = document.querySelector('.pdv-receipt')!;
  for (const text of ['Leite','Lia','Troco','Documento sem valor fiscal']) expect(receipt.textContent).toContain(text);
  vi.stubGlobal('print', vi.fn().mockImplementationOnce(() => { throw new Error(); }));
  key('F8');
  expect(window.print).toHaveBeenCalledOnce();
  expect(screen.getByText(/Use Ctrl\+P/)).toBeTruthy();
  key('F2');
  scan('123456');
  expect(newSaleKey).toHaveBeenCalledTimes(2);
});
it('atualiza o catálogo em divergência e conserva o pedido', async () => {
  sell.mockRejectedValueOnce(new PdvError('', 'PAYMENT_TOTAL_MISMATCH'));
  await checkout();
  vi.mocked(loadCatalog).mockResolvedValueOnce([bread, { ...milk, priceCents: 1100 }]);
  key('Enter');
  await screen.findByText(/O total mudou/);
  await waitFor(() => expect(document.querySelector('.sale-total')?.textContent).toContain('11,00'));
  expect(loadCatalog).toHaveBeenCalledTimes(2);
});
it('aguarda a prévia e permite tirar o cupom sem permissão', async () => {
  sell.mockRejectedValueOnce(new PdvError('', 'DISCOUNT_FORBIDDEN'));
  vi.mocked(previewCoupon).mockResolvedValue({ valid:true, discount:1, message:'Aplicado' } as Awaited<ReturnType<typeof previewCoupon>>);
  await mount();
  scan('123456');
  key('F7');
  type(screen.getByRole('dialog').querySelector('input')!, 'teste');
  click('Confirmar');
  key('F5');
  expect(screen.getByRole('button', {name:'Validando cupom…'})).toBeTruthy();
  await screen.findByRole('button', {name:/Finalizar venda/});
  key('Enter');
  await screen.findByText(/permissão para aplicar/);
  click('Continuar sem cupom');
  expect((screen.getByLabelText('Valor recebido') as HTMLInputElement).value).toContain('10,00');
});
it('orienta a reabertura do caixa', async () => {
  sell.mockRejectedValueOnce(new PdvError('', 'CASH_SESSION_REQUIRED'));
  await checkout();
  key('Enter');
  await screen.findByText(/O caixa está fechado/);
  expect(screen.getByText('Abrir caixa')).toBeTruthy();
});
it('não envia quando a conexão cai', async () => {
  await checkout();
  const online = vi.spyOn(navigator, 'onLine', 'get').mockReturnValue(false);
  try {
    fireEvent(window, new Event('offline'));
    key('Enter');
    expect(screen.getByText(/A venda só é finalizada com internet/)).toBeTruthy();
    expect(sell).not.toHaveBeenCalled();
  } finally { online.mockRestore(); }
});

it('preserva a tentativa mesmo após bloquear e desbloquear o caixa', async () => {
  sell.mockRejectedValueOnce(new PdvError('timeout', 'NETWORK')).mockResolvedValueOnce(summary);
  await checkout();
  key('2');
  key('Enter');
  await screen.findByText('Tentar de novo');
  click('Bloquear');
  await unlock();
  click('Tentar de novo');
  await screen.findByText('Venda concluída');
  expect(sell.mock.calls[1][0]).toBe(sell.mock.calls[0][0]);
});

it('encerra uma vez e mantém as duas linhas no comprovante até o protetor', async () => {
  const cart = add(add(emptyCart, milk, 1, 'a'), bread, 0.5, 'b');
  const props = {
    cart, setCart: vi.fn(), onSaleEnded: vi.fn(), onLogout: vi.fn(), online: true,
    ctx: { tenantId: 't', storeName: 'Loja', logoUrl: null, deviceName: 'Balcão' },
    operator, session: { register: { id: 'c', name: 'Principal', number: 1 } },
    deviceToken: 'device',
  };
  sell.mockResolvedValueOnce({ ...summary, subtotal:15, total_amount:15, replayed:false,
    payments:[{ method:'CASH', amount:15, received:20, change:5 }] });
  const { rerender } = render(<SaleScreen {...props}/>);
  await waitFor(() => expect(screen.queryByLabelText('Carregando produtos')).toBeNull());
  key('F5');
  fireEvent.click(screen.getByRole('button', { name:'2' }));
  fireEvent.click(screen.getByRole('button', { name:'0' }));
  key('Enter');
  await screen.findByText('Venda concluída');
  expect(props.setCart).toHaveBeenCalledWith(emptyCart);
  expect(props.onSaleEnded).toHaveBeenCalledOnce();
  expect(sell.mock.calls[0][0].payments).toEqual([{method:'CASH', amount:15, received:20}]);
  const text = document.querySelector('.pdv-receipt')?.textContent;
  for (const part of ['Pão','0,500 kg','Leite','Balcão','Caixa 1']) expect(text).toContain(part);
  rerender(<SaleScreen {...props} covered cart={emptyCart}/>);
  expect(screen.queryByText('Venda concluída')).toBeNull();
});

import * as cash from '../../repositories/pdvCashRepository';
import { totalPieces } from '../cash/Counting';
vi.mock('../../repositories/pdvCashRepository', () => ({
  getMyCashSummary: vi.fn(), createCashMovement: vi.fn(), grantApproval: vi.fn(), closeCashSession: vi.fn(),
}));
const now = new Date().toISOString();
async function drawer() {
  vi.mocked(cash.getMyCashSummary).mockResolvedValue({
    register: 'Balcão', operator: 'Lia', opening_float: 20, opened_at: now, sale_count: 1,
    sales: [{ number: 123, created_at: now, amount: 988 }], movements: [], pdv_blind_close: true,
    pdv_show_difference: false, pdv_close_diff_limit: 5, pdv_withdrawal_limit: 200,
  });
  await mount();
  expect(key('F1')).toBe(false);
  await screen.findByText('Sangria');
  expect(document.body.textContent).not.toContain('988,00');
}
it('soma cédulas e moedas em centavos', () => {
  expect(totalPieces({20000:2, 500:1, 5:3})).toBe(40515);
});
it('F1 isola leitor e Esc volta um nível', async () => {
  await drawer();
  click('Suprimento');
  key('Escape');
  await screen.findByText('Sangria');
  for (const digit of '123456') key(digit);
  key('Enter');
  expect(input().value).toBe('');
  key('Escape');
  expect(screen.queryByText('Sangria')).toBeNull();
});
it('bloqueia F1 com itens', async () => {
  await mount();
  scan('123456');
  key('F1');
  expect(cash.getMyCashSummary).not.toHaveBeenCalled();
  expect(screen.getByText(/Conclua ou descarte/)).toBeTruthy();
});
it('reenvia sangria com a mesma chave sem exibir PIN ou token', async () => {
  await drawer();
  vi.mocked(cash.createCashMovement).mockRejectedValueOnce(new PdvError('Gerente','APPROVAL_REQUIRED'))
    .mockResolvedValueOnce({id:'1',kind:'WITHDRAWAL',amount:250,reason:'Cofre',created_at:now,operator:'Lia',approved_by:'m',approver:'Ana',replayed:false});
  vi.mocked(cash.grantApproval).mockResolvedValue({ok:true,approval_token:'private-value',expires_at:now,approver_name:'Ana'});
  click('Sangria');
  type(screen.getByLabelText('Valor (R$)'), '250');
  key('Enter');
  type(await screen.findByLabelText('Usuário do gerente'), 'ana');
  const pin = screen.getByLabelText('PIN do gerente');
  type(pin, '9372');
  expect(document.body.innerHTML).not.toContain('9372');
  fireEvent.submit(pin.closest('form')!);
  await screen.findByText('Movimento registrado');
  expect(document.body.innerHTML).not.toContain('private-value');
  expect((pin as HTMLInputElement).value).toBe('');
  const calls = vi.mocked(cash.createCashMovement).mock.calls;
  expect(calls[1][5]).toBe(calls[0][5]);
  expect(calls[1][6]).toBe('private-value');
});
it('fecha às cegas e imprime somente a contagem', async () => {
  await drawer();
  vi.mocked(cash.closeCashSession).mockResolvedValue({status:'CLOSED',closed_at:now,close_mode:'BLIND',difference_registered:true});
  click('Fechar caixa');
  type(screen.getByLabelText('Dinheiro'),'55,50');
  key('Enter');
  expect(screen.getByText(/Depois de fechado/)).toBeTruthy();
  key('Enter');
  await screen.findByText('Caixa fechado');
  expect(screen.getByText('Diferença registrada')).toBeTruthy();
  expect(document.querySelector('.pdv-receipt')?.textContent).toContain('55,50');
  expect(document.body.textContent).not.toContain('Esperado');
});
it('autoriza o fechamento com a contagem sem consultar a diferença', async () => {
  await drawer();
  vi.mocked(cash.closeCashSession).mockRejectedValueOnce(new PdvError('Gerente','APPROVAL_REQUIRED'))
    .mockResolvedValueOnce({status:'CLOSED',closed_at:now,close_mode:'BLIND'});
  vi.mocked(cash.grantApproval).mockResolvedValueOnce({ok:false,reason:'BAD_CREDENTIALS'})
    .mockResolvedValueOnce({ok:true,approval_token:'private-value',expires_at:now,approver_name:'Ana'});
  click('Fechar caixa');
  click('Cédulas e moedas');
  fireEvent.click(screen.getByLabelText(/Adicionar .*200,00/));
  click('Revisar contagem');
  fireEvent.click(screen.getByRole('button',{name:'Confirmar fechamento'}));
  type(await screen.findByLabelText('Usuário do gerente'), 'ana');
  const pin = screen.getByLabelText('PIN do gerente');
  type(pin,'3192');
  fireEvent.submit(pin.closest('form')!);
  await screen.findByText('Usuário ou PIN incorretos');
  type(pin,'9372');
  fireEvent.submit(pin.closest('form')!);
  await screen.findByText('Caixa fechado');
  expect(vi.mocked(cash.grantApproval).mock.calls[1].slice(1,3)).toEqual(['CLOSE_DIFFERENCE',20000]);
  expect(vi.mocked(cash.closeCashSession).mock.calls[1][3]).toBe('private-value');
  expect(document.body.textContent).not.toContain('Esperado');
});

const pixSale = {...summary,order_id:'order',payment_status:'PENDING' as const,
  payments:[{method:'PIX' as const,amount:10,received:null,change:0}]};
const manual = {id:'receipt',orderId:'order',amount:10,provider:'manual_pix' as const,method:'pix' as const,
  brcode:'teste',manualConfirmation:true,canConfirm:true,checkoutUrl:null,expiresAt:null,status:'awaiting_confirmation'};
it('substitui as parcelas e só emite comprovante após PIX manual confirmado',async()=>{
  vi.mocked(pixApi.provider).mockResolvedValueOnce('manual_pix');
  vi.mocked(pixApi.charge).mockResolvedValueOnce(null).mockResolvedValueOnce(manual).mockResolvedValue({...manual,status:'paid'});
  vi.stubGlobal('confirm',vi.fn().mockReturnValue(true));
  sell.mockResolvedValueOnce(pixSale);
  await checkout();
  type(screen.getByLabelText('Valor a pagar'),'4');
  click('Adicionar outra forma');
  await waitFor(()=>expect((screen.getByText('PIX').closest('button') as HTMLButtonElement).disabled).toBe(false));
  click('PIX');
  key('F5');
  await screen.findByText('Confirmar recebimento');
  expect(sell.mock.calls[0][0].payments).toEqual([{method:'PIX',amount:10}]);
  key('Escape');key('F5');
  expect(screen.queryByText('Venda concluída')).toBeNull();
  click('Confirmar recebimento');
  await screen.findByText('✓ PIX recebido');
  expect(pixApi.confirm).toHaveBeenCalledWith('order');
  await screen.findByText('Venda concluída',{}, {timeout:3000});
  expect(document.querySelector('.pdv-receipt')?.textContent).toContain('PIX · receipt');
});
it('retoma o PIX e permite cancelar sem emitir recibo',async()=>{
  vi.mocked(pixApi.resume).mockResolvedValueOnce({sale:pixSale,reviews:'#42'});
  vi.mocked(pixApi.charge).mockResolvedValue(manual);
  await mount();
  await screen.findByText('Cancelar PIX');
  click('Cancelar PIX');
  await waitFor(()=>expect(pixApi.cancel).toHaveBeenCalled());
  expect(sell).not.toHaveBeenCalled();
  expect(document.querySelector('.pdv-receipt')).toBeNull();
});
it('expiração cancela a venda antes de oferecer outro QR', async()=>{
  vi.mocked(pixApi.resume).mockResolvedValueOnce({sale:pixSale,reviews:null});
  vi.mocked(pixApi.charge).mockResolvedValue({...manual,expiresAt:new Date(0).toISOString()});
  await mount();
  await screen.findByText('Gerar novo PIX');
  expect(pixApi.cancel).toHaveBeenCalledWith('device','order','Expirado');
  expect(screen.queryByText('Venda concluída')).toBeNull();
});
it('pede documento apenas no PagBank e impede envio inválido',async()=>{
  vi.mocked(pixApi.provider).mockResolvedValueOnce('pagbank');
  await checkout();
  await waitFor(()=>expect((screen.getByText('PIX').closest('button') as HTMLButtonElement).disabled).toBe(false));
  click('PIX');
  type(screen.getByLabelText('CPF/CNPJ do cliente'),'1234');
  key('F5');
  expect(sell).not.toHaveBeenCalled();
  expect(screen.getByText(/CNPJ válido/)).toBeTruthy();
});

it('prioriza EAN interno e consulta o formato uma vez', async () => {
  vi.mocked(loadCatalog).mockResolvedValueOnce([
    { ...bread, scalePlu: '0123' },
    { ...milk, codes: ['2001230013974'] },
  ]);
  await mount();
  scan('2001230013974');
  expect(document.querySelector('.sale-line')?.textContent).toContain('Leite');
  scan('2001230003500');
  expect(screen.getByText(/0,350 kg/, { selector: '.sale-line small' })).toBeTruthy();
  scan('2001230003501');
  expect(screen.getByText(/dígito verificador/)).toBeTruthy();
  expect(scaleApi.device).toHaveBeenCalledTimes(1);
});
it('recalcula o peso pelo preço vigente', async () => {
  vi.mocked(scaleApi.device).mockResolvedValueOnce({
    enabled: true,
    prefix: '2',
    pluDigits: 5,
    valueDigits: 6,
    valueKind: 'PRICE',
  });
  vi.mocked(loadCatalog).mockResolvedValueOnce([{ ...bread, scalePlu: '0123', priceCents: 20000 }]);
  await mount();
  scan('2001230013974');
  expect(screen.getByText(/Valor recalculado.*14,00.*13,97/)).toBeTruthy();
});
it('converte gramas e cancela sem adicionar', async () => {
  await mount();
  scan('789');
  click('g');
  for (const digit of '350') fireEvent.click(screen.getByRole('button', { name: digit }));
  expect(screen.getByRole('dialog').textContent).toContain('0,350 kg');
  key('Escape');
  expect(document.querySelector('.sale-line')).toBeNull();
});

it('recusa PLU ausente ou ambíguo', async () => {
  vi.mocked(loadCatalog).mockResolvedValueOnce([
    { ...bread, scalePlu: '0123' },
    { ...milk, scalePlu: '00123' },
  ]);
  await mount();
  scan('2001230003500');
  expect(screen.getByText(/Código de balança duplicado/)).toBeTruthy();
  scan('2201230003504');
  expect(screen.getByText(/Nenhum produto com o código de balança 20123/)).toBeTruthy();
  expect(document.querySelector('.sale-line')).toBeNull();
});

it('orienta sobre navegadores sem porta serial', async () => {
  await mount();
  click('Balança');
  expect(screen.getByText(/Chrome ou Edge/)).toBeTruthy();
  key('Escape');
  expect(screen.queryByRole('dialog')).toBeNull();
});

it('configura, testa, bloqueia Enter instável e confirma peso da porta', async () => {
  let controller!: ReadableStreamDefaultController<Uint8Array>;
  const port = {
    getInfo: () => ({ usbVendorId: 1, usbProductId: 2 }),
    open: async () => {},
    close: async () => {},
    readable: new ReadableStream<Uint8Array>({start(c){controller=c;}}),
    writable: new WritableStream<Uint8Array>(),
  };
  const serial = Object.assign(new EventTarget(), {getPorts: async()=>[], requestPort: async()=>port});
  Object.defineProperty(navigator,'serial',{value:serial, configurable:true});
  try {
    await mount();
    click('Balança');
    click('Usar balança neste aparelho');
    fireEvent.click(screen.getByText('Salvar', {selector: '.scale-panel button'}));
    click('Conectar balança');
    await screen.findByText(/Balança conectada/,{selector:'p'});
    click('Testar');
    expect(screen.getByText('Estabilizando…')).toBeTruthy();
    controller.enqueue(new TextEncoder().encode('\x02OL\x03'.repeat(51)));
    await screen.findByText(/0 válidos · 51 inválidos/);
    const rows = screen.getByRole('dialog').querySelector('pre')!.textContent!;
    expect(rows.split('\n')).toHaveLength(50);
    expect(rows).toContain('Sobrecarga');
    expect(rows).toContain('02 4F 4C 03');
    click('Fechar');
    scan('P1');
    key('Enter');
    expect(screen.getByRole('dialog')).toBeTruthy();
    controller.enqueue(new TextEncoder().encode('\x0200350\x03'.repeat(3)));
    await screen.findByText('Estável');
    key('Enter');
    await screen.findByText(/0,350 kg/,{selector:'.sale-line small'});
    scan('P1');
    click('Digitar peso');
    expect(screen.getByRole('dialog').querySelector('input')).toBeTruthy();
    key('Escape');
  } finally {
    Reflect.deleteProperty(navigator,'serial');
    localStorage.removeItem('dc:pdv:scale:d');
  }
});

it('keeps desktop shortcuts and exposes every F button on tablet', async () => {
  await mount();
  expect(screen.getByTestId('pdv-ready').dataset.pdvLayout).toBe('desktop');
  expect(screen.queryByLabelText('Câmera')).toBeNull();
  act(() => viewport(1024));
  expect(screen.getByTestId('pdv-ready').dataset.pdvLayout).toBe('tablet');
  for (let i = 1; i <= 11; i++) expect(screen.getByText('F' + i).closest('button')).toBeTruthy();
  click('Balança');
  expect(screen.getByText(/Chrome ou Edge do computador/)).toBeTruthy();
});
it('preserves phone search and order on back and opens the menu', async () => {
  viewport(360);
  await mount();
  expect(screen.getByTestId('pdv-ready').dataset.pdvLayout).toBe('phone');
  scan('123456');
  type(input(), 'Pão');
  expect(document.querySelector('.phone-total')?.textContent).toContain('1 item');
  click('Ver carrinho');
  expect(document.querySelector('.sale-line')?.textContent).toContain('Leite');
  click('Voltar');
  expect(input().value).toBe('Pão');
  fireEvent.click(screen.getByLabelText('Menu'));
  expect(screen.getByRole('dialog', { name: 'Menu da venda' })).toBeTruthy();
  click('Fechar menu');
  click('Ver carrinho');
  click('Pagar');
  expect(screen.getByRole('dialog', { name: 'Pagamento' })).toBeTruthy();
});
it('submits E18 camera labels and stops tracks when leaving products', async () => {
  viewport(360);
  vi.mocked(loadCatalog).mockResolvedValueOnce([{ ...bread, scalePlu: '0123' }]);
  const stop = vi.fn();
  const stream = new MediaStream();
  Object.assign(stream, { getTracks: () => [{ stop }] });
  const getUserMedia = vi.fn(async () => stream);
  vi.stubGlobal('isSecureContext', true);
  vi.stubGlobal('BarcodeDetector', class {
    static getSupportedFormats = async () => ['ean_13','ean_8','code_128','qr_code'];
    detect = async () => [{ rawValue: '2001230003500' }];
  });
  vi.spyOn(HTMLMediaElement.prototype, 'play').mockResolvedValue();
  vi.stubGlobal('navigator', { mediaDevices: { getUserMedia }, onLine: true });
  await mount();
  expect(getUserMedia).not.toHaveBeenCalled();
  fireEvent.click(screen.getByLabelText('Câmera'));
  await screen.findByText('Código lido');
  click('Ver carrinho');
  expect(stop).toHaveBeenCalledOnce();
  expect(document.querySelector('.sale-line')?.textContent).toContain('0,350 kg');
  vi.restoreAllMocks();
});

import { returnsApi } from '../returns/returns';
import * as cashApi from '../../repositories/pdvCashRepository';
it.each([1366, 1024, 360])('F6 devolve sem perder itens ou chave em %i px', async width => {
  viewport(width);
  const self = width !== 1024;
  const sale = { id: 'order', number: 7, total: 2, operator: 'Lia', created_at: new Date().toISOString() };
  const item = { name: 'Leite', quantity: 1 };
  vi.spyOn(returnsApi, 'find').mockResolvedValue({
    ...sale, self, payments: { CREDIT: 2 },
    items: [{ ...item, id: 'line', net: 2, returned: 0, allowed: true }],
  });
  const create = vi.spyOn(returnsApi, 'create').mockResolvedValue({
    ...sale, refunds: { CREDIT: 2 }, reason: 'Troca', approver: 'Gil',
    items: [{ ...item, amount: 2, restocked: true }],
  });
  await mount();
  if (width === 360) fireEvent.click(screen.getByLabelText('Menu'));
  if (width === 1366) key('F6');
  else click('F6');
  type(screen.getByLabelText('Número do pedido ou cupom'), '7');
  click('Localizar venda');
  fireEvent.click(await screen.findByText('Devolver tudo'));
  fireEvent.click(screen.getByText(/Continuar ·/));
  type(screen.getByLabelText('Motivo'), 'Troca');
  if (self) {
    create.mockRejectedValueOnce(new TypeError('network'));
    click('Confirmar devolução');
    await screen.findByText(/Sem conexão com o servidor/);
    click('Confirmar devolução');
    expect(create.mock.calls[1][5]).toEqual(create.mock.calls[0][5]);
  } else {
    const grant = vi.spyOn(cashApi, 'grantApproval')
      .mockResolvedValueOnce({ok:false,reason:'DENIED'})
      .mockResolvedValueOnce({ok:true,approval_token:'test',approver_name:'Gil',expires_at:new Date().toISOString()});
    click('Solicitar autorização');
    type(screen.getByLabelText('Usuário do gerente'), 'gil');
    type(screen.getByLabelText('PIN do gerente'), '1234');
    click('Autorizar e confirmar');
    await screen.findByText(/não pode autorizar/);
    expect(create).not.toHaveBeenCalled();
    type(screen.getByLabelText('PIN do gerente'), '1234');
    click('Autorizar e confirmar');
    await waitFor(() => expect(grant).toHaveBeenCalledTimes(2));
  }
  await screen.findByText('Imprimir', {selector: '.return-dialog button'});
  expect(document.querySelector('.pdv-receipt')?.textContent).toContain('Estorno manual');
  expect(create.mock.calls.at(-1)?.[2]).toEqual([{ id:'line', quantity:1, damaged:false }]);
  vi.restoreAllMocks();
});

it('F6 preserva o carrinho e permite voltar dos passos sem perder quantidades', async () => {
  await mount();
  scan('123456');
  key('F6');
  expect(screen.getByText(/Conclua ou descarte a venda antes de devolver/)).toBeTruthy();
  expect(document.querySelector('.sale-line')?.textContent).toContain('Leite');
  expect(screen.queryByLabelText('Número do pedido ou cupom')).toBeNull();
  cleanup();
  await mount();
  const find = vi.spyOn(returnsApi, 'find').mockResolvedValue({
    id: 'order', number: 8, total: 2, operator: 'Lia', created_at: new Date().toISOString(),
    self: false, payments: { CASH: 2 },
    items: [{ name: 'Pão', quantity: 1, id: 'line', net: 2, returned: 0, allowed: true }],
  });
  key('F6');
  type(screen.getByLabelText('Número do pedido ou cupom'), '8');
  click('Localizar venda');
  type(await screen.findByLabelText('A devolver Pão'), '0,125');
  fireEvent.click(screen.getByText(/Continuar ·/));
  type(screen.getByLabelText('Motivo'), 'Defeito');
  click('Solicitar autorização');
  const cancel = () => fireEvent(screen.getByRole('dialog', {name:'Devolução'}), new Event('cancel', {cancelable:true}));
  cancel();
  expect((screen.getByLabelText('Motivo') as HTMLSelectElement).value).toBe('Defeito');
  cancel();
  expect((screen.getByLabelText('A devolver Pão') as HTMLInputElement).value).toBe('0,125');
  find.mockRestore();
});

it.each(Object.entries(models))('%s alterna F9 e recebe leitura completa do protetor', async (_, design) => {
  const delivery = React.createRef<Delivery>();
  const setCart = vi.fn();
  const { container } = render(<SaleScreen design={design} delivery={delivery}
    ctx={{ tenantId: 't', storeName: 'Loja', logoUrl: null, deviceName: 'Balcão' }}
    operator={operator} session={{ register: { id: 'c', name: 'Principal', number: 1 } }}
    cart={emptyCart} setCart={setCart} online onLogout={vi.fn()} />);
  await waitFor(() => expect(screen.queryByLabelText('Carregando produtos')).toBeNull());
  const grid = () => !!container.querySelector('.sale-grid');
  const before = grid();
  key('F9');
  expect(grid()).toBe(!before);
  const buffer = keyBuffer((...args) => delivery.current!(...args));
  act(() => buffer.push(new KeyboardEvent('keydown', { key: 'F9' })));
  expect(grid()).toBe(before);
  act(() => {
    for (const k of [...'123456', 'Enter']) buffer.push(new KeyboardEvent('keydown', { key: k }));
  });
  expect(setCart.mock.calls.at(-1)?.[0].lines[0].product.id).toBe('m');
  buffer.dispose();
});

it('abre o início em Solo e leva uma sugestão até o carrinho sem criar produto', async () => {
  viewport(390);
  render(<PdvShell api={{ ...api, currentOperator: async () => null, soloOwner: async () => operator }} />);
  await screen.findByText('Resumo do Dia');
  expect(screen.queryByText('Quem vai operar?')).toBeNull();
  expect(screen.getByRole('navigation').querySelector('[aria-current]')?.textContent).toContain('PDV');
  fireEvent.click(screen.getByLabelText('Perfil do operador'));
  expect(screen.getByText('Bloquear')).toBeTruthy();
  expect(screen.getByLabelText('Atualizar catálogo')).toBeTruthy();
  click('Fechar menu');
  click('Nova Venda (PDV)');
  expect(screen.getByPlaceholderText('Buscar produto ou código')).toBeTruthy();
  click('Produto Rápido');
  click('Bala');
  click('+');
  click('+ Adicionar à venda');
  await screen.findByText('Ver carrinho');
  click('Ver carrinho');
  expect(document.querySelector('.sale-line')?.textContent).toContain('Bala');
  expect(document.querySelector('.phone-total')?.textContent).toMatch(/1,00/);
});

it('mantém a entrada de operador em Equipe', async () => {
  render(<PdvShell api={{ ...api, currentOperator: async () => null, soloOwner: async () => null }} />);
  await screen.findByText('Quem vai operar?');
  expect(screen.getByText('Criar operador').getAttribute('href')).toContain('est-team');
});
