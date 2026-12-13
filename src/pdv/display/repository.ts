import { pdvClient } from '../device/pdvDeviceApi';
import type { DisplayState, Branding } from './state';
async function call(name: string, token: string, args: Record<string, unknown>) {
  const { data, error } = await pdvClient().rpc('pdv_display_' + name, { p_device_token: token, ...args });
  if (error || data?.error || data?.ok === false) throw error ?? new Error('Display indisponível');
  return data;
}
export const publish = (token: string, state: DisplayState) => call('publish', token, { p_state: state });
export const poll = (
  token: string,
  since: number | null,
): Promise<{ seq: number; state?: DisplayState; design?: unknown; items?: Branding['items'] }> =>
  call('poll', token, { p_since: since });
