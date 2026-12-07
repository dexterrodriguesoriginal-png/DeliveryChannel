// Modelos fiscais por tipo de produto, aplicados a uma categoria inteira de uma vez.
// São SUGESTÕES de partida para lojas do Simples Nacional em SP: o contador da loja deve conferir.
// Onde o CEST depende do produto exato, o modelo deixa em branco e o painel pede para completar.
import type { ProductFiscalData, RegimeTributario } from './types.ts';

export interface FiscalTemplate {
  key: string;
  label: string;
  description: string;
  emoji: string;
  /** Valores para Simples Nacional / MEI (CSOSN). */
  simples: ProductFiscalData;
  /** Valores para Regime Normal (CST). Alíquotas e PIS/COFINS ficam com o contador. */
  normal: ProductFiscalData;
  hint?: string;
}

export const FISCAL_TEMPLATES: readonly FiscalTemplate[] = [
  { key: 'cervejas', label: 'Cervejas e chopes', emoji: '🍺', description: 'Cerveja de malte em lata, garrafa ou barril.',
    simples: { ncm: '22030000', cest: '0302100', cfop: '5405', icms_cst: '500', origem: 0, unidade: 'UN', pis_cst: '49', cofins_cst: '49' },
    normal: { ncm: '22030000', cest: '0302100', cfop: '5405', icms_cst: '60', origem: 0, unidade: 'UN' },
    hint: 'Cerveja tem substituição tributária em SP (imposto pago pelo fornecedor).' },
  { key: 'refrigerantes', label: 'Refrigerantes e energéticos', emoji: '🥤', description: 'Bebidas não alcoólicas adoçadas ou aromatizadas.',
    simples: { ncm: '22021000', cfop: '5405', icms_cst: '500', origem: 0, unidade: 'UN', pis_cst: '49', cofins_cst: '49' },
    normal: { ncm: '22021000', cfop: '5405', icms_cst: '60', origem: 0, unidade: 'UN' },
    hint: 'Complete o CEST conforme a embalagem (o contador informa).' },
  { key: 'aguas', label: 'Águas minerais', emoji: '💧', description: 'Água mineral, com ou sem gás.',
    simples: { ncm: '22011000', cfop: '5405', icms_cst: '500', origem: 0, unidade: 'UN', pis_cst: '49', cofins_cst: '49' },
    normal: { ncm: '22011000', cfop: '5405', icms_cst: '60', origem: 0, unidade: 'UN' },
    hint: 'Complete o CEST conforme a embalagem (o contador informa).' },
  { key: 'vinhos_destilados', label: 'Vinhos e destilados', emoji: '🍷', description: 'Vinho, vodca, cachaça, uísque, gim.',
    simples: { ncm: '22042100', cfop: '5405', icms_cst: '500', origem: 0, unidade: 'UN', pis_cst: '49', cofins_cst: '49' },
    normal: { ncm: '22042100', cfop: '5405', icms_cst: '60', origem: 0, unidade: 'UN' },
    hint: 'Troque o NCM de cada bebida pela busca (vodca, cachaça, uísque...) e complete o CEST.' },
  { key: 'refeicoes', label: 'Lanches e refeições', emoji: '🍔', description: 'Comida preparada na loja: lanches, pratos, porções.',
    simples: { ncm: '21069090', cfop: '5102', icms_cst: '102', origem: 0, unidade: 'UN', pis_cst: '49', cofins_cst: '49' },
    normal: { ncm: '21069090', cfop: '5102', icms_cst: '00', origem: 0, unidade: 'UN' } },
  { key: 'pizzas_padaria', label: 'Pizzas, pães e bolos', emoji: '🍕', description: 'Produtos de padaria e pizzaria feitos na loja.',
    simples: { ncm: '19059090', cfop: '5102', icms_cst: '102', origem: 0, unidade: 'UN', pis_cst: '49', cofins_cst: '49' },
    normal: { ncm: '19059090', cfop: '5102', icms_cst: '00', origem: 0, unidade: 'UN' } },
  { key: 'sobremesas', label: 'Sobremesas e açaí', emoji: '🍨', description: 'Doces, açaí e sobremesas preparados na loja.',
    simples: { ncm: '21069090', cfop: '5102', icms_cst: '102', origem: 0, unidade: 'UN', pis_cst: '49', cofins_cst: '49' },
    normal: { ncm: '21069090', cfop: '5102', icms_cst: '00', origem: 0, unidade: 'UN' } },
  { key: 'mercearia', label: 'Mercearia (revenda)', emoji: '🛒', description: 'Alimentos embalados comprados para revender.',
    simples: { cfop: '5102', icms_cst: '102', origem: 0, unidade: 'UN', pis_cst: '49', cofins_cst: '49' },
    normal: { cfop: '5102', icms_cst: '00', origem: 0, unidade: 'UN' },
    hint: 'Cada produto tem seu NCM: use a busca por nome. Alguns têm substituição tributária.' },
  { key: 'perfumaria', label: 'Perfumaria e cosméticos', emoji: '🧴', description: 'Perfumes, cremes, xampus e maquiagem.',
    simples: { ncm: '33030010', cfop: '5405', icms_cst: '500', origem: 0, unidade: 'UN', pis_cst: '49', cofins_cst: '49' },
    normal: { ncm: '33030010', cfop: '5405', icms_cst: '60', origem: 0, unidade: 'UN' },
    hint: 'Ajuste o NCM por produto (xampu, creme, maquiagem) e complete o CEST.' },
  { key: 'vestuario', label: 'Roupas e acessórios', emoji: '👕', description: 'Camisetas, calças e peças de vestuário.',
    simples: { ncm: '61091000', cfop: '5102', icms_cst: '102', origem: 0, unidade: 'UN', pis_cst: '49', cofins_cst: '49' },
    normal: { ncm: '61091000', cfop: '5102', icms_cst: '00', origem: 0, unidade: 'UN' },
    hint: 'O NCM muda com o tecido e a peça: use a busca.' },
];

export function templateValues(template: FiscalTemplate, regime: RegimeTributario | null | undefined): ProductFiscalData {
  return { ...(regime === 3 ? template.normal : template.simples), template_key: template.key };
}

/** Sugere um modelo pelo nome da categoria ("Cervejas", "Lanches", "Perfumes"...). */
export function suggestTemplate(categoryName: string): FiscalTemplate | null {
  const n = categoryName.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
  const rules: Array<[RegExp, string]> = [
    [/cerveja|chope|chopp|beer/, 'cervejas'],
    [/refri|energetic|bebidas? (nao alcool|frias)|sucos?/, 'refrigerantes'],
    [/agua/, 'aguas'],
    [/vinho|destilad|vodka|vodca|whisk|uisque|cachaca|gin|licor|drink|dose/, 'vinhos_destilados'],
    [/pizza|pao|paes|padaria|bolo|salgad/, 'pizzas_padaria'],
    [/sobremesa|doce|acai|sorvete|gelad/, 'sobremesas'],
    [/lanche|burger|hamburg|refeic|prato|porc|marmit|almoco|jantar|combo|espetin|petisc/, 'refeicoes'],
    [/perfum|cosmet|beleza|maquiag|creme/, 'perfumaria'],
    [/roupa|camis|calca|vestu|moda|acessor/, 'vestuario'],
    [/mercearia|mercado|conveniencia|tabacaria|snack|biscoit|chocolate/, 'mercearia'],
    [/bebida/, 'refrigerantes'],
  ];
  const hit = rules.find(([re]) => re.test(n));
  return hit ? FISCAL_TEMPLATES.find(t => t.key === hit[1]) || null : null;
}
