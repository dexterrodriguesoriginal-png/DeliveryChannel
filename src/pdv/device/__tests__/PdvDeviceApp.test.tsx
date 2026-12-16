// @vitest-environment happy-dom
import React from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { PdvDeviceApp } from '../PdvDeviceApp';
import { normalizePairingInput, type PdvDeviceApi } from '../pdvDeviceApi';
import { PdvError } from '../../pdvErrors';

const TOKEN = 'a'.repeat(64);
const ctx = { deviceId: 'd1', kind: 'POS' as const, deviceName: 'Balcão', tenantId: 't1', storeName: 'Adega do Zé', slug: 'adegaze', logoUrl: null, register: { id: 'r1', number: 1, name: 'Balcão' } };
const session = { id: 's1', status: 'OPEN' as const, register: { id: 'r1', number: 1, name: 'Balcão' }, operatorName: 'Bia', openingFloat: 150.5, openedAt: '2026-12-08T08:15:00-03:00', movements: 1 };
let api: { [K in keyof PdvDeviceApi]: ReturnType<typeof vi.fn> };

beforeEach(() => {
  vi.stubGlobal('fetch', vi.fn().mockResolvedValue({ json: async () => ({}) }));
  api = {
    loadPaired: vi.fn().mockReturnValue({ token: TOKEN, deviceId: 'd1', tenantId: 't1', slug: 'adegaze', storeName: 'Adega do Zé', kind: 'POS' }),
    forget: vi.fn(), redeem: vi.fn(), context: vi.fn().mockResolvedValue(ctx),
    username: vi.fn().mockResolvedValue('bia'),
    verifyPin: vi.fn().mockResolvedValue({ ok: true, user_id: 'u1' }),
    canSell: vi.fn().mockResolvedValue(true),
    currentOperator: vi.fn().mockResolvedValue({ userId: 'u1', name: 'Bia Souza' }),
    login: vi.fn().mockResolvedValue({ userId: 'u1', name: 'Bia Souza' }), logout: vi.fn().mockResolvedValue(undefined),
    mySession: vi.fn().mockResolvedValue({ session: null, canOpen: true, registerBusyBy: null, registers: null }),
    openSession: vi.fn().mockResolvedValue(session),
  };
});
afterEach(() => { cleanup(); vi.unstubAllGlobals(); });
const mount = () => render(<PdvDeviceApp api={api as unknown as PdvDeviceApi} />);

