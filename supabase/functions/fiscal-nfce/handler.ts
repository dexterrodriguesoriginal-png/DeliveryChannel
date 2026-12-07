// Edge Function `fiscal-nfce` — NFC-e pela conta Focus NFe DA PRÓPRIA LOJA.
// O token da Focus só existe aqui (decifrado em memória para cada chamada); o navegador nunca o recebe de volta.
// Ações: save_token | remove_token | test_invoice | emit | status | cancel | retry_queue
// Regras: dono configura; dono/gerente/caixa emitem e cancelam (até 30 min). A venda já está gravada antes de
// qualquer chamada: falha de rede/Sefaz deixa a nota na fila (queued) com a MESMA referência, sem duplicar.
// deno-lint-ignore-file no-explicit-any
import { corsHeaders, json } from '../_shared/cors.ts';
import type { FiscalDocument, FiscalEnvironment } from '../_shared/fiscal/types.ts';
import { FocusClient, type FetchLike, type FocusOutcome } from '../_shared/fiscal/focus.ts';
import { buildNfcePayload, newFiscalRef } from '../_shared/fiscal/nfce.ts';
import { friendlyReason, friendlyText } from '../_shared/fiscal/messages.ts';
import { isValidCpf, onlyDigits } from '../_shared/fiscal/validation.ts';
import { parseKeyHex, sealSecret, tokenContext, unsealSecret } from '../_shared/fiscal/crypto.ts';
import { StoreError, supabaseFiscalStore, type FiscalStore } from './store.ts';

