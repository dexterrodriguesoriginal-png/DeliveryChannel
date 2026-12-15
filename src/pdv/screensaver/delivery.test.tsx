// @vitest-environment happy-dom
import React from 'react';
import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import { PdvShell } from '../shell/PdvShell';
import type { PdvDeviceApi } from '../device/pdvDeviceApi';
import { loadCatalog, type Product } from '../sale/pdvCatalogApi';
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
  categoryColor: null,
  categoryImage: null,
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
beforeEach(() => {
  vi.clearAllMocks();
  vi.stubGlobal('fetch', vi.fn().mockResolvedValue({ json: async () => ({}) }));
  vi.mocked(loadCatalog).mockResolvedValue([bread, milk]);
});
afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
  vi.useRealTimers();
});
vi.mock('../sale/pdvCatalogApi', () => ({ loadCatalog: vi.fn(), previewCoupon: vi.fn() }));
vi.mock('../design/pdvDesignApi', () => ({ getPublishedDesign: vi.fn() }));
vi.mock('./pdvScreensaverApi', () => ({ getScreensaver: vi.fn() }));
const overlay = () => screen.queryByLabelText('Protetor de tela');
const advance = (ms = 30000) =>
  act(() => {
    vi.advanceTimersByTime(ms);
  });
async function start() {
  vi.useFakeTimers({ toFake: ['Date', 'setInterval', 'clearInterval', 'setTimeout', 'clearTimeout'] });
  await act(async () => {
    render(<PdvShell api={api} />);
  });
  type(screen.getByLabelText('PIN'), '1234');
  await act(async () => {
    click('Desbloquear');
  });
  advance();
  expect(overlay()).toBeTruthy();
}
it('entrega a leitura com Enter e bloqueia protetor com itens', async () => {
  await start();
  for (const char of '3*123456') {
    key(char);
    advance(20);
  }
  key('Enter');
  expect(screen.getByText(/3 un/, { selector: ".sale-line small" })).toBeTruthy();
  advance();
  expect(overlay()).toBeNull();
});
it('engole toque, tolera tremor e executa apenas F2 e F9', async () => {
  await start();
  const button = screen.getByText('Ver produtos');
  fireEvent.pointerDown(button);
  fireEvent.click(button);
  expect(overlay()).toBeNull();
  expect(screen.queryByText('Voltar')).toBeNull();
  advance();
  fireEvent.mouseMove(window, { clientX: 10 });
  fireEvent.mouseMove(window, { clientX: 17 });
  expect(overlay()).toBeTruthy();
  fireEvent.mouseMove(window, { clientX: 18 });
  expect(overlay()).toBeNull();
  advance();
  key('F9');
  expect(screen.getByText('Voltar')).toBeTruthy();
  advance();
  key('F2');
  advance(4900);
  expect(overlay()).toBeNull();
  advance(100);
  expect(overlay()).toBeTruthy();
  key('F7');
  expect(input().value).toBe('');
  expect(screen.queryByRole('dialog')).toBeNull();
  advance();
  key('x');
  advance(60);
  expect(input().value).toBe('x');
  fireEvent.change(input(), { target: { value: 'xy' } });
  expect(input().value).toBe('xy');
});
