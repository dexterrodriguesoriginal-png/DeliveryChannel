import fs from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { formatCnpj, formatCpf, isValidCnpj, isValidCpf, issuesSentence, productFiscalIssues } from '../../supabase/functions/_shared/fiscal/validation';
import { CURATED_NCM, quickNcmGuess, searchNcm, type NcmTable } from '../../supabase/functions/_shared/fiscal/ncm';
import { FISCAL_TEMPLATES, suggestTemplate, templateValues } from '../../supabase/functions/_shared/fiscal/templates';
import { friendlyReason } from '../../supabase/functions/_shared/fiscal/messages';
import { brasiliaIso, buildNfcePayload } from '../../supabase/functions/_shared/fiscal/nfce';
import { FocusClient } from '../../supabase/functions/_shared/fiscal/focus';

const table = JSON.parse(fs.readFileSync(path.resolve(__dirname, '../../public/fiscal/ncm.json'), 'utf8')) as NcmTable;
const codes = new Set(table.n.map(([c]) => c));

describe('tabela NCM oficial', () => {
  it('é a tabela vigente do Siscomex, com mais de 10 mil códigos de 8 dígitos', () => {
    expect(table.meta.fonte).toContain('Siscomex');
    expect(table.n.length).toBeGreaterThan(10000);
    expect(table.n.every(([c]) => /^\d{8}$/.test(c))).toBe(true);
  });
  it('todo NCM curado e de modelo existe na tabela oficial', () => {
    for (const c of CURATED_NCM) expect(codes.has(c.code), c.code).toBe(true);
    for (const t of FISCAL_TEMPLATES) for (const v of [t.simples, t.normal]) if (v.ncm) expect(codes.has(v.ncm), `${t.key} ${v.ncm}`).toBe(true);
  });
  it('sugere pelo nome do produto', () => {
    expect(quickNcmGuess('Cerveja Heineken Long Neck 330ml')?.code).toBe('22030000');
    expect(quickNcmGuess('Coca-Cola Lata 350ml')?.code).toBe('22021000');
    expect(quickNcmGuess('Cachaça 51 965ml')?.code).toBe('22084000');
    expect(quickNcmGuess('Aguardente de cana')?.code).toBe('22084000');
    expect(quickNcmGuess('X-Tudo')?.code).toBe('21069090');
    expect(quickNcmGuess('Parafuso sextavado')).toBeNull();
    expect(searchNcm(table, 'cerveja')[0]).toMatchObject({ code: '22030000', curated: true });
    expect(searchNcm(table, 'parafuso').length).toBeGreaterThan(0);
    expect(searchNcm(table, '2203').map(h => h.code)).toContain('22030000');
    expect(searchNcm(table, '2203.00.00')[0].code).toBe('22030000');
  });
});

describe('validação fiscal', () => {
  it('CPF e CNPJ com dígito verificador', () => {
    expect(isValidCpf('529.982.247-25')).toBe(true);
    expect(isValidCpf('529.982.247-24')).toBe(false);
    expect(isValidCpf('111.111.111-11')).toBe(false);
    expect(isValidCnpj('11.222.333/0001-81')).toBe(true);
    expect(isValidCnpj('11.222.333/0001-80')).toBe(false);
    expect(formatCpf('52998224725')).toBe('529.982.247-25');
    expect(formatCnpj('11222333000181')).toBe('11.222.333/0001-81');
  });
  it('explica o que falta em português simples', () => {
    expect(productFiscalIssues({}, 1).map(i => i.field)).toEqual(['ncm', 'cfop', 'icms_cst', 'origem', 'unidade']);
    expect(productFiscalIssues({ ncm: '22030000', cfop: '5405', icms_cst: '500', origem: 0, unidade: 'UN' }, 1)).toEqual([
      { field: 'cest', message: 'Produto com substituição tributária precisa do CEST' }]);
    expect(productFiscalIssues({ ncm: '21069090', cfop: '6102', icms_cst: '00', origem: 0, unidade: 'UN' }, 1).map(i => i.message)).toEqual([
      'Na venda no balcão o CFOP começa com 5 (ex.: 5102 ou 5405)', 'Simples Nacional usa CSOSN de 3 números (ex.: 102)']);
    expect(productFiscalIssues({ ncm: '21069090', cfop: '5102', icms_cst: '00', origem: 0, unidade: 'UN' }, 3).map(i => i.field)).toEqual(['aliquota_icms', 'pis_cst', 'cofins_cst']);
    expect(issuesSentence('X-Salada', [{ field: 'ncm', message: '' }, { field: 'cfop', message: '' }, { field: 'origem', message: '' }])).toBe('X-Salada: falta NCM, CFOP e origem');
  });
  it('modelos completos para o Simples quando não dependem de CEST', () => {
    for (const key of ['cervejas', 'refeicoes', 'pizzas_padaria', 'sobremesas', 'vestuario']) {
      const t = FISCAL_TEMPLATES.find(x => x.key === key)!;
      expect(productFiscalIssues(templateValues(t, 1), 1), key).toEqual([]);
    }
    expect(suggestTemplate('Cervejas geladas')?.key).toBe('cervejas');
    expect(suggestTemplate('Lanches')?.key).toBe('refeicoes');
    expect(suggestTemplate('Perfumes importados')?.key).toBe('perfumaria');
  });
});