describe('PdvDeviceApp (/pdv)', () => {
  it('sem pareamento: pede o código, normaliza e pareia', async () => {
    api.loadPaired.mockReturnValueOnce(null);
    api.redeem.mockResolvedValue({});
    api.currentOperator.mockResolvedValueOnce(null);
    mount();
    const input = await screen.findByLabelText('Código de pareamento') as HTMLInputElement;
    const btn = screen.getByRole('button', { name: /Conectar/ }) as HTMLButtonElement;
    expect(btn.disabled).toBe(true);
    fireEvent.change(input, { target: { value: 'abcd-efgh' } });
    expect(input.value).toBe('ABCD-EFGH');
    fireEvent.click(btn);
    await waitFor(() => expect(api.redeem).toHaveBeenCalledWith('ABCDEFGH'));
    expect(await screen.findByLabelText('Usuário')).toBeTruthy();
  });

  it('código inválido mostra a frase do banco', async () => {
    api.loadPaired.mockReturnValue(null);
    api.redeem.mockRejectedValue(new PdvError('Código inválido ou expirado. Gere um novo no painel.', 'PAIRING_CODE_INVALID'));
    mount();
    fireEvent.change(await screen.findByLabelText('Código de pareamento'), { target: { value: 'ZZZZZZZZ' } });
    fireEvent.click(screen.getByRole('button', { name: /Conectar/ }));
    expect((await screen.findByRole('alert')).textContent).toBe('Código inválido ou expirado. Gere um novo no painel.');
  });

  it('aparelho revogado volta para o pareamento com aviso e esquece o token', async () => {
    api.context.mockRejectedValueOnce({ message: 'DEVICE_NOT_PAIRED: aparelho não pareado ou desconectado pela loja.', code: '42501' });
    mount();
    expect((await screen.findByRole('status')).textContent).toMatch(/desconectado pela loja/);
    expect(api.forget).toHaveBeenCalled();
  });

  it('login do operador usa o slug da loja do aparelho', async () => {
    api.currentOperator.mockResolvedValueOnce(null);
    mount();
    fireEvent.change(await screen.findByLabelText('Usuário'), { target: { value: ' Bia ' } });
    fireEvent.change(screen.getByLabelText('Senha'), { target: { value: 'segredo123' } });
    fireEvent.click(screen.getByRole('button', { name: 'Entrar' }));
    await waitFor(() => expect(api.login).toHaveBeenCalledWith('adegaze', 'bia', 'segredo123'));
    expect(await screen.findByLabelText('Fundo de troco')).toBeTruthy();
  });

  async function resume() {
    mount();
    fireEvent.change(await screen.findByLabelText('PIN'), { target: { value: '4827' } });
    fireEvent.click(screen.getByText('Desbloquear'));
  }

  it('abre o caixa com o fundo de troco e mostra o caixa aberto', async () => {
    await resume();
    const input = await screen.findByLabelText('Fundo de troco');
    expect(screen.getByText(/Olá, Bia!/)).toBeTruthy();
    fireEvent.change(input, { target: { value: '150,5' } });
    fireEvent.click(screen.getByRole('button', { name: /Abrir caixa com R\$\s?150,50/ }));
    await waitFor(() => expect(api.openSession).toHaveBeenCalledWith(TOKEN, 150.5, null));
    expect(await screen.findByTestId('pdv-ready')).toBeTruthy();
    expect(screen.getByText('Caixa 1 aberto')).toBeTruthy();
  });

  it('duplicidade: mostra a recusa do banco', async () => {
    api.openSession.mockRejectedValue({ message: 'CASH_SESSION_ALREADY_OPEN: você já tem o caixa 2 (Fundos) aberto. Feche-o antes de abrir outro.' });
    await resume();
    fireEvent.click(await screen.findByRole('button', { name: 'Sem fundo' }));
    fireEvent.click(screen.getByRole('button', { name: /Abrir caixa/ }));
    expect((await screen.findByRole('alert')).textContent).toMatch(/já tem o caixa 2/);
  });

  it('caixa ocupado por outra pessoa bloqueia a abertura', async () => {
    api.mySession.mockResolvedValue({ session: null, canOpen: true, registerBusyBy: 'Caio', registers: null });
    await resume();
    expect((await screen.findByRole('alert')).textContent).toMatch(/já está aberto por Caio/);
    expect((screen.getByRole('button', { name: /Abrir caixa/ }) as HTMLButtonElement).disabled).toBe(true);
  });

  it('aparelho sem caixa fixo: escolhe um caixa livre', async () => {
    api.context.mockResolvedValue({ ...ctx, register: null });
    api.mySession.mockResolvedValue({ session: null, canOpen: true, registerBusyBy: null, registers: [{ id: 'r1', number: 1, name: 'Balcão', busy: true }, { id: 'r2', number: 2, name: 'Fundos', busy: false }] });
    await resume();
    const r1 = await screen.findByRole('button', { name: /Caixa 1/ }) as HTMLButtonElement;
    expect(r1.disabled).toBe(true);
    expect(screen.getByRole('button', { name: /Caixa 2/ }).getAttribute('aria-pressed')).toBe('true');
    fireEvent.change(screen.getByLabelText('Fundo de troco'), { target: { value: '20' } });
    fireEvent.click(screen.getByRole('button', { name: /Abrir caixa/ }));
    await waitFor(() => expect(api.openSession).toHaveBeenCalledWith(TOKEN, 20, 'r2'));
  });

  it('sessão já aberta: retoma o caixa após desbloquear; sair não fecha o caixa', async () => {
    api.mySession.mockResolvedValue({ session, canOpen: true, registerBusyBy: null, registers: null });
    await resume();
    expect(await screen.findByTestId('pdv-ready')).toBeTruthy();
    api.currentOperator.mockResolvedValue(null);
    fireEvent.click(screen.getByRole('button', { name: /Sair/ }));
    fireEvent.click(screen.getByText("Deixar aberto e sair"));
    await waitFor(() => expect(api.logout).toHaveBeenCalled());
    expect(api.openSession).not.toHaveBeenCalled();
    expect(await screen.findByLabelText('Usuário')).toBeTruthy();
  });

  it('sem permissão de abrir caixa avisa', async () => {
    api.mySession.mockResolvedValue({ session: null, canOpen: false, registerBusyBy: null, registers: null });
    await resume();
    expect((await screen.findByRole('alert')).textContent).toMatch(/não tem permissão/);
  });

  it('normaliza o código', () => {
    expect(normalizePairingInput(' ab-cd efgh ij')).toBe('ABCDEFGH');
  });
});

it.each([
  [{ ok: false, reason: 'INVALID' }, /PIN incorreto/],
  [{ ok: false, reason: 'LOCKED' }, /PIN bloqueado/],
  [{ ok: false, reason: 'RATE_LIMITED' }, /Muitas tentativas/],
  [{ ok: true, user_id: 'outro' }, /PIN incorreto/],
] as const)('recusa %j e permite senha do próprio usuário', async (result, message) => {
  api.verifyPin.mockResolvedValue(result);
  mount();
  fireEvent.change(await screen.findByLabelText('PIN'), { target: { value: '4827' } });
  fireEvent.click(screen.getByText('Desbloquear'));
  expect((await screen.findByRole('alert')).textContent).toMatch(message);
  expect(api.mySession).not.toHaveBeenCalled();
  fireEvent.click(screen.getByText(/Sem PIN/));
  fireEvent.change(screen.getByLabelText('Senha'), { target: { value: 'teste' } });
  fireEvent.click(screen.getByText('Desbloquear'));
  expect(await screen.findByLabelText('Fundo de troco')).toBeTruthy();
  expect(api.login).toHaveBeenCalledWith('adegaze', 'bia', 'teste');
  fireEvent.click(screen.getByText('Bloquear'));
  expect(screen.getByLabelText('PIN')).toBeTruthy();
});

it('nega acesso antes de consultar o caixa', async () => {
  api.canSell.mockResolvedValue(false);
  mount();
  expect(await screen.findByText('Sem permissão para vender')).toBeTruthy();
  expect(api.mySession).not.toHaveBeenCalled();
});

it('distingue interruptor desligado de revogação', async () => {
  api.context.mockRejectedValue(new PdvError('Desativado', 'PDV_V2_DISABLED'));
  mount();
  expect(await screen.findByText('Aparelho pareado. O PDV novo ainda não foi ativado nesta loja.')).toBeTruthy();
  expect(screen.getByRole('button', {name: 'Tentar de novo'})).toBeTruthy();
  expect(api.forget).not.toHaveBeenCalled();
});
