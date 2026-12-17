// @vitest-environment happy-dom
import { expect, it, vi } from 'vitest';
import { migration } from './cutover';
import { TOOLS_CHANGED_EVENT } from '../lib/tools/events';
const rpc = vi.hoisted(() => vi.fn());
vi.mock('../lib/supabase', () => ({ supabase: { rpc } }));
it('consulta e atualiza somente a loja escolhida', async () => {
  const notify = vi.fn();
  window.addEventListener(TOOLS_CHANGED_EVENT, notify);
  rpc.mockResolvedValue({ data: { items: [] } });
  await migration('a');
  expect(rpc).toHaveBeenCalledWith('pdv_migration_checklist', { p_tenant: 'a' });
  expect(notify).not.toHaveBeenCalled();
  await migration('a', false);
  expect(rpc).toHaveBeenCalledWith('pdv_set_v2', { p_tenant: 'a', p_enabled: false });
  expect(notify).toHaveBeenCalledOnce();
  window.removeEventListener(TOOLS_CHANGED_EVENT, notify);
});
it.each(['PDV_V2_ACTIVE', 'PDV_V2_NOT_RELEASED', 'CASH_SESSION_OPEN', 'FORBIDDEN', 'PDV_NOT_READY'])(
  'mapeia %s',
  async (code) => {
    rpc.mockResolvedValue({ error: { message: code } });
    await expect(migration('a', true)).rejects.toMatchObject({ code });
  },
);
