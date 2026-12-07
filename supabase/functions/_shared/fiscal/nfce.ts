// Monta o JSON da NFC-e no formato da API da Focus NFe (POST /v2/nfce?ref=...).
// Campos conforme https://doc.focusnfe.com.br/reference/emitir_nfce (NFCeRequest / ItemNFCe / FormaPagamentoNFCe).
import type { FiscalEnvironment, ProductFiscalData, RegimeTributario } from './types.ts';
import { issuesSentence, onlyDigits, productFiscalIssues } from './validation.ts';

export interface SaleItem { product_id: string | null; product_name: string; quantity: number; unit_price: number; total_price: number; unit?: string | null; sku?: string | null }
export interface SaleOrder { id: string; total_amount: number; discount?: number | null; delivery_fee?: number | null; payment_method: 'PIX' | 'CASH' | 'CREDIT_CARD' | 'DEBIT_CARD' | string }
export interface EmitterInfo { cnpj: string; regime_tributario: RegimeTributario | null }
export interface BuildInput {
  order: SaleOrder; items: SaleItem[]; fiscal: Record<string, ProductFiscalData | undefined>; emitter: EmitterInfo;
  environment: FiscalEnvironment; cpf?: string | null; now?: Date;
}
export type BuildResult = { ok: true; payload: Record<string, unknown>; total: number } | { ok: false; problems: string[] };

export const HOMOLOG_ITEM_DESCRIPTION = 'NOTA FISCAL EMITIDA EM AMBIENTE DE HOMOLOGACAO - SEM VALOR FISCAL';
/** Formas de pagamento da NFC-e (tPag). 17 = PIX (NT 2020.006). */
export const PAYMENT_CODES: Record<string, string> = { CASH: '01', CREDIT_CARD: '03', DEBIT_CARD: '04', PIX: '17' };

const round2 = (n: number) => Math.round((n + Number.EPSILON) * 100) / 100;
/** Horário de Brasília (sem horário de verão desde 2019), no formato que a Sefaz aceita. */
export function brasiliaIso(now = new Date()): string {
  return new Date(now.getTime() - 3 * 3600_000).toISOString().slice(0, 19) + '-03:00';
}

export function buildNfcePayload(input: BuildInput): BuildResult {
  const { order, items, fiscal, emitter, environment } = input;
  const problems: string[] = [];
  const cnpj = onlyDigits(emitter.cnpj);
  if (cnpj.length !== 14) problems.push('Informe o CNPJ da loja no passo a passo da nota fiscal.');
  if (!items.length) problems.push('A venda não tem itens.');
  if (Number(order.delivery_fee || 0) > 0) problems.push('Pedidos com taxa de entrega ainda não emitem NFC-e pelo caixa.');
  const tPag = PAYMENT_CODES[order.payment_method];
  if (!tPag) problems.push('Forma de pagamento sem código fiscal.');
  const cpf = input.cpf ? onlyDigits(input.cpf) : '';
  for (const item of items) {
    if (!item.product_id) { problems.push(`${item.product_name}: item avulso sem cadastro fiscal`); continue; }
    const issues = productFiscalIssues(fiscal[item.product_id], emitter.regime_tributario);
    if (issues.length) problems.push(issuesSentence(item.product_name, issues));
  }
  if (problems.length) return { ok: false, problems: [...new Set(problems)] };

  const gross = items.map(i => round2(Number(i.total_price) || Number(i.unit_price) * Number(i.quantity)));
  const grossTotal = round2(gross.reduce((a, b) => a + b, 0));
  const discount = Math.min(round2(Number(order.discount || 0)), grossTotal);
  // Desconto do cupom rateado pelos itens; o último item absorve o centavo da divisão.
  let left = discount;
  const discounts = gross.map((g, idx) => {
    if (idx === gross.length - 1) return round2(left);
    const d = grossTotal > 0 ? round2((discount * g) / grossTotal) : 0;
    left = round2(left - d);
    return d;
  });
  const total = round2(grossTotal - discount);
  const simples = emitter.regime_tributario !== 3;

  const nfceItems = items.map((item, idx) => {
    const f = fiscal[item.product_id!]!;
    const qty = Number(item.quantity);
    const unitPrice = qty > 0 ? Number((gross[idx] / qty).toFixed(10)) : gross[idx];
    const unidade = String(f.unidade || item.unit || 'UN').toUpperCase().slice(0, 6);
    const cst = onlyDigits(f.icms_cst);
    const base = round2(gross[idx] - discounts[idx]);
    const row: Record<string, unknown> = {
      numero_item: String(idx + 1),
      codigo_produto: (item.sku || item.product_id!.replace(/-/g, '').slice(0, 12)).slice(0, 60),
      descricao: environment === 'homologacao' && idx === 0 ? HOMOLOG_ITEM_DESCRIPTION : item.product_name.slice(0, 120),
      codigo_ncm: onlyDigits(f.ncm),
      cfop: onlyDigits(f.cfop),
      unidade_comercial: unidade,
      quantidade_comercial: qty,
      valor_unitario_comercial: unitPrice,
      unidade_tributavel: unidade,
      quantidade_tributavel: qty,
      valor_unitario_tributavel: unitPrice,
      valor_bruto: gross[idx],
      icms_origem: String(Number(f.origem)),
      icms_situacao_tributaria: cst,
      pis_situacao_tributaria: onlyDigits(f.pis_cst) || (simples ? '49' : undefined),
      cofins_situacao_tributaria: onlyDigits(f.cofins_cst) || (simples ? '49' : undefined),
    };
    if (discounts[idx] > 0) row.valor_desconto = discounts[idx];
    if (onlyDigits(f.cest)) row.cest = onlyDigits(f.cest);
    if (!simples && cst === '00') {
      const aliq = Number(f.aliquota_icms);
      row.icms_modalidade_base_calculo = '3';
      row.icms_base_calculo = base;
      row.icms_aliquota = aliq;
      row.icms_valor = round2((base * aliq) / 100);
    }
    for (const tax of ['pis', 'cofins'] as const) {
      const code = String(row[`${tax}_situacao_tributaria`] ?? '');
      const aliq = Number(f[`aliquota_${tax}`]);
      if ((code === '01' || code === '02') && aliq > 0) {
        row[`${tax}_base_calculo`] = base;
        row[`${tax}_aliquota_porcentual`] = aliq;
        row[`${tax}_valor`] = round2((base * aliq) / 100);
      }
    }
    for (const k of Object.keys(row)) if (row[k] === undefined) delete row[k];
    return row;
  });

  const payment: Record<string, unknown> = { forma_pagamento: tPag, valor_pagamento: total };
  if (tPag === '03' || tPag === '04') payment.tipo_integracao = '2';
  const payload: Record<string, unknown> = {
    cnpj_emitente: cnpj,
    data_emissao: brasiliaIso(input.now),
    natureza_operacao: 'VENDA AO CONSUMIDOR',
    presenca_comprador: '1',
    modalidade_frete: '9',
    local_destino: '1',
    items: nfceItems,
    formas_pagamento: [payment],
  };
  if (cpf) payload.cpf_destinatario = cpf;
  return { ok: true, payload, total };
}

/** Referência única por nota (a Focus usa para consultar/cancelar e para não duplicar). */
export function newFiscalRef(kind: 'sale' | 'test', randomHex: string): string {
  return `dc${kind === 'test' ? 't' : 'v'}-${randomHex.slice(0, 20)}`;
}
