// @vitest-environment happy-dom
import React from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { PdvRegistersPanel } from '../PdvRegistersPanel';
import { seenLabel, mmss, secondsLeft } from '../pdvUi';
import { PdvError, parseBRL, toPdvError } from '../../../../pdv/pdvErrors';
import type { PdvDevice, PdvRegister, PdvRegistersRepository } from '../../../../repositories/pdvRegistersRepository';

const NOW = new Date('2026-12-08T12:00:00-03:00');
const reg = (o: Partial<PdvRegister>): PdvRegister => ({ id: 'r1', number: 1, name: 'Caixa 1', active: true, scaleEnabled: false, scaleProtocol: 'NONE', scaleBaud: 9600, customerDisplayEnabled: false, devices: 0, createdAt: null, ...o });
const dev = (o: Partial<PdvDevice>): PdvDevice => ({ id: 'd1', kind: 'POS', name: 'Balcão', registerId: 'r1', registerName: 'Caixa 1', registerNumber: 1, createdAt: null, lastSeenAt: '2026-12-08T11:59:00-03:00', revokedAt: null, ...o });
let repo: { [K in keyof PdvRegistersRepository]: ReturnType<typeof vi.fn> };
const notify = vi.fn();

beforeEach(() => {
  notify.mockReset();
  repo = {
    listRegisters: vi.fn().mockResolvedValue([reg({ devices: 1 }), reg({ id: 'r2', number: 2, name: 'Caixa 2', scaleEnabled: true, scaleProtocol: 'TOLEDO_PRT', customerDisplayEnabled: true }), reg({ id: 'r3', number: 3, name: 'Fundos', active: false })]),
    listDevices: vi.fn().mockResolvedValue({ devices: [dev({}), dev({ id: 'd9', name: 'Tablet velho', revokedAt: '2026-12-07T10:00:00-03:00' })], pendingCodes: 1 }),
    listOpenSessions: vi.fn().mockResolvedValue([{ id: 's1', status: 'OPEN', register: { id: 'r1', number: 1, name: 'Caixa 1' }, operatorName: 'Bia', openingFloat: 150.5, openedAt: '2026-12-08T08:15:00-03:00', movements: 1 }]),
    saveRegister: vi.fn().mockResolvedValue('r4'), createPairingCode: vi.fn().mockResolvedValue({ code: 'ABCDEFGH', expiresAt: '2026-12-08T12:10:00-03:00', kind: 'POS' }),
    revokeDevice: vi.fn().mockResolvedValue(undefined), setDeviceRegister: vi.fn().mockResolvedValue(undefined),
  };
});
afterEach(() => { cleanup(); vi.useRealTimers(); });

const mount = (canManage = true) => render(<PdvRegistersPanel tenantId="t1" canManage={canManage} repository={repo as unknown as PdvRegistersRepository} notify={notify} now={() => NOW} pollMs={20} />);

