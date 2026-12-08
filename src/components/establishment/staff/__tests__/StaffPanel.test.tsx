// @vitest-environment happy-dom
import React from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { StaffPanel } from '../StaffPanel';
import { lastAccessLabel, staffInitials, formatStaffPhone } from '../staffUi';
import type { StaffMember, StaffRepository } from '../../../../repositories/staffRepository';

const NOW = new Date('2026-12-08T12:00:00-03:00');
const m = (over: Partial<StaffMember>): StaffMember => ({
  userId: over.username ?? 'u', username: 'u', name: 'Fulano', role: 'CASHIER', phone: null, avatarUrl: null, shiftLabel: null,
  source: 'STAFF', active: true, hasPin: false, lastLoginAt: null, createdAt: null, ...over,
});
const people = [
  m({ userId: 'ana', username: 'ana', name: 'Ana Souza', role: 'CASHIER', hasPin: true, shiftLabel: 'Manhã', lastLoginAt: '2026-12-08T11:50:00-03:00', phone: '11988887777' }),
  m({ userId: 'bruno', username: 'bruno', name: 'Bruno Lima', role: 'MANAGER', hasPin: true }),
  m({ userId: 'caio', username: 'caio', name: 'Caio Garçom', role: 'WAITER', source: 'WAITER' }),
  m({ userId: 'duda', username: 'duda', name: 'Duda Alves', role: 'CASHIER', active: false }),
];
let repo: { [K in keyof StaffRepository]: ReturnType<typeof vi.fn> };
const notify = vi.fn();

beforeEach(() => {
  notify.mockReset();
  repo = {
    list: vi.fn().mockResolvedValue(people), create: vi.fn().mockResolvedValue({ userId: 'n' }), update: vi.fn().mockResolvedValue(undefined),
    resetPassword: vi.fn().mockResolvedValue(undefined), setActive: vi.fn().mockResolvedValue(undefined),
    setPin: vi.fn().mockResolvedValue(undefined), clearPin: vi.fn().mockResolvedValue(undefined),
  };
});
afterEach(cleanup);
const renderPanel = (props: Partial<React.ComponentProps<typeof StaffPanel>> = {}) =>
  render(<StaffPanel tenantId="t1" canManage isOwner repository={repo as unknown as StaffRepository} notify={notify} now={NOW} {...props} />);

