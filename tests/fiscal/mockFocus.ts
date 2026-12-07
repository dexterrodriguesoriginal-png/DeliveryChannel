// Dublê da API Focus NFe v2 (NFC-e) para testes. Segue os formatos documentados em doc.focusnfe.com.br:
// POST /v2/nfce?ref= (síncrono: autorizado | erro_autorizacao), GET /v2/nfce/{ref}, DELETE /v2/nfce/{ref} {justificativa}.
import type { FetchLike } from '../../supabase/functions/_shared/fiscal/focus';

export interface MockFocusOptions {
  tokens?: Record<string, 'homologacao' | 'producao'>;
  /** Força a próxima resposta de emissão. */
  nextEmit?: Array<'authorize' | 'reject_ncm' | 'reject_cert' | 'down' | 'timeout' | 'contingency' | 'http500' | 'csc' | 'late'>;
}

export function createMockFocus(opts: MockFocusOptions = {}) {
  const tokens = opts.tokens || { HOMOLOGTOKEN123456: 'homologacao', PRODTOKEN987654321: 'producao' };
  const notes = new Map<string, any>();
  const calls: Array<{ method: string; url: string; body?: any; auth: string }> = [];
  const queue = [...(opts.nextEmit || [])];
  let seq = 100;

  const fetchImpl: FetchLike = async (url, init) => {
    const u = new URL(url);
    const auth = init.headers.Authorization || '';
    const token = atob(auth.replace(/^Basic /, '')).replace(/:$/, '');
    const body = init.body ? JSON.parse(init.body) : undefined;
    calls.push({ method: init.method, url, body, auth });
    const env = u.hostname.startsWith('homologacao') ? 'homologacao' : 'producao';
    const respond = (status: number, json: unknown) => ({ status, text: async () => JSON.stringify(json) });
    if (tokens[token] !== env) return respond(401, { codigo: 'nao_autorizado', mensagem: 'Token inválido' });
    const m = u.pathname.match(/^\/v2\/nfce(?:\/([^/]+))?$/);
    if (!m) return respond(404, { codigo: 'nao_encontrado' });
    const ref = m[1] ? decodeURIComponent(m[1]) : u.searchParams.get('ref')!;
    if (init.method === 'GET') return notes.has(ref) ? respond(200, notes.get(ref)) : respond(404, { codigo: 'nao_encontrado', mensagem: 'Nota fiscal não encontrada' });
    if (init.method === 'DELETE') {
      const n = notes.get(ref);
      if (!n) return respond(404, { codigo: 'nao_encontrado' });
      if (n.status === 'cancelado') return respond(422, { codigo: 'already_processed', mensagem: 'A nota fiscal foi cancelada' });
      if (n.status !== 'autorizado') return respond(422, { codigo: 'nfe_nao_autorizada', mensagem: 'Nota fiscal não autorizada' });
      const j = String(body?.justificativa || '');
      if (j.length < 15 || j.length > 255) return respond(400, { codigo: 'requisicao_invalida', mensagem: 'Parâmetro "justificativa" deve ter entre 15 e 255 caracteres' });
      n.status = 'cancelado'; n.caminho_xml_cancelamento = `/arquivos_development/${n.cnpj_emitente}/XMLs/${n.chave_nfe.slice(3)}-can.xml`;
      return respond(200, { status: 'cancelado', status_sefaz: '135', mensagem_sefaz: 'Evento registrado e vinculado a NFC-e', caminho_xml_cancelamento: n.caminho_xml_cancelamento });
    }
    // POST
    if (notes.get(ref)?.status === 'autorizado') return respond(422, { codigo: 'already_processed', mensagem: 'A nota fiscal já foi autorizada' });
    for (const k of ['cnpj_emitente', 'data_emissao', 'presenca_comprador', 'modalidade_frete', 'local_destino', 'items', 'formas_pagamento']) {
      if (body?.[k] === undefined) return respond(422, { codigo: 'erro_validacao_schema', mensagem: `${k} não pode ser vazio` });
    }
    const mode = queue.shift() || 'authorize';
    if (mode === 'down') throw new TypeError('fetch failed');
    if (mode === 'timeout') { const e = new Error('aborted'); e.name = 'AbortError'; throw e; }
    if (mode === 'http500') return respond(500, { mensagem: 'erro interno' });
    if (mode === 'reject_ncm' || mode === 'reject_cert' || mode === 'csc' || mode === 'late') {
      const [code, msg] = mode === 'reject_ncm' ? ['778', 'Rejeição: Informado NCM inexistente'] : mode === 'reject_cert' ? ['281', 'Rejeição: Certificado Transmissor Data Validade'] : mode === 'late' ? ['704', 'Rejeição: NFC-e com Data-Hora de emissão atrasada'] : ['', 'Código CSC não configurado.'];
      const n = { cnpj_emitente: body.cnpj_emitente, ref, status: 'erro_autorizacao', status_sefaz: code, mensagem_sefaz: msg };
      notes.set(ref, n);
      return respond(201, n);
    }
    const numero = String(seq++);
    const chave = 'NFe' + ('3526121234567800019565001' + numero.padStart(9, '0') + '1' + '12345678').slice(0, 44).padEnd(44, '0');
    const n: any = {
      cnpj_emitente: body.cnpj_emitente, ref, status: 'autorizado', status_sefaz: '100', mensagem_sefaz: 'Autorizado o uso da NF-e',
      chave_nfe: chave, numero, serie: '1',
      caminho_xml_nota_fiscal: `/arquivos_development/${body.cnpj_emitente}/202612/XMLs/${chave.slice(3)}-nfe.xml`,
      caminho_danfe: `/notas_fiscais_consumidor/${chave}.html`,
      qrcode_url: `https://www.homologacao.nfce.fazenda.sp.gov.br/qrcode?p=${chave.slice(3)}|2|2|1|ABC`,
      url_consulta_nf: 'https://www.homologacao.nfce.fazenda.sp.gov.br/consulta',
      _payload: body,
    };
    if (mode === 'contingency') { n.contingencia_offline = true; n.contingencia_offline_efetivada = false; }
    notes.set(ref, n);
    const { _payload, ...pub } = n;
    return respond(201, pub);
  };
  return { fetch: fetchImpl, notes, calls, queue };
}
