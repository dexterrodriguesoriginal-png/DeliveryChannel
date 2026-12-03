// @vitest-environment happy-dom
import React from 'react';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { Product, ProductOptionGroup } from '../../../types';

const h = vi.hoisted(() => ({
  load: vi.fn(), recommend: vi.fn(), impression: vi.fn(), accept: vi.fn(), conversion: vi.fn(), create: vi.fn(), toast: vi.fn(),
  user: null as null | { id: string; email: string; user_metadata: { name: string } },
  presentationEnabled: false,
  channels: new Map<string, { on: ReturnType<typeof vi.fn>; subscribe: ReturnType<typeof vi.fn> }>(),
}));
vi.mock('../../../context/AuthContext', () => ({ useAuth: () => ({ supabaseUser: h.user, activeTenant: null }) }));
vi.mock('../../../context/ToastContext', () => ({ useToast: () => ({ showToast: h.toast }) }));
vi.mock('../../../lib/supabase', () => ({ isSupabaseConfigured: true, supabase: {
  rpc: vi.fn(async () => ({ data: null, error: null })),
  channel: (name: string) => {
    if (h.channels.has(name)) return h.channels.get(name);
    const channel = { on: vi.fn(() => channel), subscribe: vi.fn(() => channel) };
    h.channels.set(name, channel); return channel;
  }, removeChannel: vi.fn(),
} }));
vi.mock('../../../repositories/publicStoreRepository', () => ({ publicStoreRepository: { loadPublicStore: (...args: unknown[]) => h.load(...args) } }));
vi.mock('../../../repositories/upsellRepository', async importOriginal => ({ ...await importOriginal<typeof import('../../../repositories/upsellRepository')>(), upsellRepository: {
  recommend: (...args: unknown[]) => h.recommend(...args), impression: (...args: unknown[]) => h.impression(...args),
  accept: (...args: unknown[]) => h.accept(...args), recordConversion: (...args: unknown[]) => h.conversion(...args),
} }));
vi.mock('../../../repositories/tenantModuleRepository', () => ({ tenantModuleRepository: { getPublicEnabled: async () => new Set(h.presentationEnabled ? ['delivery', 'pickup', 'addons', 'store_presentation'] : ['delivery', 'pickup', 'addons']) } }));
vi.mock('../../../repositories/productOptionRepository', () => ({ productOptionRepository: { getPublicForProducts: async () => new Map([['configured', [group]]]) } }));
vi.mock('../../../repositories/customerRepository', () => ({ customerRepository: { getCustomerByUserId: async () => null } }));
vi.mock('../../../repositories/orderRepository', () => ({ orderRepository: { getCustomerOrders: async () => [], subscribeToCustomerOrders: () => () => {} } }));
vi.mock('../../../services/orderService', () => ({ orderService: { createPublic: (...args: unknown[]) => h.create(...args) } }));
vi.mock('../../../components/client/PromotionalCheckoutModal', () => ({ PromotionalCheckoutModal: ({ isOpen, offer }: { isOpen: boolean; offer: { id: string } }) => isOpen ? <div data-testid="promo-checkout-open">{offer.id}</div> : null }));
vi.mock('../../../lib/pwa/applyStoreIdentity', () => ({ applyStoreIdentity: vi.fn().mockResolvedValue({}) }));
vi.mock('../../../lib/theme/themeEngine', async importOriginal => ({ ...await importOriginal<typeof import('../../../lib/theme/themeEngine')>(), SAFE_FONT_FAMILIES: [] }));
vi.mock('../../../components/client/InstallStoreAppHint', () => ({ InstallStoreAppHint: () => null }));
vi.mock('../../../components/client/OrderPixPanel', () => ({ OrderPixPanel: () => null }));
vi.mock('../../../components/client/OnlineOrderPaymentPanel', () => ({ OnlineOrderPaymentPanel: () => null }));
vi.mock('../../../components/client/OnlinePaymentOptions', () => ({ OnlinePaymentOptions: () => null }));
vi.mock('../../../components/storefront/ThemedProductList', () => ({ ThemedProductList: ({ products, onAddToCart }: { products: Product[]; onAddToCart: (p: Product) => void }) => <div>{products.map(product => <button type="button" key={product.id} onClick={() => onAddToCart(product)}>Adicionar {product.name}</button>)}</div> }));

import { ClientApp } from '../ClientApp';

