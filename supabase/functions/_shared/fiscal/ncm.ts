// Busca e sugestão de NCM pelo nome do produto.
// Fonte: tabela NCM oficial vigente (Siscomex/Portal Único, download público em JSON), servida em /fiscal/ncm.json.
// A lista curada abaixo só dá prioridade aos itens mais vendidos em bares, restaurantes, adegas e mercados.
export interface NcmTable { meta: { fonte: string; vigencia: string; ato: string; baixado_em: string; total: number }; h: Record<string, string>; n: Array<[string, string]> }
export interface NcmHit { code: string; description: string; curated?: boolean }

export const CURATED_NCM: ReadonlyArray<{ words: string[]; code: string; label: string }> = [
  { words: ['cerveja', 'chopp', 'chope', 'beer', 'long neck', 'heineken', 'brahma', 'skol', 'budweiser', 'amstel', 'stella'], code: '22030000', label: 'Cerveja de malte' },
  { words: ['refrigerante', 'refri', 'coca', 'guarana', 'fanta', 'sprite', 'pepsi', 'soda', 'tonica'], code: '22021000', label: 'Refrigerante' },
  { words: ['energetico', 'red bull', 'monster', 'isotonico', 'gatorade', 'cha gelado'], code: '22029900', label: 'Energético / outras bebidas não alcoólicas' },
  { words: ['agua mineral', 'agua com gas', 'agua sem gas', 'agua'], code: '22011000', label: 'Água mineral' },
  { words: ['gelo'], code: '22019000', label: 'Gelo' },
  { words: ['suco', 'nectar'], code: '20098990', label: 'Suco de fruta' },
  { words: ['vinho', 'tinto', 'rose', 'branco seco'], code: '22042100', label: 'Vinho (até 2 litros)' },
  { words: ['espumante', 'champagne', 'prosecco'], code: '22041010', label: 'Espumante tipo champanhe' },
  { words: ['vodka', 'vodca', 'smirnoff', 'absolut'], code: '22086000', label: 'Vodca' },
  { words: ['whisky', 'uisque', 'whiskey', 'red label', 'black label', 'jack daniel'], code: '22083020', label: 'Uísque (até 2 litros)' },
  { words: ['cachaca', 'pinga', 'rum', 'aguardente'], code: '22084000', label: 'Cachaça, rum e aguardente de cana' },
  { words: ['gin', 'gim', 'genebra'], code: '22085000', label: 'Gim' },
  { words: ['licor'], code: '22087000', label: 'Licor' },
  { words: ['batata chips', 'salgadinho', 'batata frita embalada', 'ruffles', 'doritos'], code: '20052000', label: 'Batata preparada (salgadinho)' },
  { words: ['chocolate', 'bombom', 'barra de chocolate'], code: '18069000', label: 'Chocolate' },
  { words: ['bala', 'chiclete', 'pirulito', 'confeito'], code: '17049020', label: 'Balas e confeitos' },
  { words: ['biscoito', 'bolacha', 'wafer'], code: '19053100', label: 'Biscoito doce' },
  { words: ['pao de forma'], code: '19059010', label: 'Pão de forma' },
  { words: ['pizza', 'bolo', 'torta', 'pao', 'salgado assado', 'esfiha', 'esfirra'], code: '19059090', label: 'Padaria / pizza' },
  { words: ['lanche', 'hamburguer', 'burger', 'x-salada', 'x-tudo', 'sanduiche', 'prato feito', 'marmita', 'refeicao', 'porcao', 'pastel', 'coxinha', 'combo'], code: '21069090', label: 'Preparação alimentícia (refeição/lanche)' },
  { words: ['sorvete', 'picole', 'gelato'], code: '21050010', label: 'Sorvete' },
  { words: ['acai'], code: '20089900', label: 'Açaí preparado' },
  { words: ['cafe torrado', 'cafe em po', 'cafe moido'], code: '09012100', label: 'Café torrado' },
  { words: ['leite'], code: '04012010', label: 'Leite' },
  { words: ['queijo'], code: '04069090', label: 'Queijo' },
  { words: ['cigarro', 'marlboro'], code: '24022000', label: 'Cigarro' },
  { words: ['carvao'], code: '44029000', label: 'Carvão vegetal' },
  { words: ['isqueiro'], code: '96131000', label: 'Isqueiro' },
  { words: ['perfume', 'colonia'], code: '33030010', label: 'Perfume' },
  { words: ['shampoo', 'xampu'], code: '33051000', label: 'Xampu' },
  { words: ['sabonete'], code: '34011190', label: 'Sabonete' },
  { words: ['desodorante'], code: '33072010', label: 'Desodorante' },
  { words: ['camiseta', 'camisa de algodao', 't-shirt'], code: '61091000', label: 'Camiseta de algodão' },
  { words: ['calca jeans', 'bermuda jeans', 'calca'], code: '62034200', label: 'Calça/bermuda de algodão' },
  { words: ['arroz'], code: '10063021', label: 'Arroz' },
  { words: ['feijao'], code: '07133319', label: 'Feijão' },
  { words: ['acucar'], code: '17019900', label: 'Açúcar' },
  { words: ['oleo de soja'], code: '15079011', label: 'Óleo de soja' },
  { words: ['papel higienico'], code: '48181000', label: 'Papel higiênico' },
];

