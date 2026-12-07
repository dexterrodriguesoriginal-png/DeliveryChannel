import { beforeEach, describe, expect, it, vi } from 'vitest';
import { createFiscalHandler } from '../../supabase/functions/fiscal-nfce/handler';
import { createMockFocus } from './mockFocus';
import { createMemoryStore } from './memoryStore';
import { unsealSecret, tokenContext, parseKeyHex } from '../../supabase/functions/_shared/fiscal/crypto';

const TENANT = '10000000-0000-4000-8000-000000000001';
const USER = '10000000-0000-4000-8000-000000000002';
const ORDER = '20000000-0000-4000-8000-000000000001';
const ORDER_PIX = '20000000-0000-4000-8000-000000000002';
const P1 = '30000000-0000-4000-8000-000000000001';
const P2 = '30000000-0000-4000-8000-000000000002';
const KEY = 'a'.repeat(64);
const env = { url: 'https://supabase.test', anon: 'anon', service: 'service-key', credentialsKey: KEY };

let role: string | null, focus: ReturnType<typeof createMockFocus>, mem: ReturnType<typeof createMemoryStore>, handler: ReturnType<typeof createFiscalHandler>;
let clock = new Date('2026-12-07T15:00:00Z');
const caller = () => ({ auth: { getUser: vi.fn().mockResolvedValue({ data: { user: role === 'NOUSER' ? null : { id: USER } } }) }, rpc: vi.fn().mockResolvedValue({ data: role, error: null }) });
const post = (body: Record<string, unknown>, token = 'jwt') => handler(new Request('https://edge.test/fiscal-nfce', {
  method: 'POST', headers: { ...(token ? { Authorization: `Bearer ${token}` } : {}), 'Content-Type': 'application/json' }, body: JSON.stringify(body),
})).then(async r => ({ status: r.status, body: await r.json() as any }));

function setup(over: Parameters<typeof createMemoryStore>[0]['settings'] = {}, focusOpts = {}) {
  focus = createMockFocus(focusOpts);
  mem = createMemoryStore({
    tenantId: TENANT, settings: over,
    orders: [
      { id: ORDER, tenant_id: TENANT, total_amount: 30, discount: 3, delivery_fee: 0, payment_method: 'CREDIT_CARD', payment_status: 'PAID' },
      { id: ORDER_PIX, tenant_id: TENANT, total_amount: 6, discount: 0, delivery_fee: 0, payment_method: 'PIX', payment_status: 'PENDING' },
    ],
    items: {
      [ORDER]: [
        { product_id: P1, product_name: 'Cerveja Lata 350ml', quantity: 3, unit_price: 6, total_price: 18, unit: 'un' },
        { product_id: P2, product_name: 'X-Salada', quantity: 1, unit_price: 15, total_price: 15, unit: 'un' },
      ],
      [ORDER_PIX]: [{ product_id: P1, product_name: 'Cerveja Lata 350ml', quantity: 1, unit_price: 6, total_price: 6 }],
    },
    fiscal: {
      [P1]: { ncm: '22030000', cest: '0302100', cfop: '5405', icms_cst: '500', origem: 0, unidade: 'UN' },
      [P2]: { ncm: '21069090', cfop: '5102', icms_cst: '102', origem: 0, unidade: 'UN' },
    },
    products: [{ id: P1, name: 'Cerveja Lata 350ml', price: 6 }],
  });
  handler = createFiscalHandler((_url, key) => (key === env.anon ? caller() : {}), env, { fetch: focus.fetch, now: () => clock, makeStore: () => mem.store, randomHex: () => Math.random().toString(16).slice(2).padEnd(20, '0') });
}

async function connectAndGoLive(environment: 'homologacao' | 'producao' = 'homologacao') {
  role = 'OWNER';
  expect((await post({ action: 'save_token', tenantId: TENANT, environment: 'homologacao', token: 'HOMOLOGTOKEN123456' })).status).toBe(200);
  if (environment === 'producao') expect((await post({ action: 'save_token', tenantId: TENANT, environment: 'producao', token: 'PRODTOKEN987654321' })).status).toBe(200);
  mem.state.settings.live_enabled = true;
  mem.state.settings.environment = environment;
}

