// @vitest-environment happy-dom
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
  await screen.findByLabelText('Referência + Enter');
  await waitFor(() => expect(screen.queryByLabelText('Carregando produtos')).toBeNull());
}
async function mount() {
  render(<PdvShell api={api} />);
  await unlock();
}
beforeEach(() => {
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