export const normalizeText = (s: string) => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9 ]+/g, ' ').replace(/\s+/g, ' ').trim();
const STOP = new Set(['de', 'da', 'do', 'das', 'dos', 'com', 'sem', 'e', 'em', 'para', 'ml', 'l', 'lt', 'g', 'kg', 'un', 'lata', 'garrafa', 'pct', 'cx', 'x', 'o', 'a']);

function curatedHits(name: string): Array<{ code: string; label: string; weight: number }> {
  const n = ` ${normalizeText(name)} `;
  const out: Array<{ code: string; label: string; weight: number }> = [];
  for (const item of CURATED_NCM) {
    const w = Math.max(0, ...item.words.map(word => {
      const k = normalizeText(word);
      return n.includes(` ${k} `) || n.includes(` ${k}s `) || n.includes(` ${k}es `) ? k.length : 0;
    }));
    if (w > 0) out.push({ code: item.code, label: item.label, weight: w });
  }
  return out.sort((a, b) => b.weight - a.weight);
}

/** Melhor palpite de NCM para um produto, ou null. Usa só a lista curada (resposta instantânea, sem baixar a tabela). */
export function quickNcmGuess(productName: string): { code: string; label: string } | null {
  return curatedHits(productName)[0] || null;
}

/** Busca por nome ou código na tabela oficial. Itens curados aparecem primeiro. */
export function searchNcm(table: NcmTable | null, query: string, limit = 8): NcmHit[] {
  const q = normalizeText(query);
  if (!q) return [];
  const digits = query.replace(/\D/g, '');
  const describe = (code: string) => {
    if (!table) return CURATED_NCM.find(c => c.code === code)?.label || '';
    const sub = table.n.find(([c]) => c === code)?.[1] || '';
    const head = table.h[code.slice(0, 4)] || '';
    return head && sub && !sub.startsWith(head) ? `${head} › ${sub}` : sub || head;
  };
  const hits: NcmHit[] = [];
  const seen = new Set<string>();
  const push = (h: NcmHit) => { if (!seen.has(h.code) && hits.length < limit) { seen.add(h.code); hits.push(h); } };
  if (digits.length >= 4 && table) {
    for (const [code] of table.n) if (code.startsWith(digits)) push({ code, description: describe(code) });
    return hits;
  }
  for (const c of curatedHits(query)) push({ code: c.code, description: `${c.label} — ${describe(c.code)}`.replace(/ — $/, ''), curated: true });
  if (!table) return hits;
  const tokens = q.split(' ').filter(t => t.length > 2 && !STOP.has(t)).map(t => t.slice(0, Math.max(4, t.length - 2)));
  if (!tokens.length) return hits;
  const headNorm: Record<string, string> = {};
  for (const [h, d] of Object.entries(table.h)) headNorm[h] = normalizeText(d);
  const scored: Array<{ code: string; score: number }> = [];
  for (const [code, sub] of table.n) {
    const text = `${headNorm[code.slice(0, 4)] || ''} ${normalizeText(sub)}`;
    let score = 0;
    for (const t of tokens) if (text.includes(t)) score += normalizeText(sub).includes(t) ? 3 : 1;
    if (score > 0) scored.push({ code, score: score - text.length / 2000 });
  }
  scored.sort((a, b) => b.score - a.score);
  for (const s of scored) push({ code: s.code, description: describe(s.code) });
  return hits;
}
