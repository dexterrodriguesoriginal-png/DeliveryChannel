// @vitest-environment happy-dom
import React from 'react';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render } from '@testing-library/react';
import { OfferCarousel } from '../OfferCarousel';
import { demoStorefrontCards, isDemoStorefrontCard } from '../../../utils/demoStorefrontCards';
import { Modal } from '../../ui/Modal';

afterEach(cleanup);

describe('cards de exemplo da vitrine', () => {
  it('gera 2 a 3 cards de exemplo ativos, sem produto, link nem checkout', () => {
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
      expect(card.imageUrl).toBeUndefined();
    }
  });

  it('mostra selo “Exemplo”, barrinhas de tempo e não dispara clique nem visualização', () => {
    const onClick = vi.fn();
    const onView = vi.fn();
    const ui = render(<OfferCarousel offers={demoStorefrontCards('loja-1')} demo onOfferClick={onClick} onOfferView={onView} />);
    expect(ui.getByTestId('offer-carousel-demo-badge').textContent).toContain('Exemplo');
    expect(ui.getByText('Ofertas da semana')).toBeTruthy();
    expect(ui.getAllByRole('button', { name: /Ir para card promocional/ })).toHaveLength(3);
    fireEvent.click(ui.getByTestId('offer-carousel-demo-slide'));
    expect(onClick).not.toHaveBeenCalled();
    expect(onView).not.toHaveBeenCalled();
    fireEvent.click(ui.getByRole('button', { name: 'Ir para card promocional 2 de 3' }));
    expect(ui.getByText('Combos e descontos')).toBeTruthy();
    expect(onView).not.toHaveBeenCalled();
    expect(ui.container.querySelector('img, video')).toBeNull();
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