describe('StaffPanel', () => {
  it('some quando a migration não está aplicada', async () => {
    repo.list.mockResolvedValue(null);
    const { container } = renderPanel();
    await waitFor(() => expect(container.innerHTML).toBe(''));
  });

  it('mostra cartões com função, turno, PIN, último acesso e números do topo', async () => {
    renderPanel();
    const ana = await screen.findByTestId('staff-card-ana');
    expect(within(ana).getByText('Caixa')).toBeTruthy();
    expect(within(ana).getByText('Manhã')).toBeTruthy();
    expect(within(ana).getByText('PIN ativo')).toBeTruthy();
    expect(within(ana).getByText('Há 10 min')).toBeTruthy();
    expect(within(ana).getByText('(11) 98888-7777')).toBeTruthy();
    expect(within(screen.getByTestId('staff-card-duda')).getByText('Suspenso')).toBeTruthy();
    expect(within(screen.getByTestId('staff-card-caio')).getByText('Gerenciado na ferramenta Garçom')).toBeTruthy();
    expect(screen.queryByLabelText('Ações de Caio Garçom')).toBeNull();
  });

  it('filtra por função e por busca', async () => {
    renderPanel();
    await screen.findByTestId('staff-card-ana');
    fireEvent.click(screen.getByRole('button', { name: /Suspensos/ }));
    expect(screen.queryByTestId('staff-card-ana')).toBeNull();
    expect(screen.getByTestId('staff-card-duda')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: /Todos/ }));
    fireEvent.change(screen.getByPlaceholderText(/Buscar/), { target: { value: 'bru' } });
    expect(screen.getByTestId('staff-card-bruno')).toBeTruthy();
    expect(screen.queryByTestId('staff-card-ana')).toBeNull();
  });

  it('cadastra funcionário validando os campos', async () => {
    renderPanel();
    await screen.findByTestId('staff-card-ana');
    fireEvent.click(screen.getByTestId('staff-add'));
    fireEvent.click(screen.getByRole('button', { name: 'Cadastrar' }));
    expect(await screen.findByText('Informe o nome.')).toBeTruthy();
    expect(repo.create).not.toHaveBeenCalled();
    fireEvent.change(screen.getByLabelText('Nome'), { target: { value: 'Eva Reis' } });
    fireEvent.change(screen.getByLabelText('Usuário'), { target: { value: 'Eva' } });
    fireEvent.change(screen.getByLabelText('Senha'), { target: { value: 'segredo123' } });
    fireEvent.click(screen.getByLabelText(/Gerente/));
    fireEvent.change(screen.getByLabelText('Turno (opcional)'), { target: { value: 'Noite' } });
    fireEvent.click(screen.getByRole('button', { name: 'Cadastrar' }));
    await waitFor(() => expect(repo.create).toHaveBeenCalledWith({ tenantId: 't1', name: 'Eva Reis', username: 'eva', password: 'segredo123', role: 'MANAGER', phone: '', shiftLabel: 'Noite' }));
    await waitFor(() => expect(notify).toHaveBeenCalledWith(expect.objectContaining({ type: 'success', title: 'Funcionário cadastrado' })));
    expect(repo.list).toHaveBeenCalledTimes(2);
  });

  it('mostra o erro do servidor dentro do formulário', async () => {
    repo.create.mockRejectedValue(new Error('O usuário "eva" já faz parte da equipe.'));
    renderPanel();
    await screen.findByTestId('staff-card-ana');
    fireEvent.click(screen.getByTestId('staff-add'));
    fireEvent.change(screen.getByLabelText('Nome'), { target: { value: 'Eva' } });
    fireEvent.change(screen.getByLabelText('Usuário'), { target: { value: 'eva' } });
    fireEvent.change(screen.getByLabelText('Senha'), { target: { value: 'segredo123' } });
    fireEvent.click(screen.getByRole('button', { name: 'Cadastrar' }));
    expect((await screen.findByRole('alert')).textContent).toContain('já faz parte');
  });

  it('gerente não vê a opção Gerente nem ações em outro gerente', async () => {
    renderPanel({ isOwner: false });
    await screen.findByTestId('staff-card-bruno');
    expect(screen.queryByLabelText('Ações de Bruno Lima')).toBeNull();
    expect(within(screen.getByTestId('staff-card-bruno')).getByText('Só o dono altera gerentes.')).toBeTruthy();
    fireEvent.click(screen.getByTestId('staff-add'));
    expect(screen.queryByLabelText(/Gerente/)).toBeNull();
  });

  it('define PIN recusando sequências, e suspende sem apagar', async () => {
    renderPanel();
    await screen.findByTestId('staff-card-ana');
    fireEvent.click(screen.getByLabelText('Ações de Ana Souza'));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Trocar PIN' }));
    const pin = screen.getByLabelText(/PIN de 4 a 6/);
    fireEvent.change(pin, { target: { value: '1234' } });
    expect(screen.getByText(/Evite sequências/)).toBeTruthy();
    expect((screen.getByRole('button', { name: 'Salvar PIN' }) as HTMLButtonElement).disabled).toBe(true);
    fireEvent.change(pin, { target: { value: '4826' } });
    fireEvent.click(screen.getByRole('button', { name: 'Salvar PIN' }));
    await waitFor(() => expect(repo.setPin).toHaveBeenCalledWith('t1', 'ana', '4826'));

    fireEvent.click(await screen.findByLabelText('Ações de Ana Souza'));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Suspender acesso' }));
    expect(screen.getByText(/Nada é apagado/)).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Suspender acesso' }));
    await waitFor(() => expect(repo.setActive).toHaveBeenCalledWith('t1', 'ana', false));
  });

  it('reativa suspenso e redefine senha', async () => {
    renderPanel();
    fireEvent.click(within(await screen.findByTestId('staff-card-duda')).getByRole('button', { name: /Reativar acesso/ }));
    await waitFor(() => expect(repo.setActive).toHaveBeenCalledWith('t1', 'duda', true));
    fireEvent.click(screen.getByLabelText('Ações de Ana Souza'));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Redefinir senha' }));
    fireEvent.change(screen.getByLabelText('Nova senha'), { target: { value: 'novaSenha9' } });
    fireEvent.click(screen.getByRole('button', { name: 'Redefinir' }));
    await waitFor(() => expect(repo.resetPassword).toHaveBeenCalledWith('t1', 'ana', 'novaSenha9'));
  });

  it('sem permissão: só leitura', async () => {
    renderPanel({ canManage: false, isOwner: false });
    await screen.findByTestId('staff-card-ana');
    expect(screen.queryByTestId('staff-add')).toBeNull();
    expect(screen.queryByLabelText('Ações de Ana Souza')).toBeNull();
  });

  it('estado vazio convida a cadastrar', async () => {
    repo.list.mockResolvedValue([]);
    renderPanel();
    expect(await screen.findByText('Monte a equipe do caixa')).toBeTruthy();
  });
});

describe('staffUi', () => {
  it('formata iniciais, telefone e último acesso', () => {
    expect(staffInitials('ana maria souza')).toBe('AS');
    expect(staffInitials('Bia')).toBe('B');
    expect(formatStaffPhone('1133334444')).toBe('(11) 3333-4444');
    expect(lastAccessLabel(null, NOW)).toBe('Nunca entrou');
    expect(lastAccessLabel('2026-12-08T09:00:00-03:00', NOW)).toBe('Há 3 h');
    expect(lastAccessLabel('2026-12-07T09:00:00-03:00', NOW)).toBe('Ontem');
    expect(lastAccessLabel('2026-12-04T12:00:00-03:00', NOW)).toBe('Há 4 dias');
  });
});
