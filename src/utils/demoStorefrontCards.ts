import type { Offer } from '../types';

/**
 * Cards de EXEMPLO da vitrine: aparecem só quando a loja não tem nenhum card ativo.
 * Sem produto, link, checkout ou métricas; o carrossel os desenha como arte própria (gradiente + texto).
 */
export const DEMO_CARD_ID_PREFIX = 'demo-card-';

export function demoStorefrontCards(tenantId: string): Offer[] {
  const cards = [
    { title: 'Ofertas da semana', subtitle: 'Promoções especiais desta loja aparecem aqui.' },
    { title: 'Combos e descontos', subtitle: 'Fique de olho: preços especiais em destaque.' },
    { title: 'Novidades da loja', subtitle: 'Lançamentos e destaques em primeira mão.' },
  ];
  return cards.map((card, index) => ({
    id: `${DEMO_CARD_ID_PREFIX}${index + 1}`,
    tenantId,
    title: card.title,
    subtitle: card.subtitle,
    isActive: true,
    order: index,
    destinationType: 'BANNER_ONLY',
  }) as unknown as Offer);
}

export function isDemoStorefrontCard(card: Pick<Offer, 'id'>): boolean {
  return card.id.startsWith(DEMO_CARD_ID_PREFIX);
}
