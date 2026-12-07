import type { ModuleKey } from '../modules';
import type { StoreTools } from '../teamAccess';

/**
 * Catálogo único das ferramentas vendáveis da loja (Loja de ferramentas + Minhas ferramentas).
 * As chaves são estáveis: entram no direito comercial (store_tool_entitlements.tool_key) e na ordem do menu.
 */
export type ToolKey =
  | 'pos' | 'fiscal' | 'totem' | 'counter' | 'scale_labels' | 'barcode' | 'credit_tab' | 'quotes' | 'street_vendor'
  | 'dine_in' | 'waiter' | 'service_fee' | 'reservations'
  | 'kds' | 'printing' | 'purchasing' | 'scheduling' | 'reserve_exchange' | 'substitution' | 'variants'
  | 'delivery' | 'pickup'
  | 'addons' | 'store_presentation' | 'loyalty' | 'whatsapp'
  | 'marketplace' | 'sales_intelligence';

export type ToolStoreCategoryId = 'caixa' | 'salao' | 'cozinha' | 'entrega' | 'marketing' | 'inteligencia';

export interface ToolStoreCategory {
  id: ToolStoreCategoryId;
  label: string;
  description: string;
}

export const TOOL_STORE_CATEGORIES: readonly ToolStoreCategory[] = [
  { id: 'caixa', label: 'Caixa e vendas', description: 'Venda no balcão e no totem, com nota fiscal quando a loja precisar.' },
  { id: 'salao', label: 'Salão', description: 'Mesas com QR Code, app do garçom e conta na mesa.' },
  { id: 'cozinha', label: 'Cozinha e operação', description: 'Preparo organizado, impressão e reposição sem planilha.' },
  { id: 'entrega', label: 'Entrega e retirada', description: 'Frota própria, app do entregador e retirada no balcão.' },
  { id: 'marketing', label: 'Cardápio e marketing', description: 'Venda mais com o seu próprio aplicativo.' },
  { id: 'inteligencia', label: 'Integrações e inteligência', description: 'Outros canais e números que ajudam a decidir.' },
];

/** Onde mora o interruptor do dono (ativação). */
export type ToolActivation =
  | { kind: 'module'; module: ModuleKey }
  | { kind: 'storeTool'; tool: keyof StoreTools }
  | { kind: 'none' };

export interface ToolDefinition {
  key: ToolKey;
  label: string;
  /** Frase curta do card. */
  tagline: string;
  /** O que o lojista ganha. */
  highlights: readonly string[];
  category: ToolStoreCategoryId;
  /** Nome do ícone (lucide), resolvido pela tela. */
  icon: string;
  /** ready = pronta para ligar; soon = Em breve (sem interruptor). */
  availability: 'ready' | 'soon';
  activation: ToolActivation;
  /** Só funciona com estas ferramentas ligadas. */
  requires?: readonly ToolKey[];
  /** Atalho de configuração para o dono, quando ligada. */
  configure?: { label: string; tab: string; sub?: string };
  /** Reservado para cobrança: nulo enquanto o preço não for definido ("Preço em breve"). */
  priceCents: number | null;
}

const T = (tool: Omit<ToolDefinition, 'priceCents'>): ToolDefinition => ({ ...tool, priceCents: null });

