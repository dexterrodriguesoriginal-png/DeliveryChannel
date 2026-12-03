// @vitest-environment happy-dom
import React from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, within } from '@testing-library/react';
import { OwnerBrandChecklist } from '../OwnerBrandChecklist';
import { DEFAULT_DELIVERY_CHANNEL_THEME } from '../../../../lib/theme/themeEngine';
import type { TenantTheme } from '../../../../types';

vi.mock('../../../../components/common/QRCodeCard', () => ({
  QRCodeCard: ({ slug }: { slug: string }) => <div data-testid="existing-qr">{slug}</div>,
}));
afterEach(() => { cleanup(); window.localStorage.clear(); });

/** Entrega 7: o treinamento nasce fechado; os testes de conteúdo abrem o bloco primeiro. */
function renderOpen(ui: React.ReactElement) {
  const result = render(ui);
  fireEvent.click(result.getByRole('button', { name: 'Mostrar treinamento' }));
  return result;
}

const logo = 'https://example.com/logo.png';
const theme = (confirmed: string, url = logo): TenantTheme => ({
  ...DEFAULT_DELIVERY_CHANNEL_THEME,
  logoUrl: url,
  tokens: { ...DEFAULT_DELIVERY_CHANNEL_THEME.tokens, meta: { ...DEFAULT_DELIVERY_CHANNEL_THEME.tokens?.meta, logoConfirmedUrl: confirmed } },
} as TenantTheme);