beforeEach(() => { vi.spyOn(console, 'log').mockImplementation(() => {}); clock = new Date('2026-12-07T15:00:00Z'); role = 'OWNER'; setup(); });

describe('fiscal-nfce: fronteira de autenticação', () => {
  it('exige login e papel na loja', async () => {
    expect((await post({ action: 'emit', tenantId: TENANT }, '')).status).toBe(401);
    role = 'NOUSER'; expect((await post({ action: 'emit', tenantId: TENANT })).status).toBe(401);
    role = null; expect((await post({ action: 'emit', tenantId: TENANT })).status).toBe(403);
    role = 'KITCHEN'; expect((await post({ action: 'emit', tenantId: TENANT })).status).toBe(403);
  });
  it('só o dono conecta o token', async () => {
    role = 'MANAGER';
    const r = await post({ action: 'save_token', tenantId: TENANT, environment: 'homologacao', token: 'HOMOLOGTOKEN123456' });
    expect(r.status).toBe(403); expect(r.body.code).toBe('OWNER_REQUIRED');
    expect(focus.calls).toHaveLength(0);
  });
});

describe('fiscal-nfce: conexão com a Focus NFe da loja', () => {
  it('valida o token na Focus (Basic auth, senha vazia), cifra e nunca devolve o token', async () => {
    const r = await post({ action: 'save_token', tenantId: TENANT, environment: 'homologacao', token: 'HOMOLOGTOKEN123456' });
    expect(r.status).toBe(200);
    expect(r.body).toEqual({ ok: true, environment: 'homologacao', hint: '3456' });
    expect(JSON.stringify(r.body)).not.toContain('HOMOLOGTOKEN');
    expect(focus.calls[0].method).toBe('GET');
    expect(focus.calls[0].url).toMatch(/^https:\/\/homologacao\.focusnfe\.com\.br\/v2\/nfce\/dc-ping-/);
    expect(focus.calls[0].auth).toBe('Basic ' + btoa('HOMOLOGTOKEN123456:'));
    const sealed = mem.state.creds.get(`${TENANT}:homologacao`)!;
    expect(sealed).not.toContain('HOMOLOGTOKEN');
    expect(await unsealSecret(sealed, parseKeyHex(KEY)!, tokenContext(TENANT, 'homologacao'))).toBe('HOMOLOGTOKEN123456');
    await expect(unsealSecret(sealed, parseKeyHex(KEY)!, tokenContext(TENANT, 'producao'))).rejects.toBeTruthy();
  });
  it('recusa token de outro ambiente com mensagem clara', async () => {
    const r = await post({ action: 'save_token', tenantId: TENANT, environment: 'producao', token: 'HOMOLOGTOKEN123456' });
    expect(r.status).toBe(422); expect(r.body.message).toContain('PRODUÇÃO');
    expect(mem.state.creds.size).toBe(0);
  });
  it('recusa formato inválido sem chamar a Focus', async () => {
    const r = await post({ action: 'save_token', tenantId: TENANT, environment: 'homologacao', token: 'abc 123' });
    expect(r.status).toBe(400); expect(focus.calls).toHaveLength(0);
  });
  it('sem chave de cifra não grava nada', async () => {
    focus = createMockFocus();
    handler = createFiscalHandler((_u, key) => (key === env.anon ? caller() : {}), { ...env, credentialsKey: undefined }, { fetch: focus.fetch, makeStore: () => mem.store });
    const r = await post({ action: 'save_token', tenantId: TENANT, environment: 'homologacao', token: 'HOMOLOGTOKEN123456' });
    expect(r.status).toBe(503); expect(mem.state.creds.size).toBe(0);
  });
  it('usa a chave do Vault quando não há segredo na função', async () => {
    mem = createMemoryStore({ tenantId: TENANT, vaultKey: 'b'.repeat(64) });
    handler = createFiscalHandler((_u, key) => (key === env.anon ? caller() : {}), { ...env, credentialsKey: undefined }, { fetch: focus.fetch, makeStore: () => mem.store });
    expect((await post({ action: 'save_token', tenantId: TENANT, environment: 'homologacao', token: 'HOMOLOGTOKEN123456' })).status).toBe(200);
  });
});

