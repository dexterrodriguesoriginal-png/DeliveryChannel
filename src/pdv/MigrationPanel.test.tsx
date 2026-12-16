// @vitest-environment happy-dom
import { afterEach, expect, it, vi } from 'vitest';
import { render, screen, cleanup, fireEvent } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { MigrationPanel } from './MigrationPanel';
import { FrontDesk } from './FrontDesk';
import { migration, type Checklist } from './cutover';
import { PdvError } from './pdvErrors';
vi.mock('./cutover', () => ({ migration: vi.fn() }));
vi.mock('../components/establishment/TotemPendingPayments', () => ({
  TotemPendingPayments: () => 'Fila do totem',
}));
const call = vi.mocked(migration);
const ready: Checklist = {
  enabled: false,
  allowlisted: true,
  ready: true,
  open: false,
  items: [{ id: 'device', status: 'ok', label: 'Pareado', required: true }],
};
afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  call.mockReset();
});
it('painel com pareamento, resumo e totem', async () => {
  call.mockResolvedValue(ready);
  render(<FrontDesk tenant="a" manager slug="loja" onClose={vi.fn()} />);
  await screen.findByText(/1 de 1/);
  expect(screen.getByText('Fila do totem')).toBeTruthy();
  expect(screen.getByTestId('instalar-totem')).toBeTruthy();
  expect(screen.getByText('Parear este aparelho').getAttribute('href')).toContain('tab=registers');
});
it.each(['light', 'dark'])('ativação por teclado e volta confirmada em %s', async (theme) => {
  const user = userEvent.setup();
  vi.stubGlobal('confirm', vi.fn(() => true));
  call
    .mockResolvedValueOnce(ready)
    .mockResolvedValueOnce({ ...ready, enabled: true })
    .mockResolvedValueOnce(ready);
  render(
    <div className={theme}>
      <MigrationPanel tenant="a" owner />
    </div>,
  );
  const button = await screen.findByText('Ativar PDV novo');
  button.focus();
  await user.keyboard('{Enter}');
  expect(call).toHaveBeenCalledWith('a', true);
  fireEvent.click(await screen.findByText('Voltar ao PDV antigo'));
  await screen.findByText('Ativar PDV novo');
  expect(call).toHaveBeenCalledWith('a', false);
  expect(window.confirm).toHaveBeenCalledTimes(2);
});
it('oculta ativação para loja fora da lista', async () => {
  call.mockResolvedValue({ ...ready, allowlisted: false });
  render(<MigrationPanel tenant="a" owner />);
  await screen.findByText('Não liberado para sua loja');
  expect(screen.queryByText('Ativar PDV novo')).toBeNull();
});
it.each([0, 1])('bloqueia checklist incompleto com %i passos', async (n) => {
  call.mockResolvedValue({
    ...ready,
    ready: false,
    items: ready.items.slice(0, n).map((i) => ({ ...i, status: 'pendente' })),
  });
  render(<MigrationPanel tenant="a" owner />);
  expect(((await screen.findByText('Ativar PDV novo')) as HTMLButtonElement).disabled).toBe(true);
});
it('bloqueia volta com caixa aberto', async () => {
  call.mockResolvedValue({ ...ready, enabled: true, open: true });
  render(<MigrationPanel tenant="a" owner />);
  expect(((await screen.findByText('Voltar ao PDV antigo')) as HTMLButtonElement).disabled).toBe(true);
});
it('permite ao gerente consultar novamente depois de falha', async () => {
  call.mockRejectedValueOnce(new PdvError('Sem conexão', 'NETWORK')).mockResolvedValue(ready);
  render(<MigrationPanel tenant="a" owner={false} />);
  await screen.findByRole('alert');
  fireEvent.click(screen.getByLabelText('Atualizar checklist'));
  await screen.findByText('Pareado');
  expect(screen.queryByText('Ativar PDV novo')).toBeNull();
});