export interface FiscalEnv { url: string; anon: string; service: string; credentialsKey?: string }
export interface FiscalDeps {
  fetch?: FetchLike;
  now?: () => Date;
  randomHex?: () => string;
  makeStore?: (admin: any) => FiscalStore;
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const ENVS: FiscalEnvironment[] = ['homologacao', 'producao'];
const CANCEL_WINDOW_MS = 30 * 60_000;
const BACKOFF_S = [30, 60, 120, 300, 600, 1200, 1800];

const fail = (status: number, code: string, message: string, extra: Record<string, unknown> = {}) => json({ ok: false, code, message, ...extra }, status);
const randomHexDefault = () => Array.from(crypto.getRandomValues(new Uint8Array(16)), b => b.toString(16).padStart(2, '0')).join('');
const maskCpf = (cpf?: string | null) => (cpf ? `***.${cpf.slice(3, 6)}.${cpf.slice(6, 9)}-**` : null);
export const publicDoc = (d: FiscalDocument) => {
  const { cpf, ...rest } = d as any;
  return { ...rest, cpf_masked: maskCpf(cpf) };
};

function logEvent(action: string, code: string, extra = '') {
  // Nunca registra token, CPF, corpo da requisição ou resposta completa.
  console.log('[fiscal-nfce]', action, code, extra.slice(0, 80));
}

export function createFiscalHandler(createClient: (url: string, key: string, opts?: any) => any, env: FiscalEnv, deps: FiscalDeps = {}) {
  const doFetch: FetchLike = deps.fetch || ((url, init) => fetch(url, init as RequestInit));
  const now = deps.now || (() => new Date());
  const randomHex = deps.randomHex || randomHexDefault;
  const makeStore = deps.makeStore || supabaseFiscalStore;

  async function encryptionKey(store: FiscalStore): Promise<Uint8Array | null> {
    return parseKeyHex(env.credentialsKey) || parseKeyHex(await store.vaultKey());
  }
  async function focusFor(store: FiscalStore, tenantId: string, environment: FiscalEnvironment): Promise<FocusClient | null> {
    const sealed = await store.getCiphertext(tenantId, environment);
    if (!sealed) return null;
    const key = await encryptionKey(store);
    if (!key) throw new StoreError('KEY_UNAVAILABLE');
    const token = await unsealSecret(sealed, key, tokenContext(tenantId, environment));
    return new FocusClient(doFetch, environment, token);
  }

  /** Converte a resposta da Focus em mudança de status da nota. */
  function patchFromOutcome(doc: FiscalDocument, outcome: FocusOutcome, client: FocusClient): Partial<FiscalDocument> & { lease_until?: string | null } {
    const t = now();
    const later = (attempts: number) => new Date(t.getTime() + BACKOFF_S[Math.min(attempts, BACKOFF_S.length - 1)] * 1000).toISOString();
    switch (outcome.kind) {
      case 'authorized': {
        const b = outcome.body;
        return {
          status: 'authorized', status_sefaz: b.status_sefaz ?? null, mensagem_sefaz: b.mensagem_sefaz?.slice(0, 600) ?? null,
          friendly_message: b.contingencia_offline && !b.contingencia_offline_efetivada
            ? 'Nota emitida em contingência (Sefaz fora do ar). A Focus envia para a Sefaz assim que ela voltar.' : null,
          chave: b.chave_nfe ?? null, numero: b.numero ?? null, serie: b.serie ?? null,
          xml_url: client.absolute(b.caminho_xml_nota_fiscal), danfe_url: client.absolute(b.caminho_danfe),
          qrcode_url: b.qrcode_url ?? null, consulta_url: b.url_consulta_nf ?? null,
          contingency: !!b.contingencia_offline, contingency_settled: b.contingencia_offline ? !!b.contingencia_offline_efetivada : null,
          authorized_at: doc.authorized_at || t.toISOString(), next_attempt_at: null, last_error_code: null, lease_until: null,
        };
      }
      case 'rejected': case 'invalid_request': {
        const b = outcome.body;
        const reason = friendlyReason(b.status_sefaz, b.mensagem_sefaz || b.mensagem);
        if (reason.retryable && doc.attempts < 6) {
          return { status: 'queued', status_sefaz: b.status_sefaz ?? null, mensagem_sefaz: (b.mensagem_sefaz || b.mensagem || '').slice(0, 600) || null,
            friendly_message: friendlyText(reason), next_attempt_at: later(doc.attempts), last_error_code: 'SEFAZ_RETRY', lease_until: null };
        }
        return { status: 'rejected', status_sefaz: b.status_sefaz ?? null, mensagem_sefaz: (b.mensagem_sefaz || b.mensagem || '').slice(0, 600) || null,
          friendly_message: friendlyText(reason), next_attempt_at: null, last_error_code: outcome.kind === 'rejected' ? 'SEFAZ_REJECTED' : 'FOCUS_INVALID', lease_until: null };
      }
      case 'cancelled':
        return { status: 'cancelled', cancelled_at: doc.cancelled_at || t.toISOString(), cancel_xml_url: client.absolute(outcome.body.caminho_xml_cancelamento), lease_until: null };
      case 'invalid_token':
        return { status: 'error', friendly_message: 'A Focus NFe recusou o token da loja. Conecte o token de novo no passo 4.', last_error_code: 'FOCUS_TOKEN', next_attempt_at: null, lease_until: null };
      case 'processing': case 'pending_operation':
        return { status: 'queued', friendly_message: 'A nota ainda está sendo processada. Vamos conferir de novo em instantes.', next_attempt_at: later(0), last_error_code: 'PROCESSING', lease_until: null };
      case 'unavailable': case 'not_found': case 'already_processed':
      default:
        return { status: 'queued', friendly_message: 'Sem resposta do emissor ou da Sefaz agora. A venda está salva e a nota será enviada sozinha.',
          next_attempt_at: later(doc.attempts), last_error_code: outcome.kind === 'unavailable' ? `UNAVAILABLE_${outcome.reason}`.slice(0, 60) : outcome.kind.toUpperCase(), lease_until: null };
    }
  }

  async function buildForDoc(store: FiscalStore, doc: FiscalDocument) {
    const settings = await store.settings(doc.tenant_id);
    if (!settings?.cnpj) return { ok: false as const, problems: ['Informe o CNPJ da loja no passo a passo da nota fiscal.'] };
    const emitter = { cnpj: settings.cnpj, regime_tributario: settings.regime_tributario };
    if (doc.kind === 'test') {
      const product = await store.testProduct(doc.tenant_id);
      if (!product) return { ok: false as const, problems: ['Complete os dados fiscais de pelo menos um produto (passo 5).'] };
      const fiscal = await store.productFiscal(doc.tenant_id, [product.id]);
      const price = Number(product.price) > 0 ? Number(product.price) : 1;
      return buildNfcePayload({ order: { id: doc.id, total_amount: price, payment_method: 'CASH' }, environment: doc.environment, emitter, fiscal, now: now(),
        items: [{ product_id: product.id, product_name: product.name, quantity: 1, unit_price: price, total_price: price, sku: product.sku }] });
    }
    const order = doc.order_id ? await store.order(doc.tenant_id, doc.order_id) : null;
    if (!order) return { ok: false as const, problems: ['Pedido não encontrado.'] };
    const items = await store.orderItems(order.id);
    const fiscal = await store.productFiscal(doc.tenant_id, items.map(i => i.product_id).filter(Boolean) as string[]);
    return buildNfcePayload({ order, items, fiscal, emitter, environment: doc.environment, cpf: doc.cpf, now: now() });
  }

  /** Envia (ou reenvia com a mesma ref). Antes de reenviar, consulta: a tentativa anterior pode ter chegado. */
  async function attempt(store: FiscalStore, doc: FiscalDocument): Promise<FiscalDocument> {
    const client = await focusFor(store, doc.tenant_id, doc.environment);
    if (!client) return store.updateDoc(doc.id, { status: 'error', friendly_message: 'Conecte o token da Focus NFe no passo 4.', last_error_code: 'NO_TOKEN', lease_until: null });
    if (doc.attempts > 0) {
      const existing = await client.get(doc.ref);
      if (existing.kind === 'authorized' || existing.kind === 'rejected' || existing.kind === 'cancelled') {
        return store.updateDoc(doc.id, { ...patchFromOutcome(doc, existing, client), attempts: doc.attempts });
      }
      if (existing.kind === 'invalid_token') return store.updateDoc(doc.id, patchFromOutcome(doc, existing, client));
    }
    const built = await buildForDoc(store, doc);
    if (!built.ok) {
      return store.updateDoc(doc.id, { status: 'rejected', friendly_message: built.problems.join(' · ').slice(0, 400), last_error_code: 'MISSING_DATA', lease_until: null });
    }
    const processing = await store.updateDoc(doc.id, { status: 'processing', attempts: doc.attempts + 1, total: built.total, lease_until: new Date(now().getTime() + 120_000).toISOString() });
    let outcome = await client.emit(doc.ref, built.payload);
    if (outcome.kind === 'already_processed') outcome = await client.get(doc.ref);
    logEvent('emit', outcome.kind, (outcome as any).body?.status_sefaz || '');
    return store.updateDoc(doc.id, patchFromOutcome(processing, outcome, client));
  }

  return async (req: Request): Promise<Response> => {
    if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
    if (req.method !== 'POST') return fail(405, 'METHOD_NOT_ALLOWED', 'Método não permitido.');
    const authHeader = req.headers.get('Authorization') ?? '';
    if (!authHeader.startsWith('Bearer ')) return fail(401, 'UNAUTHENTICATED', 'Entre na sua conta para continuar.');
    let body: any;
    try { body = await req.json(); } catch { return fail(400, 'INVALID_INPUT', 'Requisição inválida.'); }
    const action = String(body?.action ?? '');
    const tenantId = String(body?.tenantId ?? '');
    const isCron = action === 'retry_queue' && !!env.service && authHeader === `Bearer ${env.service}`;
    if (!isCron && !UUID.test(tenantId)) return fail(400, 'INVALID_INPUT', 'Loja inválida.');

    try {
      let role: string | null = null;
      if (!isCron) {
        const caller = createClient(env.url, env.anon, { global: { headers: { Authorization: authHeader } }, auth: { persistSession: false } });
        const { data: who } = await caller.auth.getUser();
        if (!who?.user) return fail(401, 'UNAUTHENTICATED', 'Sessão expirada. Entre de novo.');
        const { data: r, error } = await caller.rpc('fiscal_caller_role', { p_tenant: tenantId });
        if (error) return fail(503, 'FISCAL_UNAVAILABLE', 'A nota fiscal ainda não está disponível neste ambiente.');
        role = (r as string | null) ?? null;
        if (!role || !['OWNER', 'MANAGER', 'CASHIER'].includes(role)) return fail(403, 'FORBIDDEN', 'Sem permissão nesta loja.');
      }
      const admin = createClient(env.url, env.service, { auth: { persistSession: false, autoRefreshToken: false } });
      const store = makeStore(admin);
      const ownerOnly = () => (role === 'OWNER' ? null : fail(403, 'OWNER_REQUIRED', 'Somente o dono da loja configura a nota fiscal.'));

      switch (action) {
        case 'save_token': {
          const denied = ownerOnly(); if (denied) return denied;
          const environment = String(body.environment) as FiscalEnvironment;
          const token = String(body.token ?? '').trim();
          if (!ENVS.includes(environment)) return fail(400, 'INVALID_INPUT', 'Ambiente inválido.');
          if (!/^[A-Za-z0-9]{12,100}$/.test(token)) return fail(400, 'INVALID_TOKEN_FORMAT', 'O token da Focus tem só letras e números. Copie de novo, sem espaços.');
          const key = await encryptionKey(store);
          if (!key) return fail(503, 'KEY_UNAVAILABLE', 'A nota fiscal ainda está sendo configurada no servidor. Tente mais tarde.');
          const check = await new FocusClient(doFetch, environment, token, 15_000).ping();
          if (check === 'invalid') return fail(422, 'TOKEN_REJECTED', environment === 'producao'
            ? 'A Focus NFe não aceitou este token. Confira se é o token de PRODUÇÃO da empresa.'
            : 'A Focus NFe não aceitou este token. Confira se é o token de HOMOLOGAÇÃO da empresa.');
          if (check === 'unavailable') return fail(503, 'FOCUS_UNAVAILABLE', 'Não conseguimos falar com a Focus NFe agora. Tente de novo em instantes.');
          await store.putCredential(tenantId, environment, await sealSecret(token, key, tokenContext(tenantId, environment)), token.slice(-4));
          logEvent('save_token', 'ok', environment);
          return json({ ok: true, environment, hint: token.slice(-4) });
        }
        case 'remove_token': {
          const denied = ownerOnly(); if (denied) return denied;
          const environment = String(body.environment) as FiscalEnvironment;
          if (!ENVS.includes(environment)) return fail(400, 'INVALID_INPUT', 'Ambiente inválido.');
          await store.deleteCredential(tenantId, environment);
          return json({ ok: true });
        }
        case 'test_invoice': {
          const denied = ownerOnly(); if (denied) return denied;
          if (!(await store.moduleEnabled(tenantId))) return fail(409, 'MODULE_DISABLED', 'Ative a ferramenta Nota fiscal em Ferramentas.');
          const doc = await store.insertDoc({ tenant_id: tenantId, order_id: null, kind: 'test', environment: 'homologacao', ref: newFiscalRef('test', randomHex()), status: 'pending', attempts: 0 } as any);
          const done = await attempt(store, doc);
          if (done.status === 'authorized') await store.markTestOk(tenantId);
          return json({ ok: true, document: publicDoc(done) });
        }
        case 'emit': {
          const orderId = String(body.orderId ?? '');
          if (!UUID.test(orderId)) return fail(400, 'INVALID_INPUT', 'Pedido inválido.');
          const cpf = body.cpf ? onlyDigits(body.cpf) : '';
          if (cpf && !isValidCpf(cpf)) return fail(400, 'INVALID_CPF', 'CPF inválido. Confira os números ou emita sem CPF.');
          const [enabled, settings] = await Promise.all([store.moduleEnabled(tenantId), store.settings(tenantId)]);
          if (!enabled || !settings?.live_enabled) return fail(409, 'FISCAL_NOT_LIVE', 'A nota fiscal ainda não está ligada no caixa desta loja.');
          const order = await store.order(tenantId, orderId);
          if (!order) return fail(404, 'ORDER_NOT_FOUND', 'Venda não encontrada.');
          if (order.payment_status !== 'PAID') return fail(409, 'PAYMENT_PENDING', 'Confirme o pagamento para emitir a nota.');
          const existing = await store.activeDocForOrder(orderId);
          if (existing) {
            const doc = existing.status === 'queued' && (!existing.next_attempt_at || new Date(existing.next_attempt_at) <= now()) ? await attempt(store, existing) : existing;
            return json({ ok: true, document: publicDoc(doc), reused: true });
          }
          let doc: FiscalDocument;
          try {
            doc = await store.insertDoc({ tenant_id: tenantId, order_id: orderId, kind: 'sale', environment: settings.environment, ref: newFiscalRef('sale', randomHex()),
              status: 'pending', cpf: cpf || null, attempts: 0, total: Number(order.total_amount) } as any);
          } catch (e) {
            if (e instanceof StoreError && e.code === 'DUPLICATE') {
              const again = await store.activeDocForOrder(orderId);
              if (again) return json({ ok: true, document: publicDoc(again), reused: true });
            }
            throw e;
          }
          const done = await attempt(store, doc);
          return json({ ok: true, document: publicDoc(done) });
        }
        case 'status': {
          const id = String(body.documentId ?? '');
          if (!UUID.test(id)) return fail(400, 'INVALID_INPUT', 'Nota inválida.');
          let doc = await store.getDoc(tenantId, id);
          if (!doc) return fail(404, 'NOT_FOUND', 'Nota não encontrada.');
          if (doc.status === 'queued' && (!doc.next_attempt_at || new Date(doc.next_attempt_at) <= now())) doc = await attempt(store, doc);
          else if (doc.status === 'processing') {
            const client = await focusFor(store, tenantId, doc.environment);
            if (client) {
              const r = await client.get(doc.ref);
              if (r.kind !== 'not_found') doc = await store.updateDoc(doc.id, patchFromOutcome(doc, r, client));
            }
          }
          return json({ ok: true, document: publicDoc(doc) });
        }
        case 'cancel': {
          const id = String(body.documentId ?? '');
          const reason = String(body.reason ?? '').trim().replace(/\s+/g, ' ');
          if (!UUID.test(id)) return fail(400, 'INVALID_INPUT', 'Nota inválida.');
          if (reason.length < 15 || reason.length > 255) return fail(400, 'INVALID_REASON', 'Escreva o motivo do cancelamento com pelo menos 15 letras.');
          const doc = await store.getDoc(tenantId, id);
          if (!doc) return fail(404, 'NOT_FOUND', 'Nota não encontrada.');
          if (doc.status !== 'authorized') return fail(409, 'NOT_AUTHORIZED', 'Só dá para cancelar nota autorizada.');
          if (!doc.authorized_at || now().getTime() - new Date(doc.authorized_at).getTime() > CANCEL_WINDOW_MS) {
            return fail(409, 'CANCEL_WINDOW', 'A NFC-e só pode ser cancelada em até 30 minutos depois de emitida. Fale com o seu contador.');
          }
          const client = await focusFor(store, tenantId, doc.environment);
          if (!client) return fail(409, 'NO_TOKEN', 'Conecte o token da Focus NFe no passo 4.');
          const r = await client.cancel(doc.ref, reason);
          logEvent('cancel', r.kind);
          if (r.kind === 'cancelled' || r.kind === 'already_processed') {
            const body2 = (r as any).body || {};
            const updated = await store.updateDoc(doc.id, { status: 'cancelled', cancelled_at: now().toISOString(), cancel_reason: reason,
              cancel_xml_url: client.absolute(body2.caminho_xml_cancelamento), friendly_message: 'Nota cancelada.' });
            return json({ ok: true, document: publicDoc(updated) });
          }
          if (r.kind === 'cancel_failed' || r.kind === 'invalid_request' || r.kind === 'rejected') {
            const b = (r as any).body || {};
            return fail(422, 'CANCEL_REJECTED', friendlyText(friendlyReason(b.status_sefaz, b.mensagem_sefaz || b.mensagem)));
          }
          if (r.kind === 'invalid_token') return fail(422, 'FOCUS_TOKEN', 'A Focus NFe recusou o token da loja. Conecte de novo no passo 4.');
          return fail(503, 'FOCUS_UNAVAILABLE', 'Sem resposta da Focus/Sefaz agora. Tente cancelar de novo em instantes.');
        }
        case 'retry_queue': {
          const docs = await store.claimQueue(isCron ? null : tenantId, isCron ? 25 : 5);
          const results: Array<{ id: string; status: string }> = [];
          for (const d of docs) {
            try { const r = await attempt(store, d); results.push({ id: r.id, status: r.status }); }
            catch (e) { logEvent('retry', e instanceof StoreError ? e.code : 'ERROR'); results.push({ id: d.id, status: d.status }); }
          }
          return json({ ok: true, processed: results.length, results });
        }
        default:
          return fail(400, 'UNKNOWN_ACTION', 'Ação desconhecida.');
      }
    } catch (e) {
      const code = e instanceof StoreError ? e.code : 'SERVER_ERROR';
      logEvent(action, code);
      if (code === 'KEY_UNAVAILABLE') return fail(503, code, 'A nota fiscal ainda está sendo configurada no servidor. Tente mais tarde.');
      return fail(500, code, 'Não foi possível concluir agora. A venda continua salva; tente de novo.');
    }
  };
}