const group: ProductOptionGroup = {
  id: 'extra', tenantId: 'tenant-a', name: 'Escolha o complemento', type: 'STANDARD', minSelect: 1, maxSelect: 1,
  allowRepeat: false, active: true, pricingRule: 'SUM', sort: 0,
  options: [{ id: 'milk', groupId: 'extra', tenantId: 'tenant-a', name: 'Leite integral', extraPriceCents: 250, active: true, soldOut: false, sort: 0 }],
};
const products: Product[] = [
  { id: 'burger', tenantId: 'tenant-a', categoryId: 'main', name: 'Hambúrguer da casa', description: 'Da casa', price: 30,
    imageUrl: '', isActive: true, isAvailable: true, stockQuantity: 20, unit: 'un' },
  { id: 'juice', tenantId: 'tenant-a', categoryId: 'drinks', name: 'Suco natural', description: 'Fresco', price: 8,
    imageUrl: '', isActive: true, isAvailable: true, stockQuantity: 20, unit: 'copo' },
  { id: 'configured', tenantId: 'tenant-a', categoryId: 'drinks', name: 'Café especial', description: 'Escolha o leite', price: 10,
    imageUrl: '', isActive: true, isAvailable: true, stockQuantity: 20, unit: 'copo' },
];
const store = (slug = 'loja-a', tenantId = 'tenant-a') => ({
  tenant: { id: tenantId, slug, name: 'Café da Praça', phone: '', email: '', category: 'RESTAURANTE', status: 'ACTIVE' },
  theme: { storeName: 'Café da Praça', primaryColor: '#166534', secondaryColor: '#14532d', backgroundColor: '#ffffff', cardColor: '#ffffff', textColor: '#0f172a', borderRadius: '1rem', tagline: '' },
  settings: { isOpen: true, minOrderValue: 0, deliveryFee: 0, estimatedDeliveryTime: '30 min', address: 'Rua da Praça', city: 'São Paulo', phoneWhatsApp: '', deliveryEnabled: true, pickupEnabled: true },
  categories: [{ id: 'main', tenantId, name: 'Lanches', isActive: true, order: 0 }, { id: 'drinks', tenantId, name: 'Bebidas', isActive: true, order: 1 }],
  products: products.map(product => ({ ...product, tenantId })), offers: [], campaigns: [], promotionCarousels: [], serverTimeOffsetMs: 0,
});
const offer = (productId = 'juice') => ({ offerToken: 'offer-a', suggestions: [{ productId, reason: 'Combina com seu pedido' }] });

beforeEach(() => {
  vi.clearAllMocks(); h.channels.clear(); localStorage.clear(); sessionStorage.clear(); h.user = null; h.presentationEnabled = false;
  window.history.replaceState(null, '', '/app/loja-a'); window.scrollTo = vi.fn();
  h.load.mockResolvedValue({ status: 'ok', data: store() });
  h.recommend.mockResolvedValue(offer()); h.impression.mockResolvedValue(undefined); h.accept.mockResolvedValue(undefined); h.conversion.mockResolvedValue(undefined);
  h.create.mockResolvedValue({ id: 'order-real', tenantId: 'tenant-a', orderNumber: 12, status: 'PENDING', paymentStatus: 'PENDING', paymentMethod: 'PIX', fulfillmentType: 'PICKUP', total: 38,
    items: [], createdAt: '2026-11-05T12:00:00Z', deliveryAddress: 'Retirada no balcão', customerName: 'Ana', customerPhone: '11999990000' });
});
afterEach(cleanup);


const card = (id: string, extra: Record<string, unknown>) => ({
  id, tenantId: 'tenant-a', source: 'OFFER', title: `Título ${id}`, subtitle: `Subtítulo ${id}`, isActive: true, order: 0, noEndDate: true,
  mediaType: 'IMAGE', imageUrl: `https://cdn.test/${id}.webp`, mediaUrl: `https://cdn.test/${id}.webp`, durationSeconds: 5, ...extra,
});

describe('Entrega 7: cards promocionais na vitrine', () => {
  it('sem card ativo mostra só as artes de exemplo, sem texto por cima e sem abrir nada', async () => {
    render(<ClientApp />);
    const image = await screen.findByTestId('offer-carousel-demo-image') as HTMLImageElement;
    expect(image.getAttribute('src')).toBe('/demo/cards/promo-exemplo-1.jpg');
    const slide = screen.getByTestId('offer-carousel-demo-slide');
    expect(slide.textContent).toBe('');
    expect(screen.queryByText('Exemplo')).toBeNull();
    expect(screen.getAllByRole('button', { name: /Ir para card promocional/ })).toHaveLength(3);
    fireEvent.click(image);
    expect(screen.queryByTestId('promo-checkout-open')).toBeNull();
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('card real com Checkout promocional abre a compra da promoção ao tocar, sem desenhar o nome por cima', async () => {
    h.load.mockResolvedValue({ status: 'ok', data: { ...store(), offers: [card('promo-1', { destinationType: 'CUSTOM_OFFER', hasPromoCheckout: true, promoPrice: 19.9 })] } });
    render(<ClientApp />);
    const image = await screen.findByTestId('offer-carousel-image');
    expect(screen.queryByText('Título promo-1')).toBeNull();
    expect(screen.queryByText('Subtítulo promo-1')).toBeNull();
    fireEvent.click(image);
    expect((await screen.findByTestId('promo-checkout-open')).textContent).toBe('promo-1');
  });

  it('card real com Produto da loja abre o produto ao tocar', async () => {
    h.load.mockResolvedValue({ status: 'ok', data: { ...store(), offers: [card('prod-1', { destinationType: 'PRODUCT', productId: 'juice' })] } });
    render(<ClientApp />);
    fireEvent.click(await screen.findByTestId('offer-carousel-image'));
    expect((await screen.findAllByRole('heading', { name: 'Suco natural' })).length).toBeGreaterThan(0);
    expect(screen.queryByTestId('promo-checkout-open')).toBeNull();
  });

  it('card real sem mídia não escreve o nome do card', async () => {
    h.load.mockResolvedValue({ status: 'ok', data: { ...store(), offers: [card('vazio', { destinationType: 'BANNER_ONLY', imageUrl: '', mediaUrl: '' })] } });
    render(<ClientApp />);
    const empty = await screen.findByTestId('offer-carousel-empty-media');
    expect(empty.textContent).toBe('');
    expect(screen.queryByText('Título vazio')).toBeNull();
  });
});
