// @vitest-environment happy-dom
import React from 'react';
import { afterEach, describe, expect, it } from 'vitest';
import { act, cleanup, fireEvent, render, within } from '@testing-library/react';
import { ColorsTab } from '../tabs/ColorsTab';
import { ThemeEditorContext } from '../ThemeEditorContext';
import { useThemeDraft } from '../useThemeDraft';
import { useThemeControls } from '../useThemeControls';
import { DEFAULT_DELIVERY_CHANNEL_THEME, generateCssVariables, paletteColor, themeToTokens, tokensToTheme } from '../../../../lib/theme/themeEngine';
import { filterTemplates } from '../../../../lib/theme/templates/catalog';
import type { Tenant } from '../../../../types';

afterEach(() => { cleanup(); localStorage.clear(); });

const customTokens = themeToTokens(DEFAULT_DELIVERY_CHANNEL_THEME);
const legacyPrimary = customTokens.palette.textTitle;
customTokens.palette.primary = legacyPrimary;
const savedTheme = tokensToTheme(customTokens, DEFAULT_DELIVERY_CHANNEL_THEME);

let api: ReturnType<typeof useThemeDraft>;
function Harness() {
  const draft = useThemeDraft(savedTheme);
  api = draft;
  const controls = useThemeControls(draft.draftTokens, draft.updateTokens);
  const activeTenant = { id: 'loja', slug: 'loja', name: 'Loja', theme: savedTheme } as Tenant;
  return (
    <ThemeEditorContext.Provider value={{ ...draft, ...controls, activeTenant }}>
      <ColorsTab afterBars={<button type="button">Confirmar revisão das barras</button>} />
      <output data-testid="draft-palette">{JSON.stringify(draft.draftTokens.palette)}</output>
    </ThemeEditorContext.Provider>
  );
}