export const TOOL_CATALOG: readonly ToolDefinition[] = [
  // Caixa e vendas
  T({ key: 'pos', label: 'PDV / Caixa', tagline: 'Frente de caixa para vender no balcão em segundos.', highlights: ['Busca rápida e leitor de código de barras', 'Pix, dinheiro e cartão com troco', 'Baixa no estoque e no financeiro'], category: 'caixa', icon: 'CreditCard', availability: 'ready', activation: { kind: 'module', module: 'pos' } }),
  T({ key: 'fiscal', label: 'Nota fiscal', tagline: 'NFC-e com CPF na nota, direto do caixa.', highlights: ['Passo a passo guiado para a loja', 'Certificado digital guardado com segurança', 'XML para o contador'], category: 'caixa', icon: 'ReceiptText', availability: 'soon', activation: { kind: 'none' }, requires: ['pos'] }),
  T({ key: 'totem', label: 'Totem', tagline: 'Autoatendimento: o cliente pede e paga sozinho.', highlights: ['Design próprio do totem', 'Usuários e aparelhos da loja', 'Senha chamada na TV'], category: 'caixa', icon: 'MonitorSmartphone', availability: 'ready', activation: { kind: 'module', module: 'totem' }, configure: { label: 'Configurar totem', tab: 'est-theme', sub: 'totem' } }),
  T({ key: 'counter', label: 'Balcão', tagline: 'Pedidos feitos no balcão com fila própria.', highlights: ['Fila de pedidos do balcão', 'Chamada por senha'], category: 'caixa', icon: 'Store', availability: 'soon', activation: { kind: 'module', module: 'counter' } }),
  T({ key: 'scale_labels', label: 'Balança e etiquetas', tagline: 'Venda por peso com balança e etiquetas.', highlights: ['Preço por quilo no caixa', 'Etiquetas com código de barras'], category: 'caixa', icon: 'Scale', availability: 'soon', activation: { kind: 'module', module: 'weight' }, requires: ['pos'] }),
  T({ key: 'barcode', label: 'Código de barras', tagline: 'Bipe o produto e ele entra na venda.', highlights: ['Leitor USB ou câmera', 'Busca no estoque'], category: 'caixa', icon: 'ScanBarcode', availability: 'soon', activation: { kind: 'module', module: 'barcode' } }),
  T({ key: 'credit_tab', label: 'Fiado', tagline: 'Conta do cliente com limite e cobrança.', highlights: ['Saldo por cliente', 'Lembrete de pagamento'], category: 'caixa', icon: 'Wallet', availability: 'soon', activation: { kind: 'module', module: 'credit_tab' } }),
  T({ key: 'quotes', label: 'Orçamentos', tagline: 'Monte e envie orçamentos para o cliente.', highlights: ['Proposta em PDF', 'Vira pedido com um toque'], category: 'caixa', icon: 'FileText', availability: 'soon', activation: { kind: 'module', module: 'quotes' } }),
  T({ key: 'street_vendor', label: 'Ambulante', tagline: 'Venda na rua pelo celular.', highlights: ['Caixa no celular', 'Funciona com pouca internet'], category: 'caixa', icon: 'Footprints', availability: 'soon', activation: { kind: 'module', module: 'street_vendor' } }),

  // Salão
  T({ key: 'dine_in', label: 'Mesas e QR Code', tagline: 'Cliente pede pela mesa e a comanda fecha no caixa.', highlights: ['QR Code por mesa', 'Mapa do salão e comandas', 'Conta e fechamento'], category: 'salao', icon: 'QrCode', availability: 'ready', activation: { kind: 'module', module: 'dine_in' } }),
  T({ key: 'waiter', label: 'Garçom', tagline: 'App do garçom no celular da equipe.', highlights: ['Mapa do salão e chamados', 'Lançar pedidos na mesa', 'Liberações com som'], category: 'salao', icon: 'ConciergeBell', availability: 'ready', activation: { kind: 'storeTool', tool: 'waiter' }, requires: ['dine_in'] }),
  T({ key: 'service_fee', label: 'Taxa de serviço', tagline: 'Os 10% do garçom calculados na conta.', highlights: ['Percentual da loja', 'Só nas comandas do salão'], category: 'salao', icon: 'Percent', availability: 'ready', activation: { kind: 'module', module: 'service_fee' }, requires: ['dine_in'] }),
  T({ key: 'reservations', label: 'Reservas', tagline: 'Reserva de mesa pelo próprio app.', highlights: ['Agenda de reservas', 'Confirmação automática'], category: 'salao', icon: 'CalendarCheck', availability: 'soon', activation: { kind: 'none' } }),

  // Cozinha e operação
  T({ key: 'kds', label: 'Cozinha (KDS)', tagline: 'Tela de preparo na cozinha, com TV de chamada inclusa.', highlights: ['Pedidos na tela, sem papel', 'Tablet pareado por QR e PIN', 'TV de chamada da retirada inclusa'], category: 'cozinha', icon: 'ChefHat', availability: 'ready', activation: { kind: 'storeTool', tool: 'kitchen' } }),
  T({ key: 'printing', label: 'Impressão', tagline: 'Imprima pedidos e comandas.', highlights: ['Cupom de pedido', 'Via da cozinha'], category: 'cozinha', icon: 'Printer', availability: 'ready', activation: { kind: 'module', module: 'printing' } }),
  T({ key: 'purchasing', label: 'Compras e fornecedores', tagline: 'Reposição sugerida e pedido ao fornecedor.', highlights: ['Sugestão de compra pelo estoque', 'Cadastro de fornecedores'], category: 'cozinha', icon: 'Truck', availability: 'soon', activation: { kind: 'none' } }),
  T({ key: 'scheduling', label: 'Agendamento', tagline: 'Agenda de horários para serviços.', highlights: ['Horários por profissional', 'Lembrete ao cliente'], category: 'cozinha', icon: 'CalendarClock', availability: 'soon', activation: { kind: 'module', module: 'scheduling' } }),
  T({ key: 'reserve_exchange', label: 'Reserva e troca', tagline: 'Reserve produtos e registre trocas.', highlights: ['Reserva com prazo', 'Troca com vale'], category: 'cozinha', icon: 'Repeat', availability: 'soon', activation: { kind: 'module', module: 'reserve_exchange' } }),
  T({ key: 'substitution', label: 'Substituição', tagline: 'Troque itens em falta com aprovação do cliente.', highlights: ['Sugestão de similar', 'Aviso ao cliente'], category: 'cozinha', icon: 'Replace', availability: 'soon', activation: { kind: 'module', module: 'substitution' } }),
  T({ key: 'variants', label: 'Variações', tagline: 'Tamanhos, cores e grades de produto.', highlights: ['Grade por produto', 'Estoque por variação'], category: 'cozinha', icon: 'Shirt', availability: 'soon', activation: { kind: 'module', module: 'variants' } }),

  // Entrega e retirada
  T({ key: 'delivery', label: 'Entrega e frota', tagline: 'Entregue com a sua frota e o app do entregador.', highlights: ['Entrega no app da loja', 'App do entregador', 'Despacho e acompanhamento'], category: 'entrega', icon: 'Bike', availability: 'ready', activation: { kind: 'module', module: 'delivery' } }),
  T({ key: 'pickup', label: 'Retirada', tagline: 'Cliente pede no app e retira no balcão.', highlights: ['Retirada no app', 'QR Code de retirada'], category: 'entrega', icon: 'ShoppingBag', availability: 'ready', activation: { kind: 'module', module: 'pickup' } }),

  // Cardápio e marketing
  T({ key: 'addons', label: 'Adicionais', tagline: 'Complementos e personalização nos produtos.', highlights: ['Grupos de adicionais', 'Preço por complemento'], category: 'marketing', icon: 'PlusCircle', availability: 'ready', activation: { kind: 'module', module: 'addons' } }),
  T({ key: 'store_presentation', label: 'Abertura da loja', tagline: 'Imagem ou vídeo ao abrir o seu aplicativo.', highlights: ['Vídeo de até 10 segundos', 'Uma vez por dia, se preferir'], category: 'marketing', icon: 'Clapperboard', availability: 'ready', activation: { kind: 'module', module: 'store_presentation' }, configure: { label: 'Configurar no Design do App', tab: 'est-theme' } }),
  T({ key: 'loyalty', label: 'Fidelidade', tagline: 'Pontos e cashback para o cliente voltar.', highlights: ['Pontos por compra', 'Recompensas no app'], category: 'marketing', icon: 'Gift', availability: 'soon', activation: { kind: 'module', module: 'loyalty' } }),
  T({ key: 'whatsapp', label: 'WhatsApp inteligente', tagline: 'Atendimento, avisos e carrinho recuperado no WhatsApp.', highlights: ['Pedido pelo WhatsApp', 'Aviso de status automático', 'Recuperação de carrinho'], category: 'marketing', icon: 'MessageCircle', availability: 'soon', activation: { kind: 'none' } }),

  // Integrações e inteligência
  T({ key: 'marketplace', label: 'Integrações marketplace', tagline: 'Pedidos do iFood e outros canais no mesmo painel.', highlights: ['Pedidos de fora no mesmo caixa', 'Cardápio sincronizado'], category: 'inteligencia', icon: 'Plug', availability: 'soon', activation: { kind: 'none' } }),
  T({ key: 'sales_intelligence', label: 'Inteligência de vendas', tagline: 'Margem, produtos parados e previsão de demanda.', highlights: ['Margem por produto', 'Alertas de produto parado', 'Previsão de demanda'], category: 'inteligencia', icon: 'ChartLine', availability: 'soon', activation: { kind: 'none' } }),
];