describe('PdvRegistersPanel (E4/E5)', () => {
  it('mostra caixas com quem abriu, balança, tela do cliente e desativado', async () => {
    mount();
    const c1 = await screen.findByTestId('register-1');
    expect(within(c1).getByText(/Aberto por Bia · 08:15/)).toBeTruthy();
    expect(within(c1).getByText(/Fundo R\$\s?150,50/)).toBeTruthy();
    const c2 = screen.getByTestId('register-2');
    expect(within(c2).getByText('Toledo (Prix)')).toBeTruthy();
    expect(within(c2).getByText('Tela do cliente')).toBeTruthy();
    expect(within(c2).getByText('Livre')).toBeTruthy();
    expect(within(screen.getByTestId('register-3')).getByText('Desativado')).toBeTruthy();
    expect(screen.getByText('1 código aguardando')).toBeTruthy();
  });

  it('cria caixa sugerindo o próximo número', async () => {
    mount();
    await screen.findByTestId('register-1');
    fireEvent.click(screen.getByRole('button', { name: /Novo caixa/ }));
    expect((screen.getByLabelText('Número do caixa') as HTMLInputElement).value).toBe('4');
    fireEvent.change(screen.getByLabelText('Nome do caixa'), { target: { value: '  Delivery  ' } });
    fireEvent.click(screen.getByRole('button', { name: 'Criar caixa' }));
    await waitFor(() => expect(repo.saveRegister).toHaveBeenCalledWith(expect.objectContaining({ tenantId: 't1', id: null, number: 4, name: 'Delivery', scaleProtocol: 'NONE' })));
    expect(notify).toHaveBeenCalledWith(expect.objectContaining({ type: 'success', title: 'Caixa criado' }));
  });

  it('mostra o erro do banco no formulário (número repetido)', async () => {
    repo.saveRegister.mockRejectedValueOnce(new PdvError('já existe um caixa com o número 4.', 'REGISTER_NUMBER_TAKEN'));
    mount();
    await screen.findByTestId('register-1');
    fireEvent.click(screen.getByRole('button', { name: /Novo caixa/ }));
    fireEvent.click(screen.getByRole('button', { name: 'Criar caixa' }));
    expect(await screen.findByRole('alert')).toHaveProperty('textContent', 'já existe um caixa com o número 4.');
  });

  it('gera código, mostra contagem e detecta o aparelho novo', async () => {
    mount();
    await screen.findByTestId('register-2');
    fireEvent.click(within(screen.getByTestId('register-2')).getByRole('button', { name: /Conectar aparelho neste caixa/ }));
    fireEvent.change(screen.getByLabelText('Nome do aparelho'), { target: { value: 'PC balcão' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gerar código' }));
    await waitFor(() => expect(repo.createPairingCode).toHaveBeenCalledWith('t1', 'POS', 'r2', 'PC balcão'));
    expect(screen.getByLabelText('Código de pareamento').textContent).toBe('ABCD-EFGH');
    expect(await screen.findByText('10:00')).toBeTruthy();
    repo.listDevices.mockResolvedValue({ devices: [dev({}), dev({ id: 'dNEW', name: 'PC balcão', registerId: 'r2', registerName: 'Caixa 2' })], pendingCodes: 0 });
    expect(await screen.findByTestId('pair-success')).toBeTruthy();
    expect(screen.getByText('PC balcão está pronto')).toBeTruthy();
  });

  it('tela do cliente sempre fica ligada a um caixa ativo', async () => {
    mount();
    await screen.findByTestId('register-1');
    fireEvent.click(screen.getByRole('button', { name: /Conectar aparelho$/ }));
    fireEvent.click(screen.getByRole('radio', { name: /Tela do cliente/ }));
    const select = screen.getByLabelText('Caixa do aparelho') as HTMLSelectElement;
    expect(Array.from(select.options).map(o => o.value)).toEqual(['r1', 'r2']);
    expect((screen.getByRole('button', { name: 'Gerar código' }) as HTMLButtonElement).disabled).toBe(false);
  });

  it('desconecta aparelho com confirmação e lista os desconectados', async () => {
    mount();
    const row = await screen.findByTestId('device-d1');
    expect(within(row).getByText(/visto agora/)).toBeTruthy();
    fireEvent.click(within(row).getByRole('button', { name: /Desconectar/ }));
    fireEvent.click(screen.getAllByRole('button', { name: /Desconectar/ }).at(-1)!);
    expect(screen.getByText('Desconectar aparelho?')).toBeTruthy();
    await waitFor(() => expect(repo.revokeDevice).toHaveBeenCalledWith('d1'));
    fireEvent.click(screen.getByRole('button', { name: /Ver desconectados \(1\)/ }));
    expect(screen.getByText('Tablet velho')).toBeTruthy();
  });

  it('troca o caixa do aparelho', async () => {
    mount();
    const row = await screen.findByTestId('device-d1');
    fireEvent.change(within(row).getByLabelText(/Caixa do aparelho/), { target: { value: 'r2' } });
    await waitFor(() => expect(repo.setDeviceRegister).toHaveBeenCalledWith('d1', 'r2'));
  });

  it('sem permissão: só leitura', async () => {
    mount(false);
    await screen.findByTestId('register-1');
    expect(screen.queryByRole('button', { name: /Novo caixa/ })).toBeNull();
    expect(screen.queryByRole('button', { name: /Desconectar/ })).toBeNull();
  });

  it('erro ao carregar mostra mensagem amigável e tenta de novo', async () => {
    repo.listRegisters.mockRejectedValueOnce({ message: 'PDV_V2_DISABLED: o PDV novo não está ligado nesta loja.', code: '55000' });
    mount();
    expect((await screen.findByRole('alert')).textContent).toContain('o PDV novo não está ligado nesta loja.');
    fireEvent.click(screen.getByRole('button', { name: /Tentar de novo/ }));
    expect(await screen.findByTestId('register-1')).toBeTruthy();
  });
});

describe('utilitários do PDV', () => {
  it('toPdvError separa código e frase; desconhecido vira genérico', () => {
    expect(toPdvError({ message: 'REGISTER_BUSY: este caixa já está aberto por Bia.' })).toMatchObject({ code: 'REGISTER_BUSY', message: 'este caixa já está aberto por Bia.' });
    expect(toPdvError({ message: 'duplicate key value violates unique constraint "x"', code: '23505' }).message).not.toContain('duplicate');
    expect(toPdvError({ ok: false, code: 'RATE_LIMITED', message: 'Muitas tentativas.' })).toMatchObject({ code: 'RATE_LIMITED' });
    expect(toPdvError({ code: 'PGRST202', message: 'Could not find the function' }).code).toBe('UNAVAILABLE');
  });
  it('parseBRL aceita vírgula, ponto e R$', () => {
    expect(parseBRL('150,5')).toBe(150.5); expect(parseBRL('R$ 1.234,56')).toBe(1234.56); expect(parseBRL('99.90')).toBe(99.9);
    expect(parseBRL('')).toBeNull(); expect(parseBRL('-3')).toBeNull(); expect(parseBRL('1,234')).toBeNull(); expect(parseBRL('abc')).toBeNull();
  });
  it('rótulos de tempo', () => {
    expect(seenLabel(null, NOW)).toBe('nunca');
    expect(seenLabel('2026-12-08T11:30:00-03:00', NOW)).toBe('há 30 min');
    expect(seenLabel('2026-12-07T11:00:00-03:00', NOW)).toBe('ontem');
    expect(mmss(secondsLeft('2026-12-08T12:01:05-03:00', NOW))).toBe('1:05');
  });
});
