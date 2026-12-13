import { pdvClient } from '../device/pdvDeviceApi';
import { toPdvError } from '../pdvErrors';
import type { PdvSaleSummary } from '../../repositories/pdvSaleRepository';
import { request, type OnlinePayment, type PaymentAccount } from '../../repositories/paymentRepository';
import { providerFor } from './pix';

async function rpc<T>(name: string, token: string, args = {}) {
  const { data, error } = await pdvClient().rpc(name, { p_device_token: token, ...args });
  if (error) throw toPdvError(error);
  return data as T;
}
// O aparelho tem sessão própria, independente do login do aplicativo.
const api = <T>(path: string, body?: unknown) => request<T>(path, body, undefined, pdvClient());
export const pixApi = {
  provider: async (slug: string) =>
    providerFor((await api<{ accounts: PaymentAccount[] }>('/options/' + encodeURIComponent(slug))).accounts),
  resume: (token: string) => rpc<{ sale: PdvSaleSummary | null; reviews: string | null }>('pdv_pending_pix', token),
  cancel: (token: string, id: string, reason: string) =>
    rpc<void>('pdv_cancel_pix_sale', token, { p_order: id, p_reason: reason }),
  charge: async (id: string, provider?: string, taxId?: string) =>
    (
      await api<{ payment: OnlinePayment | null }>(
        '/orders/' + encodeURIComponent(id),
        provider ? { provider, method: 'pix', taxId } : undefined,
      )
    ).payment,
  confirm: (id: string) => api('/orders/' + encodeURIComponent(id) + '/confirm', {}),
};