export const TOOL_KEYS: ReadonlySet<ToolKey> = new Set(TOOL_CATALOG.map(tool => tool.key));

export function getTool(key: ToolKey): ToolDefinition {
  const tool = TOOL_CATALOG.find(item => item.key === key);
  if (!tool) throw new Error(`Ferramenta desconhecida: ${key}`);
  return tool;
}

export function isToolKey(value: unknown): value is ToolKey {
  return typeof value === 'string' && TOOL_KEYS.has(value as ToolKey);
}

export interface ToolBundle {
  id: 'salao_completo' | 'autoatendimento_completo';
  label: string;
  tagline: string;
  idealFor: string;
  icon: string;
  tools: readonly ToolKey[];
  /** Itens já inclusos em alguma ferramenta do pacote (sem interruptor próprio). */
  extras: readonly string[];
}

export const TOOL_BUNDLES: readonly ToolBundle[] = [
  { id: 'salao_completo', label: 'Salão completo', tagline: 'Mesas com QR Code, app do garçom e cozinha conectados.', idealFor: 'Restaurantes, bares e pizzarias', icon: 'Utensils', tools: ['dine_in', 'waiter', 'kds'], extras: [] },
  { id: 'autoatendimento_completo', label: 'Autoatendimento completo', tagline: 'Totem, caixa, cozinha e TV de chamada numa operação só.', idealFor: 'Lanchonetes, cafés e balcões', icon: 'MonitorSmartphone', tools: ['totem', 'pos', 'kds'], extras: ['TV de chamada (inclusa na Cozinha)'] },
];

/** O que já vem no aplicativo da loja, sem ferramenta à parte. */
export const APP_INCLUDED_FEATURES: readonly { label: string; tab: string }[] = [
  { label: 'Cardápio e categorias', tab: 'est-products' },
  { label: 'Pedidos', tab: 'est-orders' },
  { label: 'Qualidade do Cardápio', tab: 'est-quality' },
  { label: 'Design do App', tab: 'est-theme' },
  { label: 'Clientes e cupons', tab: 'est-customers' },
  { label: 'Financeiro', tab: 'est-finance' },
];