describe('ordem dos controles da aba Cores', () => {
  it('remove os controles de Cor Principal e deixa o editor fino depois das barras', () => {
    const ui = render(<Harness />);
    const main = ui.getByText('Cores da sua loja', { exact: true });
    expect(ui.queryByText(/^cor principal$/i)).toBeNull();
    expect(ui.queryByTestId('primary-color-picker-root')).toBeNull();
    expect(ui.queryByTestId('palette-target-primary')).toBeNull();
    expect(ui.queryByText('Cor Hexadecimal de Cor Principal')).toBeNull();
    const bars = ui.getByTestId('system-bars-card');
    const review = ui.getByRole('button', { name: 'Confirmar revisão das barras' });
    const selector = ui.getByText('Mude as cores do seu jeito');
    const target = ui.getByTestId('palette-target-accent');
    expect(ui.queryByText(/Ajustando:/)).toBeNull();
    expect(ui.queryByTestId('palette-color-picker-hex-input')).toBeNull();
    fireEvent.click(target);
    const editor = ui.getByText(/Ajustando:/);
    const follows = (first: Element, second: Element) =>
      Boolean(first.compareDocumentPosition(second) & Node.DOCUMENT_POSITION_FOLLOWING);
    expect(follows(main, bars)).toBe(true);
    expect(follows(bars, review)).toBe(true);
    expect(follows(review, selector)).toBe(true);
    expect(follows(selector, target)).toBe(true);
    expect(follows(target, editor)).toBe(true);
    expect(editor.textContent).toContain('Selo de desconto (% OFF)');
    expect(JSON.parse(ui.getByTestId('draft-palette').textContent!).primary).toBe(legacyPrimary);
    const color = customTokens.palette.textMain;
    fireEvent.change(ui.getByTestId('palette-color-picker-hex-input'), { target: { value: color } });
    const palette = JSON.parse(ui.getByTestId('draft-palette').textContent!);
    expect(palette.accent).toBe(color);
    expect(palette.primary).toBe(legacyPrimary);
  });
  it('mostra só controles com efeito visível e mantém os tokens ocultos no rascunho', () => {
    const ui = render(<Harness />);
    expect(ui.queryByTestId('palette-target-secondary')).toBeNull();
    expect(ui.queryByTestId('palette-target-bgMenu')).toBeNull();
    const selos = ui.getByText('Selos', { selector: 'legend' }).closest('fieldset') as HTMLElement;
    expect(within(selos).getByTestId('palette-target-accent')).toBeTruthy();
    expect(ui.queryByText('Marca', { selector: 'legend' })).toBeNull();
    const palette = JSON.parse(ui.getByTestId('draft-palette').textContent!);
    expect(palette.secondary).toBe(customTokens.palette.secondary);
    expect(palette.bgMenu).toBe(customTokens.palette.bgMenu);
  });
  it('mudar a cor atualiza rascunho, variável CSS e quadradinho; aplicar modelo atualiza todos os quadradinhos', () => {
    const ui = render(<Harness />);
    fireEvent.click(ui.getByTestId('palette-target-textMain'));
    const color = '#7a1f5c';
    fireEvent.change(ui.getByTestId('palette-color-picker-hex-input'), { target: { value: color } });
    expect(api.draftTokens.palette.textMain).toBe(color);
    expect(generateCssVariables(api.draftTokens)['--dc-text-main']).toBe(color);
    const tile = ui.getByTestId('palette-target-textMain');
    expect((tile.querySelector('span') as HTMLElement).style.backgroundColor.toLowerCase()).toBe(color);
    expect(tile.textContent).toContain(color);
    const template = filterTemplates().find(t => t.tokens.palette.textMain !== color)!;
    act(() => api.applyTemplate(template));
    const tiles = ui.container.querySelectorAll('[data-testid^="palette-target-"]');
    expect(tiles.length).toBeGreaterThan(5);
    for (const node of tiles) {
      const id = node.getAttribute('data-testid')!.replace('palette-target-', '') as keyof typeof template.tokens.palette;
      expect((node.querySelector('span') as HTMLElement).style.backgroundColor.toLowerCase()).toBe(paletteColor(api.draftTokens.palette, id).toLowerCase());
      expect(paletteColor(api.draftTokens.palette, id).toLowerCase()).toBe(paletteColor(template.tokens.palette, id).toLowerCase());
    }
  });
  it('cada quadrado tem nome claro e muda só a sua parte (pesquisa ≠ descrição, nome da loja ≠ produto ≠ categoria)', () => {
    const ui = render(<Harness />);
    const label = (id: string) => ui.getByTestId(`palette-target-${id}`).querySelector('p')!.textContent;
    expect(label('textMain')).toBe('Descrição do produto');
    expect(label('textSearch')).toBe('Texto da barra de pesquisa');
    expect(label('textStoreName')).toBe('Nome da loja');
    expect(label('textTitle')).toBe('Nome do produto');
    expect(label('textCategory')).toBe('Texto dos botões de categoria');
    expect(ui.queryByText('Texto Principal')).toBeNull();
    expect(ui.queryByText('Título Principal')).toBeNull();
    // Sem escolha, o quadrado novo mostra a cor herdada.
    expect(ui.getByTestId('palette-target-textSearch').textContent).toContain(customTokens.palette.textMain);
    const before = generateCssVariables(api.draftTokens);
    for (const [id, cssVar, hex] of [
      ['textSearch', '--dc-text-search', '#102030'], ['textMain', '--dc-text-main', '#203040'], ['textStoreName', '--dc-text-store-name', '#304050'],
      ['textTitle', '--dc-text-title', '#405060'], ['textCategory', '--dc-text-category', '#506070'],
    ] as const) {
      fireEvent.click(ui.getByTestId(`palette-target-${id}`));
      const snapshot = generateCssVariables(api.draftTokens);
      fireEvent.change(ui.getByTestId('palette-color-picker-hex-input'), { target: { value: hex } });
      const after = generateCssVariables(api.draftTokens);
      expect(Object.keys(after).filter(name => after[name] !== snapshot[name]), id).toEqual([cssVar]);
      fireEvent.click(within(ui.getByTestId('floating-color-card')).getByRole('button', { name: 'Fechar' }));
    }
    expect(before['--dc-text-search']).toBe(before['--dc-text-main']);
  });
  it('mudar a descrição sem nunca ter mexido na pesquisa não arrasta a pesquisa nem a quantidade', () => {
    const ui = render(<Harness />);
    const old = customTokens.palette.textMain;
    fireEvent.click(ui.getByTestId('palette-target-textMain'));
    fireEvent.change(ui.getByTestId('palette-color-picker-hex-input'), { target: { value: '#7c2d12' } });
    const vars = generateCssVariables(api.draftTokens);
    expect(vars['--dc-text-main']).toBe('#7c2d12');
    expect(vars['--dc-text-search']).toBe(old);
    expect(vars['--dc-text-quantity']).toBe(old);
    fireEvent.click(ui.getByTestId('palette-target-textTitle'));
    fireEvent.change(ui.getByTestId('palette-color-picker-hex-input'), { target: { value: '#1e3a8a' } });
    const next = generateCssVariables(api.draftTokens);
    expect(next['--dc-text-title']).toBe('#1e3a8a');
    expect(next['--dc-text-store-name']).toBe(customTokens.palette.textTitle);
    expect(next['--dc-text-category']).toBe(customTokens.palette.textTitle);
  });
  it('abre o cartão flutuante ao tocar numa cor e fecha por Fechar, Esc ou novo toque, devolvendo o foco', () => {
    const ui = render(<Harness />);
    const accent = ui.getByTestId('palette-target-accent');
    expect(ui.queryByTestId('floating-color-card')).toBeNull();
    fireEvent.click(accent);
    const card = ui.getByTestId('floating-color-card');
    expect(card.getAttribute('role')).toBe('dialog');
    expect(card.getAttribute('aria-modal')).toBe('false');
    expect(card.textContent).toContain('Ajustando: Selo de desconto (% OFF)');
    expect(accent.getAttribute('aria-expanded')).toBe('true');
    fireEvent.change(ui.getByTestId('palette-color-picker-hex-input'), { target: { value: '#5b21b6' } });
    expect(JSON.parse(ui.getByTestId('draft-palette').textContent!).accent).toBe('#5b21b6');
    expect(accent.textContent?.toLowerCase()).toContain('#5b21b6');
    fireEvent.click(ui.getByTestId('palette-target-textMain'));
    expect(ui.getByTestId('floating-color-card').textContent).not.toContain('Selo de desconto');
    expect(ui.getAllByTestId('floating-color-card')).toHaveLength(1);
    fireEvent.click(within(ui.getByTestId('floating-color-card')).getByRole('button', { name: 'Fechar' }));
    expect(ui.queryByTestId('floating-color-card')).toBeNull();
    expect(document.activeElement).toBe(ui.getByTestId('palette-target-textMain'));
    fireEvent.click(accent);
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(ui.queryByTestId('floating-color-card')).toBeNull();
    expect(document.activeElement).toBe(accent);
    fireEvent.click(accent);
    fireEvent.click(accent);
    expect(ui.queryByTestId('floating-color-card')).toBeNull();
    expect(accent.getAttribute('aria-expanded')).toBe('false');
  });
});