describe('payload NFC-e', () => {
  const fiscal = { p1: { ncm: '21069090', cfop: '5102', icms_cst: '00', origem: 0, unidade: 'UN', aliquota_icms: 18, pis_cst: '01', aliquota_pis: 0.65, cofins_cst: '01', aliquota_cofins: 3 } };
  it('regime normal calcula ICMS, PIS e COFINS sobre o valor com desconto', () => {
    const r = buildNfcePayload({ order: { id: 'o', total_amount: 90, discount: 10, payment_method: 'PIX' }, environment: 'producao', emitter: { cnpj: '11222333000181', regime_tributario: 3 }, fiscal,
      items: [{ product_id: 'p1', product_name: 'Prato executivo', quantity: 2, unit_price: 50, total_price: 100 }], now: new Date('2026-12-07T23:30:00Z') });
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    const item = (r.payload.items as any[])[0];
    expect(item).toMatchObject({ icms_base_calculo: 90, icms_aliquota: 18, icms_valor: 16.2, pis_valor: 0.59, cofins_valor: 2.7, valor_desconto: 10 });
    expect(r.payload.formas_pagamento).toEqual([{ forma_pagamento: '17', valor_pagamento: 90 }]);
    expect(r.payload.data_emissao).toBe('2026-12-07T20:30:00-03:00');
    expect(r.total).toBe(90);
  });
  it('recusa pedido com entrega e item avulso', () => {
    const r = buildNfcePayload({ order: { id: 'o', total_amount: 10, delivery_fee: 5, payment_method: 'CASH' }, environment: 'producao', emitter: { cnpj: '11222333000181', regime_tributario: 1 }, fiscal: {},
      items: [{ product_id: null, product_name: 'Taxa avulsa', quantity: 1, unit_price: 10, total_price: 10 }] });
    expect(r.ok).toBe(false);
    if (r.ok) return;
    expect(r.problems).toEqual(['Pedidos com taxa de entrega ainda não emitem NFC-e pelo caixa.', 'Taxa avulsa: item avulso sem cadastro fiscal']);
  });
  it('horário de Brasília', () => { expect(brasiliaIso(new Date('2026-01-01T02:00:00Z'))).toBe('2025-12-31T23:00:00-03:00'); });
});

describe('mensagens e cliente Focus', () => {
  it('traduz códigos comuns da Sefaz', () => {
    expect(friendlyReason('281', '').message).toBe('O certificado digital venceu.');
    expect(friendlyReason('', 'Código CSC não configurado.').action).toContain('passo 3');
    expect(friendlyReason('999', '').retryable).toBe(true);
    expect(friendlyReason('123', 'Rejeição: Algo estranho').action).toBe('Motivo informado: Algo estranho');
  });
  it('monta URLs absolutas https para XML/DANFE', () => {
    const c = new FocusClient(async () => ({ status: 200, text: async () => '{}' }), 'producao', 'T');
    expect(c.absolute('/notas_fiscais_consumidor/x.html')).toBe('https://api.focusnfe.com.br/notas_fiscais_consumidor/x.html');
    expect(c.absolute('http://x.y/z')).toBe('https://x.y/z');
    expect(c.absolute(null)).toBeNull();
  });
});
