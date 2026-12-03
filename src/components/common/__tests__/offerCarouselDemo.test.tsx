// @vitest-environment happy-dom
import React from 'react';
import { existsSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render } from '@testing-library/react';
import { OfferCarousel } from '../OfferCarousel';
import { demoStorefrontCards, isDemoStorefrontCard } from '../../../utils/demoStorefrontCards';
import { Modal } from '../../ui/Modal';

afterEach(cleanup);

describe('cards de exemplo da vitrine', () => {
  it('gera 2 a 3 cards de exemplo ativos (artes 16:9 próprias), sem produto, link nem checkout', () => {
    const cards = demoStorefrontCards('loja-1');
    expect(cards.length).toBeGreaterThanOrEqual(2);
    expect(cards.length).toBeLessThanOrEqual(3);
    for (const card of cards) {
      expect(isDemoStorefrontCard(card)).toBe(true);
      expect(card.tenantId).toBe('loja-1');
      expect(card.isActive).toBe(true);
      expect(card.productId).toBeUndefined();
      expect(card.linkUrl).toBeUndefined();
      expect(card.hasPromoCheckout).toBeFalsy();
      expect(card.mediaType).toBe('IMAGE');
      expect(card.imageUrl).toMatch(/^\/demo\/cards\/promo-exemplo-\d\.jpg$/);
      expect(card.subtitle).toBeUndefined();
      expect(existsSync(resolve(process.cwd(), 'public' + card.imageUrl))).toBe(true);
    }
  });

  it('mostra só a arte (sem título, subtítulo nem selo), barrinhas de tempo e não dispara clique nem visualização', () => {
    const onClick = vi.fn();
    const onView = vi.fn();
    const ui = render(<OfferCarousel offers={demoStorefrontCards('loja-1')} demo onOfferClick={onClick} onOfferView={onView} />);
    expect(ui.queryByTestId('offer-carousel-demo-badge')).toBeNull();
    expect(ui.queryByText('Exemplo')).toBeNull();
    const slide = ui.getByTestId('offer-carousel-demo-slide');
    expect(slide.textContent).toBe('');
    expect((ui.getByTestId('offer-carousel-demo-image') as HTMLImageElement).getAttribute('src')).toBe('/demo/cards/promo-exemplo-1.jpg');
    expect(ui.getAllByRole('button', { name: /Ir para card promocional/ })).toHaveLength(3);
    fireEvent.click(slide);
    expect(onClick).not.toHaveBeenCalled();
    expect(onView).not.toHaveBeenCalled();
    fireEvent.click(ui.getByRole('button', { name: 'Ir para card promocional 2 de 3' }));
    expect((ui.getByTestId('offer-carousel-demo-image') as HTMLImageElement).getAttribute('src')).toBe('/demo/cards/promo-exemplo-2.jpg');
    expect(ui.getByTestId('offer-carousel-demo-slide').textContent).toBe('');
    expect(onView).not.toHaveBeenCalled();
    expect(ui.container.querySelector('video')).toBeNull();
  });

  it('card real: nunca desenha título/subtítulo por cima; sem mídia fica só o fundo, sem texto', () => {
    const withMedia = { id: 'o1', tenantId: 'loja-1', title: 'Combo X', subtitle: 'Só hoje', badge: 'NOVO', isActive: true, imageUrl: 'https://cdn.example.com/a.png' } as never;
    const ui = render(<OfferCarousel offers={[withMedia]} onOfferClick={vi.fn()} />);
    expect(ui.container.textContent).not.toMatch(/Combo X|Só hoje|NOVO/);
    cleanup();
    const noMedia = { id: 'o2', tenantId: 'loja-1', title: 'Sem arte', isActive: true } as never;
    const empty = render(<OfferCarousel offers={[noMedia]} onOfferClick={vi.fn()} />);
    expect(empty.getByTestId('offer-carousel-empty-media').textContent).toBe('');
    expect(empty.container.textContent).not.toContain('Sem arte');
    expect(empty.container.textContent).not.toContain('Mídia promocional');
  });

  it('cards reais continuam com clique e visualização, sem selo de exemplo', () => {
    const onClick = vi.fn();
    const onView = vi.fn();
    const offer = { id: 'o1', tenantId: 'loja-1', title: 'Real', isActive: true, imageUrl: 'https://cdn.example.com/a.png' } as never;
    const ui = render(<OfferCarousel offers={[offer]} onOfferClick={onClick} onOfferView={onView} />);
    expect(ui.queryByTestId('offer-carousel-demo-badge')).toBeNull();
    expect(onView).toHaveBeenCalledTimes(1);
    fireEvent.click(ui.getByAltText('Real'));
    expect(onClick).toHaveBeenCalledTimes(1);
  });

  it('o app do cliente usa os exemplos só quando não há card ativo e sem handlers de métrica', () => {
    const src = readFileSync(resolve(process.cwd(), 'src/pages/client/ClientApp.tsx'), 'utf8');
    expect(src).toContain('storefrontCards.length > 0 ? (');
    expect(src).toContain('<OfferCarousel offers={demoCards} demo />');
  });
});

describe('rodapé fixo do modal', () => {
  it('renderiza o rodapé fora da área rolável e limita a altura do corpo', () => {
    const ui = render(<Modal isOpen onClose={() => {}} title="T" footer={<button type="submit" form="f">Salvar card</button>}><form id="f">conteúdo</form></Modal>);
    const footer = ui.getByTestId('modal-footer');
    expect(footer.textContent).toContain('Salvar card');
    const body = ui.getByText('conteúdo').parentElement as HTMLElement;
    expect(body.contains(footer)).toBe(false);
    expect(body.className).toContain('max-h-[calc(100dvh-12rem)]');
  });
  it('o editor de cards promocionais usa o rodapé com Cancelar e Salvar ligados ao formulário', () => {
    const src = readFileSync(resolve(process.cwd(), 'src/pages/establishment/MarketingPage.tsx'), 'utf8');
    expect(src).toContain('form="promo-card-editor-form"');
    expect(src).toContain('<form id="promo-card-editor-form" onSubmit={handleSaveCard}');
    expect(src).toContain("'Salvar card' : 'Salvar e publicar'");
    expect(src).not.toContain('Publicar Card na Vitrine');
  });
});
