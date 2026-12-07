// Validação de dados fiscais em português simples. Usada no painel (avisos) e na Edge Function (bloqueio da emissão).
import type { ProductFiscalData, RegimeTributario } from './types.ts';

export const onlyDigits = (v: unknown) => String(v ?? '').replace(/\D/g, '');

export function isValidCpf(value: unknown): boolean {
  const cpf = onlyDigits(value);
  if (cpf.length !== 11 || /^(\d)\1{10}$/.test(cpf)) return false;
  for (const len of [9, 10]) {
    let sum = 0;
    for (let i = 0; i < len; i++) sum += Number(cpf[i]) * (len + 1 - i);
    const digit = ((sum * 10) % 11) % 10;
    if (digit !== Number(cpf[len])) return false;
  }
  return true;
}

export function isValidCnpj(value: unknown): boolean {
  const cnpj = onlyDigits(value);
  if (cnpj.length !== 14 || /^(\d)\1{13}$/.test(cnpj)) return false;
  const calc = (len: number) => {
    const weights = len === 12 ? [5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2] : [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];
    const sum = weights.reduce((acc, w, i) => acc + Number(cnpj[i]) * w, 0);
    const r = sum % 11;
    return r < 2 ? 0 : 11 - r;
  };
  return calc(12) === Number(cnpj[12]) && calc(13) === Number(cnpj[13]);
}

export const formatCpf = (v: unknown) => onlyDigits(v).slice(0, 11).replace(/(\d{3})(\d)/, '$1.$2').replace(/(\d{3})(\d)/, '$1.$2').replace(/(\d{3})(\d{1,2})$/, '$1-$2');
export const formatCnpj = (v: unknown) => onlyDigits(v).slice(0, 14)
  .replace(/^(\d{2})(\d)/, '$1.$2').replace(/^(\d{2})\.(\d{3})(\d)/, '$1.$2.$3').replace(/\.(\d{3})(\d)/, '.$1/$2').replace(/(\d{4})(\d)/, '$1-$2');
export const formatNcm = (v: unknown) => onlyDigits(v).slice(0, 8).replace(/^(\d{4})(\d)/, '$1.$2').replace(/^(\d{4})\.(\d{2})(\d)/, '$1.$2.$3');

/** Simples Nacional e MEI usam CSOSN (3 dígitos); Regime Normal usa CST (2 dígitos). */
export const usesCsosn = (regime: RegimeTributario | null | undefined) => regime !== 3;
/** Códigos com substituição tributária: o CEST passa a ser obrigatório. */
export const ST_CODES = new Set(['201', '202', '203', '500', '10', '30', '60', '70']);

export const CSOSN_OPTIONS = [
  { code: '102', label: '102 — Tributada pelo Simples, sem crédito (mais comum)' },
  { code: '500', label: '500 — Imposto já recolhido antes (substituição tributária)' },
  { code: '103', label: '103 — Isenta no Simples para a faixa de receita' },
  { code: '300', label: '300 — Imune' },
  { code: '400', label: '400 — Não tributada' },
  { code: '900', label: '900 — Outros' },
] as const;
export const CST_OPTIONS = [
  { code: '00', label: '00 — Tributada integralmente' },
  { code: '60', label: '60 — ICMS já cobrado antes (substituição tributária)' },
  { code: '40', label: '40 — Isenta' },
  { code: '41', label: '41 — Não tributada' },
  { code: '20', label: '20 — Com redução de base de cálculo' },
  { code: '90', label: '90 — Outros' },
] as const;
export const ORIGEM_OPTIONS = [
  { code: 0, label: '0 — Nacional' },
  { code: 1, label: '1 — Importado direto' },
  { code: 2, label: '2 — Importado comprado no Brasil' },
  { code: 3, label: '3 — Nacional com mais de 40% importado' },
  { code: 4, label: '4 — Nacional (processo produtivo básico)' },
  { code: 5, label: '5 — Nacional com até 40% importado' },
  { code: 6, label: '6 — Importado sem similar nacional (direto)' },
  { code: 7, label: '7 — Importado sem similar nacional (no Brasil)' },
  { code: 8, label: '8 — Nacional com mais de 70% importado' },
] as const;
export const UNIDADE_OPTIONS = ['UN', 'KG', 'G', 'LT', 'ML', 'CX', 'PCT', 'DZ', 'PC', 'GF', 'LATA', 'M'] as const;

