// Tradução das respostas da Sefaz/Focus para o lojista, em português simples. O texto técnico original fica salvo.
export interface FriendlyReason { message: string; action?: string; retryable?: boolean }

const BY_CODE: Record<string, FriendlyReason> = {
  '108': { message: 'A Sefaz está fora do ar no momento.', action: 'A nota fica na fila e é enviada sozinha quando voltar.', retryable: true },
  '109': { message: 'A Sefaz está fora do ar no momento.', action: 'A nota fica na fila e é enviada sozinha quando voltar.', retryable: true },
  '999': { message: 'A Sefaz teve um erro interno.', action: 'Vamos tentar de novo em instantes.', retryable: true },
  '204': { message: 'Esta nota já tinha sido enviada.', action: 'Atualize o status da nota.' },
  '539': { message: 'Esta nota já tinha sido enviada.', action: 'Atualize o status da nota.' },
  '213': { message: 'O CNPJ do certificado não é o mesmo da loja.', action: 'Confira o certificado A1 cadastrado na Focus NFe.' },
  '280': { message: 'O certificado digital não é válido.', action: 'Envie de novo o certificado A1 no painel da Focus NFe.' },
  '281': { message: 'O certificado digital venceu.', action: 'Renove o certificado A1 e envie no painel da Focus NFe.' },
  '282': { message: 'O certificado digital não foi reconhecido.', action: 'Envie de novo o certificado A1 no painel da Focus NFe.' },
  '284': { message: 'O certificado digital foi revogado.', action: 'Compre um novo certificado A1 e envie na Focus NFe.' },
  '301': { message: 'Uso denegado: a Sefaz apontou irregularidade no cadastro da loja.', action: 'Fale com o seu contador antes de emitir de novo.' },
  '302': { message: 'Uso denegado: a Sefaz apontou irregularidade no cadastro do cliente.', action: 'Emita a nota sem CPF ou confira o CPF.' },
  '232': { message: 'A inscrição estadual não confere com a Sefaz.', action: 'Confira a inscrição estadual cadastrada na Focus NFe.' },
  '233': { message: 'A inscrição estadual do cliente não confere.', action: 'Emita a nota sem documento do cliente.' },
  '237': { message: 'O CPF informado é inválido.', action: 'Confira o CPF ou emita sem CPF.' },
  '462': { message: 'O código de segurança (CSC) não confere.', action: 'Confira o CSC e o ID do token no painel da Focus NFe.' },
  '464': { message: 'O código de segurança (CSC) não confere.', action: 'Confira o CSC e o ID do token no painel da Focus NFe.' },
  '704': { message: 'O horário da nota ficou atrasado.', action: 'Tente emitir de novo.', retryable: true },
  '703': { message: 'O horário da nota está adiantado.', action: 'Confira o relógio do computador e tente de novo.', retryable: true },
  '778': { message: 'O NCM de um produto não existe na tabela oficial.', action: 'Corrija o NCM em Nota fiscal › Produtos.' },
  '806': { message: 'Produto com substituição tributária sem CEST.', action: 'Complete o CEST do produto em Nota fiscal › Produtos.' },
  '225': { message: 'Algum dado da nota está em formato errado.', action: 'Confira os dados fiscais dos produtos.' },
  '215': { message: 'Algum dado da nota está em formato errado.', action: 'Confira os dados fiscais dos produtos.' },
  '386': { message: 'O CFOP não serve para esta venda.', action: 'Use CFOP começando com 5 (ex.: 5102 ou 5405).' },
  '528': { message: 'O valor do ICMS não fecha com a base e a alíquota.', action: 'Confira a alíquota do ICMS do produto.' },
  '610': { message: 'A soma dos itens não fecha com o total da nota.', action: 'Tente de novo; se repetir, chame o suporte.' },
  '656': { message: 'A Sefaz pediu uma pausa por excesso de envios.', action: 'Aguarde alguns minutos; a nota fica na fila.', retryable: true },
};

const BY_TEXT: Array<[RegExp, FriendlyReason]> = [
  [/CSC n[aã]o configurado/i, { message: 'O código de segurança (CSC) não foi cadastrado na Focus NFe.', action: 'Gere o CSC na Sefaz e cadastre no painel da Focus NFe (passo 3).' }],
  [/certificado/i, { message: 'Problema com o certificado digital A1.', action: 'Confira o certificado no painel da Focus NFe.' }],
  [/CNPJ do emitente n[aã]o autorizado|permissao_negada/i, { message: 'Este token da Focus não tem permissão para o CNPJ da loja.', action: 'Confira se copiou o token da empresa certa.' }],
  [/n[aã]o habilitad|ambiente/i, { message: 'A empresa não está habilitada para NFC-e neste ambiente na Focus NFe.', action: 'No painel da Focus, ative a NFC-e para homologação/produção.' }],
  [/NCM/i, { message: 'Problema no NCM de um produto.', action: 'Corrija o NCM em Nota fiscal › Produtos.' }],
  [/CEST/i, { message: 'Problema no CEST de um produto.', action: 'Corrija o CEST em Nota fiscal › Produtos.' }],
  [/CFOP/i, { message: 'Problema no CFOP de um produto.', action: 'Use CFOP começando com 5 (ex.: 5102 ou 5405).' }],
];

export function friendlyReason(statusSefaz?: string | null, mensagem?: string | null): FriendlyReason {
  const code = String(statusSefaz ?? '').trim();
  if (BY_CODE[code]) return BY_CODE[code];
  const text = String(mensagem ?? '');
  for (const [re, reason] of BY_TEXT) if (re.test(text)) return reason;
  return { message: 'A Sefaz recusou a nota.', action: text ? `Motivo informado: ${text.replace(/^Rejei[cç][aã]o:\s*/i, '').slice(0, 160)}` : 'Tente de novo ou fale com o suporte.' };
}

export const friendlyText = (r: FriendlyReason) => [r.message, r.action].filter(Boolean).join(' ');