describe('orientação de marca do dono', () => {
  const props = { draftTheme: theme(logo), savedTheme: theme(logo), barsReviewed: false, previewViewed: false, slug: 'loja', storeName: 'Loja' };
  it('nasce fechado, abre e fecha pelo botão e lembra a escolha', () => {
    const ui = render(<OwnerBrandChecklist {...props} />);
    const button = ui.getByRole('button', { name: 'Mostrar treinamento' });
    expect(button.getAttribute('aria-expanded')).toBe('false');
    expect(ui.queryByText('Sua marca merece ser reconhecida')).toBeNull();
    expect(ui.queryByTestId('brand-training')).toBeNull();
    expect(ui.getByTestId('brand-training-progress').textContent).toBe('1 de 3 conferidos');
    fireEvent.click(button);
    expect(ui.getByText('Sua marca merece ser reconhecida')).toBeTruthy();
    expect(ui.getByTestId('brand-training')).toBeTruthy();
    const hide = ui.getByRole('button', { name: 'Esconder treinamento' });
    expect(hide.getAttribute('aria-expanded')).toBe('true');
    expect(document.getElementById(hide.getAttribute('aria-controls') || '')).toBe(ui.getByTestId('brand-training-body'));
    expect(window.localStorage.getItem('dc.themeEditor.brandTrainingOpen')).toBe('1');
    cleanup();
    const again = render(<OwnerBrandChecklist {...props} />);
    expect(again.getByRole('button', { name: 'Esconder treinamento' })).toBeTruthy();
    fireEvent.click(again.getByRole('button', { name: 'Esconder treinamento' }));
    expect(again.queryByTestId('brand-training-body')).toBeNull();
    expect(window.localStorage.getItem('dc.themeEditor.brandTrainingOpen')).toBe('0');
  });
  it('orienta sem bloquear a divulgação e encaminha à confirmação existente', () => {
    const ui = renderOpen(<OwnerBrandChecklist {...props} draftTheme={theme('')} savedTheme={theme('')} />);
    expect(ui.getByText('Sua marca merece ser reconhecida')).toBeTruthy();
    expect(ui.getByText(/WhatsApp/)).toBeTruthy();
    expect(ui.getByTestId('brand-step-identity').textContent).toContain('pendente');
    expect(ui.queryByTestId('brand-share-highlight')).toBeNull();
    expect(ui.queryByRole('button', { name: 'Revisar logo' })).toBeNull();
    expect(ui.queryByRole('button', { name: 'Revisar cores' })).toBeNull();
    expect(ui.queryByRole('button', { name: 'Ver prévia' })).toBeNull();
    expect(ui.getByTestId('owner-brand-checklist').classList.contains('bg-emerald-50')).toBe(true);
    expect(ui.getByTestId('owner-brand-checklist').classList.contains('border-emerald-200')).toBe(true);
  });
  it('não conclui logo confirmada somente no rascunho ou trocada sem salvar', () => {
    const ui = renderOpen(<OwnerBrandChecklist {...props} savedTheme={theme('')} barsReviewed previewViewed />);
    expect(ui.queryByTestId('brand-share-highlight')).toBeNull();
    ui.rerender(<OwnerBrandChecklist {...props} draftTheme={theme('https://example.com/new.png', 'https://example.com/new.png')} barsReviewed previewViewed />);
    expect(ui.queryByTestId('brand-share-highlight')).toBeNull();
  });
  it('destaca divulgação apenas com os três passos e reutiliza QRCodeCard', () => {
    const ui = renderOpen(<OwnerBrandChecklist {...props} barsReviewed />);
    expect(ui.queryByTestId('brand-share-highlight')).toBeNull();
    ui.rerender(<OwnerBrandChecklist {...props} previewViewed />);
    expect(ui.queryByTestId('brand-share-highlight')).toBeNull();
    ui.rerender(<OwnerBrandChecklist {...props} barsReviewed previewViewed />);
    expect(ui.getByTestId('brand-share-highlight')).toBeTruthy();
    fireEvent.click(ui.getByText('Divulgar meu aplicativo'));
    expect(ui.getByTestId('existing-qr').textContent).toBe('loja');
  });
  it('guia o dono pelas quatro etapas sem bloquear o checklist', () => {
    const ui = renderOpen(<OwnerBrandChecklist {...props} />);
    const training = within(ui.getByTestId('brand-training'));
    expect(training.getByText('Como montar a marca do seu app')).toBeTruthy();
    expect(training.queryByText('Etapa 1 de 4')).toBeNull();
    fireEvent.click(training.getByRole('button', { name: 'Começar passo a passo' }));
    expect(training.getByText('Etapa 1 de 4')).toBeTruthy();
    expect((training.getByRole('button', { name: 'Voltar' }) as HTMLButtonElement).disabled).toBe(true);
    fireEvent.click(training.getByRole('button', { name: 'Próxima etapa' }));
    expect(training.getByText('2. Escolha uma logo memorável')).toBeTruthy();
    fireEvent.click(training.getByRole('button', { name: 'Próxima etapa' }));
    expect(training.getByText(/recomendamos branco, preto ou cinza neutro/)).toBeTruthy();
    expect(training.getByText(/Black Friday/)).toBeTruthy();
    fireEvent.click(training.getByRole('button', { name: 'Próxima etapa' }));
    expect(training.getByText(/Em instalações compatíveis, o ícone pode levar 24 a 72 horas/)).toBeTruthy();
    expect(training.getByText(/Cardápio, preços, banners e promoções atualizam na hora/)).toBeTruthy();
    fireEvent.click(training.getByRole('button', { name: 'Voltar' }));
    expect(training.getByText('Etapa 3 de 4')).toBeTruthy();
    fireEvent.click(training.getByRole('button', { name: 'Próxima etapa' }));
    fireEvent.click(training.getByRole('button', { name: 'Concluir treinamento' }));
    expect(training.queryByText('Etapa 4 de 4')).toBeNull();
    expect(ui.getByTestId('brand-step-identity')).toBeTruthy();
    expect(ui.queryByTestId('brand-share-highlight')).toBeNull();
  });
  it('seleciona as três áreas diretamente no celular e pelos atalhos acessíveis', () => {
    const ui = renderOpen(<OwnerBrandChecklist {...props} />);
    const phone = within(ui.getByTestId('brand-phone'));
    const icon = phone.getAllByRole('button', { name: 'Ícone na tela inicial' })[0].firstElementChild;
    expect(icon?.classList.contains('rounded-full')).toBe(true);
    expect(icon?.classList.contains('rounded-xl')).toBe(false);
    const explanation = ui.getByTestId('brand-phone-explanation');
    const areas = within(phone.getByRole('group', { name: 'Áreas do celular' }));
    expect(explanation.textContent).toContain('24 a 72 horas');
    fireEvent.click(phone.getAllByRole('button', { name: 'Barra de status (topo)' })[0]);
    expect(explanation.textContent).toContain('hora, sinal e bateria');
    expect(areas.getByRole('button', { name: 'Barra de status (topo)' }).getAttribute('aria-pressed')).toBe('true');
    fireEvent.click(phone.getAllByRole('button', { name: 'Barra de navegação (inferior)' })[0]);
    expect(explanation.textContent).toContain('não muda em tempo real');
    expect(explanation.textContent).toContain('cinza neutro');
    fireEvent.click(areas.getByRole('button', { name: 'Ícone na tela inicial' }));
    expect(explanation.textContent).toContain('instalação original');
    expect(phone.getAllByRole('button', { name: 'Ícone na tela inicial' })[0].getAttribute('aria-pressed')).toBe('true');
  });

  it('mostra o texto aprovado com as duas listas destacadas e abre o guia pelo link', () => {
    const ui = renderOpen(<OwnerBrandChecklist {...props} />);
    const text = ui.getByTestId('owner-brand-checklist').textContent || '';
    expect(text).toContain('Pense no verde do WhatsApp, no amarelo e preto da 99 e no vermelho do iFood. Essas marcas são reconhecidas de longe porque mantêm sempre a mesma logo e as mesmas cores. Com a sua loja funciona igual: uma identidade consistente ajuda seus clientes a reconhecerem e lembrarem de você.');
    expect(ui.getByTestId('brand-list-live').textContent).toBe('Você pode mudar quando quiser, e aparece na hora para o cliente: cardápio, preços, banners, promoções, fundo da tela, cor dos cartões, cores dos textos e dos botões.');
    expect(ui.getByTestId('brand-list-installed').textContent).toBe('Escolha com cuidado antes de divulgar: a logo (que vira o ícone na tela inicial do cliente), a tela de abertura e as cores da barra de status (a de cima do celular) e da barra de navegação (a de baixo). Quando o cliente instala o aplicativo, o Android grava essas partes no celular. Isso não é uma limitação só nossa: nenhum aplicativo consegue trocar o ícone ou as barras de quem já instalou. Por isso, se precisar mudar, o ideal é fazer no máximo uma vez por ano.');
    expect(ui.getByTestId('brand-list-live').className).toContain('border-emerald-300');
    expect(ui.getByTestId('brand-list-installed').className).toContain('bg-amber-50');
    expect(ui.getByTestId('brand-installed-summary').textContent).toBe('Você pode mudar tudo no aplicativo e a mudança aparece na hora para o cliente, menos duas coisas: a logo, que vira o ícone na tela inicial, e a barra de navegação, a barra de baixo do celular. O Android, sistema do Google, grava essas duas partes quando o cliente instala o aplicativo. Se você mudar a logo ou a barra de navegação depois, o cliente continua comprando normalmente, mas só vê a novidade quando baixar a nova versão ou instalar o aplicativo de novo. Clique aqui para saber mais');
    expect(text).not.toContain('Uma identidade consistente ajuda seus clientes a reconhecerem sua loja.');
    expect(ui.queryByRole('dialog')).toBeNull();
    fireEvent.click(ui.getByRole('button', { name: 'Clique aqui para saber mais' }));
    const dialog = ui.getByRole('dialog', { name: 'Guia de identidade do app' });
    for (const topic of ['1. Identidade e ícone', '2. Barras do celular', '3. Temas e cores internas', '4. Prévia ao vivo', '5. Divulgação e QR Code', '6. Atualização para clientes antigos']) {
      expect(within(dialog).getByText(topic)).toBeTruthy();
    }
    fireEvent.click(within(dialog).getByRole('button', { name: 'Fechar' }));
    expect(ui.queryByRole('dialog')).toBeNull();
  });

  it('o guia tem botão em cada cartão, abrir todas e uma FAQ longa', () => {
    const ui = renderOpen(<OwnerBrandChecklist {...props} />);
    fireEvent.click(ui.getByRole('button', { name: 'Clique aqui para saber mais' }));
    const dialog = within(ui.getByRole('dialog', { name: 'Guia de identidade do app' }));
    const card = within(ui.getByTestId('brand-topic-bars'));
    expect(ui.queryByTestId('brand-topic-bars-details')).toBeNull();
    const toggle = card.getByRole('button', { name: /Ver explicação/ });
    expect(toggle.getAttribute('aria-expanded')).toBe('false');
    fireEvent.click(toggle);
    const details = ui.getByTestId('brand-topic-bars-details');
    expect(details.textContent).toContain('não muda em tempo real');
    expect(details.textContent).toContain('Por que o aviso âmbar fala das duas barras');
    expect(card.getByRole('button', { name: /Esconder explicação/ }).getAttribute('aria-expanded')).toBe('true');
    fireEvent.click(card.getByRole('button', { name: /Esconder explicação/ }));
    expect(ui.queryByTestId('brand-topic-bars-details')).toBeNull();
    const faq = within(ui.getByTestId('brand-faq'));
    const questions = faq.getAllByRole('button');
    expect(questions.length).toBeGreaterThanOrEqual(12);
    expect(faq.queryByText(/sem garantia/)).toBeNull();
    fireEvent.click(faq.getByRole('button', { name: 'Quanto tempo o ícone demora para trocar sozinho?' }));
    expect(faq.getByText(/24 a 72 horas, sem garantia/)).toBeTruthy();
    fireEvent.click(dialog.getByRole('button', { name: 'Abrir todas' }));
    for (const id of ['identity', 'bars', 'themes', 'preview', 'share', 'update']) expect(ui.getByTestId(`brand-topic-${id}-details`)).toBeTruthy();
    expect(questions.every(button => button.getAttribute('aria-expanded') === 'true')).toBe(true);
    fireEvent.click(dialog.getByRole('button', { name: 'Fechar todas' }));
    expect(ui.queryByTestId('brand-topic-identity-details')).toBeNull();
  });
});
