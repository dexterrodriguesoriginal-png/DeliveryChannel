import type { Offer } from '../types';

/**
 * Cards de EXEMPLO da vitrine: aparecem só quando a loja não tem nenhum card ativo.
 * Entrega 7: são artes de imagem 16:9 (sem nada escrito por cima nem na imagem), iguais a um card real.
 * Sem produto, link, checkout ou métricas: o carrossel não abre nada ao tocar (não existe compra de exemplo).
 */
export const DEMO_CARD_ID_PREFIX = 'demo-card-';

/** Artes próprias, 1200×675, sem palavras nem marcas de terceiros (public/demo/cards). */
export const DEMO_CARD_IMAGES = [
  '/demo/cards/promo-exemplo-1.jpg',
  '/demo/cards/promo-exemplo-2.jpg',
  '/demo/cards/promo-exemplo-3.jpg',
] as const;

export function demoStorefrontCards(tenantId: string): Offer[] {
  return DEMO_CARD_IMAGES.map((url, index) => ({
    id: `${DEMO_CARD_ID_PREFIX}${index + 1}`,
    tenantId,
    // Só para leitores de tela (texto alternativo); nunca é desenhado em cima do card.
    title: `Exemplo de card promocional ${index + 1}`,
    isActive: true,
    order: index,
    mediaType: 'IMAGE',
    mediaUrl: url,
    imageUrl: url,
    durationSeconds: 5,
    displayMode: 'FULL_MEDIA',
    autoOverlay: false,
    destinationType: 'BANNER_ONLY',
  }) as unknown as Offer);
}

export function isDemoStorefrontCard(card: Pick<Offer, 'id'>): boolean {
  return card.id.startsWith(DEMO_CARD_ID_PREFIX);
}
