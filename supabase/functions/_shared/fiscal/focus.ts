// Cliente mínimo da API Focus NFe v2 para NFC-e. Autenticação: HTTP Basic com o token como usuário e senha vazia.
// Referência: https://doc.focusnfe.com.br/reference/autenticacao · /reference/emitir_nfce · /consultar_nfce · /cancelar_nfce
import type { FiscalEnvironment } from './types.ts';

export const FOCUS_BASE: Record<FiscalEnvironment, string> = {
  homologacao: 'https://homologacao.focusnfe.com.br',
  producao: 'https://api.focusnfe.com.br',
};

export interface FocusNfce {
  status?: string; status_sefaz?: string; mensagem_sefaz?: string; chave_nfe?: string; numero?: string; serie?: string;
  caminho_xml_nota_fiscal?: string; caminho_danfe?: string; caminho_xml_cancelamento?: string; qrcode_url?: string; url_consulta_nf?: string;
  contingencia_offline?: boolean; contingencia_offline_efetivada?: boolean; codigo?: string; mensagem?: string;
}
export type FocusOutcome =
  | { kind: 'authorized'; body: FocusNfce }
  | { kind: 'rejected'; body: FocusNfce }
  | { kind: 'cancelled'; body: FocusNfce }
  | { kind: 'processing'; body: FocusNfce }
  | { kind: 'not_found' }
  | { kind: 'invalid_token'; httpStatus: number }
  | { kind: 'already_processed'; body: FocusNfce }
  | { kind: 'pending_operation'; body: FocusNfce }
  | { kind: 'invalid_request'; body: FocusNfce; httpStatus: number }
  | { kind: 'unavailable'; reason: string };

export type FetchLike = (url: string, init: { method: string; headers: Record<string, string>; body?: string; signal?: AbortSignal }) => Promise<{ status: number; text(): Promise<string> }>;

const basic = (token: string) => 'Basic ' + btoa(`${token}:`);

export class FocusClient {
  constructor(private fetchImpl: FetchLike, private env: FiscalEnvironment, private token: string, private timeoutMs = 25_000) {}

  get base() { return FOCUS_BASE[this.env]; }
  /** Caminhos da Focus vêm relativos ("/arquivos/..."): vira URL absoluta https. */
  absolute(path?: string | null): string | null {
    if (!path) return null;
    if (/^https:\/\//.test(path)) return path;
    if (/^http:\/\//.test(path)) return path.replace(/^http:/, 'https:');
    return this.base + (path.startsWith('/') ? path : `/${path}`);
  }

  private async call(method: string, path: string, body?: unknown): Promise<{ status: number; json: FocusNfce } | { error: string }> {
    const ctrl = typeof AbortController !== 'undefined' ? new AbortController() : undefined;
    const timer = ctrl ? setTimeout(() => ctrl.abort(), this.timeoutMs) : undefined;
    try {
      const res = await this.fetchImpl(this.base + path, {
        method, signal: ctrl?.signal,
        headers: { Authorization: basic(this.token), 'Content-Type': 'application/json', Accept: 'application/json' },
        body: body === undefined ? undefined : JSON.stringify(body),
      });
      const text = await res.text();
      let json: FocusNfce = {};
      try { json = text ? JSON.parse(text) : {}; } catch { json = { mensagem: text.slice(0, 200) }; }
      return { status: res.status, json };
    } catch (e) {
      return { error: (e as Error)?.name === 'AbortError' ? 'timeout' : 'network' };
    } finally {
      if (timer) clearTimeout(timer);
    }
  }

  private classify(r: { status: number; json: FocusNfce } | { error: string }): FocusOutcome {
    if ('error' in r) return { kind: 'unavailable', reason: r.error };
    const { status, json } = r;
    if (status === 401 || status === 403) return { kind: 'invalid_token', httpStatus: status };
    if (status === 404) return { kind: 'not_found' };
    if (status >= 500 || status === 429 || status === 408) return { kind: 'unavailable', reason: `http_${status}` };
    if (status === 422 && json.codigo === 'already_processed') return { kind: 'already_processed', body: json };
    if (status === 422 && json.codigo === 'pending_operation') return { kind: 'pending_operation', body: json };
    if (status >= 400) return { kind: 'invalid_request', body: json, httpStatus: status };
    switch (json.status) {
      case 'autorizado': return { kind: 'authorized', body: json };
      case 'cancelado': return { kind: 'cancelled', body: json };
      case 'erro_autorizacao': case 'denegado': return { kind: 'rejected', body: json };
      case 'processando_autorizacao': return { kind: 'processing', body: json };
      default: return { kind: 'unavailable', reason: 'unexpected_response' };
    }
  }

  async emit(ref: string, payload: Record<string, unknown>): Promise<FocusOutcome> {
    return this.classify(await this.call('POST', `/v2/nfce?ref=${encodeURIComponent(ref)}`, payload));
  }
  async get(ref: string): Promise<FocusOutcome> {
    return this.classify(await this.call('GET', `/v2/nfce/${encodeURIComponent(ref)}`));
  }
  async cancel(ref: string, justificativa: string): Promise<FocusOutcome | { kind: 'cancel_failed'; body: FocusNfce }> {
    const r = await this.call('DELETE', `/v2/nfce/${encodeURIComponent(ref)}`, { justificativa });
    if (!('error' in r) && r.status === 200 && r.json.status === 'erro_cancelamento') return { kind: 'cancel_failed', body: r.json };
    return this.classify(r);
  }
  /**
   * Confere se o token é aceito sem emitir nada: consulta uma referência que não existe.
   * 404 = token aceito; 401/403 = token recusado.
   */
  async ping(): Promise<'ok' | 'invalid' | 'unavailable'> {
    const r = await this.get(`dc-ping-${Date.now().toString(36)}`);
    if (r.kind === 'not_found' || r.kind === 'authorized' || r.kind === 'rejected') return 'ok';
    if (r.kind === 'invalid_token') return 'invalid';
    return 'unavailable';
  }
}