export interface FiscalIssue { field: keyof ProductFiscalData; message: string }

/** O que falta para um produto sair na nota. Lista vazia = pronto. */
export function productFiscalIssues(data: ProductFiscalData | null | undefined, regime: RegimeTributario | null | undefined): FiscalIssue[] {
  const d = data || {};
  const issues: FiscalIssue[] = [];
  const ncm = onlyDigits(d.ncm);
  if (ncm.length !== 8) issues.push({ field: 'ncm', message: ncm ? 'NCM precisa ter 8 números' : 'Falta o NCM (tipo do produto)' });
  const cfop = onlyDigits(d.cfop);
  if (cfop.length !== 4) issues.push({ field: 'cfop', message: 'Falta o CFOP (tipo da venda)' });
  else if (!cfop.startsWith('5')) issues.push({ field: 'cfop', message: 'Na venda no balcão o CFOP começa com 5 (ex.: 5102 ou 5405)' });
  const cst = onlyDigits(d.icms_cst);
  if (usesCsosn(regime)) {
    if (cst.length !== 3) issues.push({ field: 'icms_cst', message: cst.length === 2 ? 'Simples Nacional usa CSOSN de 3 números (ex.: 102)' : 'Falta o CSOSN (tributação do ICMS)' });
  } else if (cst.length !== 2) {
    issues.push({ field: 'icms_cst', message: cst.length === 3 ? 'Regime Normal usa CST de 2 números (ex.: 00)' : 'Falta o CST do ICMS' });
  }
  const origem = d.origem === '' || d.origem === null || d.origem === undefined ? NaN : Number(d.origem);
  if (!Number.isInteger(origem) || origem < 0 || origem > 8) issues.push({ field: 'origem', message: 'Falta a origem da mercadoria' });
  if (!String(d.unidade ?? '').trim()) issues.push({ field: 'unidade', message: 'Falta a unidade (UN, KG, LT...)' });
  const cest = onlyDigits(d.cest);
  if (cest && cest.length !== 7) issues.push({ field: 'cest', message: 'CEST precisa ter 7 números' });
  else if (!cest && ST_CODES.has(cst)) issues.push({ field: 'cest', message: 'Produto com substituição tributária precisa do CEST' });
  if (regime === 3) {
    if (cst === '00' && !(Number(d.aliquota_icms) > 0)) issues.push({ field: 'aliquota_icms', message: 'Informe a alíquota do ICMS' });
    if (onlyDigits(d.pis_cst).length !== 2) issues.push({ field: 'pis_cst', message: 'Regime Normal: informe o CST do PIS' });
    if (onlyDigits(d.cofins_cst).length !== 2) issues.push({ field: 'cofins_cst', message: 'Regime Normal: informe o CST do COFINS' });
  }
  return issues;
}

export const isProductFiscalReady = (data: ProductFiscalData | null | undefined, regime: RegimeTributario | null | undefined) =>
  productFiscalIssues(data, regime).length === 0;

/** Frase única para o caixa: "Cerveja Lata: falta NCM e CFOP". */
export function issuesSentence(productName: string, issues: FiscalIssue[]): string {
  const short: Record<string, string> = { ncm: 'NCM', cfop: 'CFOP', icms_cst: 'tributação (CSOSN/CST)', origem: 'origem', unidade: 'unidade', cest: 'CEST', aliquota_icms: 'alíquota de ICMS', pis_cst: 'CST do PIS', cofins_cst: 'CST do COFINS' };
  const names = [...new Set(issues.map(i => short[i.field] || i.field))];
  const list = names.length > 1 ? `${names.slice(0, -1).join(', ')} e ${names[names.length - 1]}` : names[0];
  return `${productName}: falta ${list}`;
}
