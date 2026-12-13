import { it, expect, vi } from 'vitest';
import { cashAdmin } from '../pdvCashAdminRepository';
import { supabase } from '../../lib/supabase';
vi.mock('../../lib/supabase', () => ({
  supabase: { rpc: vi.fn(), channel: vi.fn(), removeChannel: vi.fn() },
}));
it('mantém cursor e filtros da loja', async () => {
  vi.mocked(supabase.rpc).mockResolvedValue({ data: { items: [] } } as never);
  await cashAdmin.history('t', { from: 'a', to: 'b', register: 'r', operator: '', status: 'CLOSED' }, 'iso');
  expect(supabase.rpc).toHaveBeenCalledWith('pdv_cash_history', {
    p_tenant: 't',
    p_register: 'r',
    p_operator: null,
    p_status: 'CLOSED',
    p_before: 'iso',
    p_limit: 50,
    p_from: 'a',
    p_to: 'b',
  });
});
it('traduz conflitos na conciliação', async () => {
  vi.mocked(supabase.rpc).mockResolvedValue({
    error: { message: 'ALREADY_RECONCILED: Já conciliado.' },
  } as never);
  await expect(cashAdmin.reconcile('t', 's', ' abc ')).rejects.toMatchObject({ code: 'ALREADY_RECONCILED' });
});
it('filtra as duas tabelas, agrupa eventos e encerra atualização de 30 s', () => {
  vi.useFakeTimers();
  try {
    const channel = { on: vi.fn(), subscribe: vi.fn() };
    vi.mocked(supabase.channel).mockReturnValue(channel as never);
    const refresh = vi.fn(),
      online = vi.fn();
    const stop = cashAdmin.watch('a', refresh, online);
    channel.subscribe.mock.calls[0][0]('SUBSCRIBED');
    expect(online).toHaveBeenCalledWith(true);
    expect(channel.on.mock.calls).toHaveLength(2);
    for (const [, config, emit] of channel.on.mock.calls) {
      expect(config.filter).toBe('tenant_id=eq.a');
      emit();
    }
    vi.advanceTimersByTime(350);
    expect(refresh).toHaveBeenCalledTimes(1);
    vi.advanceTimersByTime(30000);
    stop();
    vi.advanceTimersByTime(30000);
    expect(refresh).toHaveBeenCalledTimes(2);
    expect(supabase.removeChannel).toHaveBeenCalledWith(channel);
  } finally {
    vi.useRealTimers();
  }
});