describe('fiscal-nfce: nota de teste (homologação)', () => {
  it('emite em homologação com a descrição exigida pela Sefaz e marca o passo como concluído', async () => {
    await post({ action: 'save_token', tenantId: TENANT, environment: 'homologacao', token: 'HOMOLOGTOKEN123456' });
    const r = await post({ action: 'test_invoice', tenantId: TENANT });
    expect(r.status).toBe(200);
    expect(r.body.document.status).toBe('authorized');
    expect(r.body.document.danfe_url).toMatch(/^https:\/\/homologacao\.focusnfe\.com\.br\/notas_fiscais_consumidor\//);
    const emit = focus.calls.find(c => c.method === 'POST')!;
    expect(emit.url).toMatch(/\/v2\/nfce\?ref=dct-/);
    expect(emit.body.items[0].descricao).toBe('NOTA FISCAL EMITIDA EM AMBIENTE DE HOMOLOGACAO - SEM VALOR FISCAL');
    expect(mem.state.settings.test_invoice_ok_at).toBeTruthy();
  });
  it('rejeição vira mensagem simples', async () => {
    setup({}, { nextEmit: ['csc'] });
    await post({ action: 'save_token', tenantId: TENANT, environment: 'homologacao', token: 'HOMOLOGTOKEN123456' });
    const r = await post({ action: 'test_invoice', tenantId: TENANT });
    expect(r.body.document.status).toBe('rejected');
    expect(r.body.document.friendly_message).toContain('CSC');
    expect(mem.state.settings.test_invoice_ok_at).toBeNull();
  });
});

describe('fiscal-nfce: emissão no caixa', () => {
  it('bloqueia quando a nota não está ligada no caixa', async () => {
    role = 'CASHIER';
    const r = await post({ action: 'emit', tenantId: TENANT, orderId: ORDER });
    expect(r.status).toBe(409); expect(r.body.code).toBe('FISCAL_NOT_LIVE');
  });
  it('caixa emite com CPF, desconto rateado e cartão não integrado', async () => {
    await connectAndGoLive();
    role = 'CASHIER';
    const r = await post({ action: 'emit', tenantId: TENANT, orderId: ORDER, cpf: '529.982.247-25' });
    expect(r.status).toBe(200);
    const d = r.body.document;
    expect(d.status).toBe('authorized');
    expect(d.cpf_masked).toBe('***.982.247-**');
    expect(d.cpf).toBeUndefined();
    expect(d.xml_url).toMatch(/^https:\/\/homologacao\.focusnfe\.com\.br\/arquivos_development\//);
    expect(d.qrcode_url).toContain('qrcode');
    const p = focus.calls.find(c => c.method === 'POST')!.body;
    expect(p.cpf_destinatario).toBe('52998224725');
    expect(p.cnpj_emitente).toBe('12345678000195');
    expect(p.data_emissao).toBe('2026-12-07T12:00:00-03:00');
    expect(p.formas_pagamento).toEqual([{ forma_pagamento: '03', valor_pagamento: 30, tipo_integracao: '2' }]);
    expect(p.items.map((i: any) => i.valor_desconto)).toEqual([1.64, 1.36]);
    expect(p.items[0]).toMatchObject({ codigo_ncm: '22030000', cest: '0302100', cfop: '5405', icms_situacao_tributaria: '500', quantidade_comercial: 3, valor_unitario_comercial: 6, valor_bruto: 18 });
    expect(p.items[1]).toMatchObject({ descricao: 'X-Salada', cfop: '5102', icms_situacao_tributaria: '102', pis_situacao_tributaria: '49' });
  });
  it('não emite duas notas para a mesma venda', async () => {
    await connectAndGoLive();
    const a = await post({ action: 'emit', tenantId: TENANT, orderId: ORDER });
    const b = await post({ action: 'emit', tenantId: TENANT, orderId: ORDER });
    expect(b.body.reused).toBe(true); expect(b.body.document.id).toBe(a.body.document.id);
    expect(focus.calls.filter(c => c.method === 'POST')).toHaveLength(1);
  });
  it('Pix pendente: pede confirmação antes de emitir', async () => {
    await connectAndGoLive();
    const r = await post({ action: 'emit', tenantId: TENANT, orderId: ORDER_PIX });
    expect(r.status).toBe(409); expect(r.body.code).toBe('PAYMENT_PENDING');
  });
  it('CPF inválido é recusado antes de qualquer envio', async () => {
    await connectAndGoLive();
    const r = await post({ action: 'emit', tenantId: TENANT, orderId: ORDER, cpf: '111.111.111-11' });
    expect(r.status).toBe(400); expect(focus.calls.some(c => c.method === 'POST')).toBe(false);
  });
  it('dados fiscais faltando bloqueiam a emissão e dizem o que falta', async () => {
    await connectAndGoLive();
    setup({ live_enabled: true });
    role = 'OWNER';
    await post({ action: 'save_token', tenantId: TENANT, environment: 'homologacao', token: 'HOMOLOGTOKEN123456' });
    const fiscal = await mem.store.productFiscal(TENANT, [P2]);
    delete (fiscal[P2] as any).ncm; delete (fiscal[P2] as any).cfop;
    const r = await post({ action: 'emit', tenantId: TENANT, orderId: ORDER });
    expect(r.body.document.status).toBe('rejected');
    expect(r.body.document.friendly_message).toBe('X-Salada: falta NCM e CFOP');
    expect(focus.calls.some(c => c.method === 'POST')).toBe(false);
  });
  it('produção usa a URL e o token de produção', async () => {
    await connectAndGoLive('producao');
    const r = await post({ action: 'emit', tenantId: TENANT, orderId: ORDER });
    expect(r.body.document.environment).toBe('producao');
    const call = focus.calls.find(c => c.method === 'POST')!;
    expect(call.url).toMatch(/^https:\/\/api\.focusnfe\.com\.br\/v2\/nfce\?ref=dcv-/);
    expect(call.auth).toBe('Basic ' + btoa('PRODTOKEN987654321:'));
    expect(call.body.items[0].descricao).toBe('Cerveja Lata 350ml');
  });
});

describe('fiscal-nfce: queda da Sefaz/Focus — a venda nunca se perde', () => {
  it('sem resposta: fila, reenvio com a mesma referência e sem duplicar', async () => {
    setup({}, { nextEmit: ['down'] });
    await connectAndGoLive();
    const r = await post({ action: 'emit', tenantId: TENANT, orderId: ORDER });
    expect(r.status).toBe(200);
    expect(r.body.document.status).toBe('queued');
    expect(r.body.document.friendly_message).toContain('venda está salva');
    const ref = r.body.document.ref;
    // Antes do horário de reenvio a fila não pega a nota
    expect((await post({ action: 'retry_queue', tenantId: TENANT })).body.processed).toBe(0);
    clock = new Date(clock.getTime() + 31_000);
    mem.state.docs.get(r.body.document.id)!.next_attempt_at = new Date(Date.now() - 1000).toISOString();
    const retry = await post({ action: 'retry_queue', tenantId: TENANT });
    expect(retry.body.results).toEqual([{ id: r.body.document.id, status: 'authorized' }]);
    const posts = focus.calls.filter(c => c.method === 'POST');
    expect(posts).toHaveLength(2);
    expect(posts.every(c => c.url.endsWith(`ref=${ref}`))).toBe(true);
    expect(focus.calls.some(c => c.method === 'GET' && c.url.endsWith(`/v2/nfce/${ref}`))).toBe(true);
  });
  it('timeout que chegou na Focus: consulta antes e não reenvia', async () => {
    setup({}, { nextEmit: ['timeout'] });
    await connectAndGoLive();
    const r = await post({ action: 'emit', tenantId: TENANT, orderId: ORDER });
    expect(r.body.document.status).toBe('queued');
    // A Focus autorizou "por trás" (a resposta se perdeu)
    focus.notes.set(r.body.document.ref, { status: 'autorizado', status_sefaz: '100', chave_nfe: 'NFe' + '3'.repeat(44), numero: '7', serie: '1', caminho_danfe: '/d.html', caminho_xml_nota_fiscal: '/x.xml' });
    mem.state.docs.get(r.body.document.id)!.next_attempt_at = null;
    const s = await post({ action: 'status', tenantId: TENANT, documentId: r.body.document.id });
    expect(s.body.document.status).toBe('authorized');
    expect(focus.calls.filter(c => c.method === 'POST')).toHaveLength(1);
  });
  it('HTTP 500 da Focus também vai para a fila', async () => {
    setup({}, { nextEmit: ['http500'] });
    await connectAndGoLive();
    const r = await post({ action: 'emit', tenantId: TENANT, orderId: ORDER });
    expect(r.body.document.status).toBe('queued');
    expect(r.body.document.last_error_code).toBe('UNAVAILABLE_http_500');
  });
  it('contingência offline da Focus é mostrada como autorizada com aviso', async () => {
    setup({}, { nextEmit: ['contingency'] });
    await connectAndGoLive();
    const r = await post({ action: 'emit', tenantId: TENANT, orderId: ORDER });
    expect(r.body.document.status).toBe('authorized');
    expect(r.body.document.contingency).toBe(true);
    expect(r.body.document.friendly_message).toContain('contingência');
  });
  it('rejeição temporária (704, horário atrasado) volta para a fila', async () => {
    setup({}, { nextEmit: ['late'] });
    await connectAndGoLive();
    const r = await post({ action: 'emit', tenantId: TENANT, orderId: ORDER });
    expect(r.body.document.status).toBe('queued');
  });
  it('rejeição definitiva (NCM inexistente) explica o que corrigir', async () => {
    setup({}, { nextEmit: ['reject_ncm'] });
    await connectAndGoLive();
    const r = await post({ action: 'emit', tenantId: TENANT, orderId: ORDER });
    expect(r.body.document.status).toBe('rejected');
    expect(r.body.document.friendly_message).toContain('NCM');
    expect(r.body.document.mensagem_sefaz).toBe('Rejeição: Informado NCM inexistente');
  });
  it('cron com a service key processa a fila de todas as lojas', async () => {
    setup({}, { nextEmit: ['down'] });
    await connectAndGoLive();
    const r = await post({ action: 'emit', tenantId: TENANT, orderId: ORDER });
    mem.state.docs.get(r.body.document.id)!.next_attempt_at = null;
    const cron = await post({ action: 'retry_queue' }, 'service-key');
    expect(cron.status).toBe(200); expect(cron.body.processed).toBe(1);
  });
});

describe('fiscal-nfce: cancelamento (até 30 minutos)', () => {
  it('cancela com justificativa e guarda o XML de cancelamento', async () => {
    await connectAndGoLive();
    const r = await post({ action: 'emit', tenantId: TENANT, orderId: ORDER });
    role = 'CASHIER';
    const short = await post({ action: 'cancel', tenantId: TENANT, documentId: r.body.document.id, reason: 'erro' });
    expect(short.status).toBe(400);
    clock = new Date(clock.getTime() + 10 * 60_000);
    const c = await post({ action: 'cancel', tenantId: TENANT, documentId: r.body.document.id, reason: 'Cliente desistiu da compra no caixa' });
    expect(c.status).toBe(200);
    expect(c.body.document.status).toBe('cancelled');
    expect(c.body.document.cancel_xml_url).toMatch(/-can\.xml$/);
    const del = focus.calls.find(x => x.method === 'DELETE')!;
    expect(del.body).toEqual({ justificativa: 'Cliente desistiu da compra no caixa' });
  });
  it('depois de 30 minutos não cancela', async () => {
    await connectAndGoLive();
    const r = await post({ action: 'emit', tenantId: TENANT, orderId: ORDER });
    clock = new Date(clock.getTime() + 31 * 60_000);
    const c = await post({ action: 'cancel', tenantId: TENANT, documentId: r.body.document.id, reason: 'Cliente desistiu da compra no caixa' });
    expect(c.status).toBe(409); expect(c.body.code).toBe('CANCEL_WINDOW');
    expect(focus.calls.some(x => x.method === 'DELETE')).toBe(false);
  });
});
