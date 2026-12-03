// @vitest-environment happy-dom
import React from 'react';
import { afterEach, describe, expect, it } from 'vitest';
import { cleanup, fireEvent, render } from '@testing-library/react';
import { ColorsTab } from '../tabs/ColorsTab';
import { ThemeEditorContext } from '../ThemeEditorContext';
import { useThemeDraft } from '../useThemeDraft';
import { useThemeControls } from '../useThemeControls';
import { DEFAULT_DELIVERY_CHANNEL_THEME, themeToTokens, tokensToTheme } from '../../../../lib/theme/themeEngine';
import type { Tenant } from '../../../../types';

afterEach(cleanup);

const customTokens = themeToTokens(DEFAULT_DELIVERY_CHANNEL_THEME);
const legacyPrimary = customTokens.palette.textTitle;
customTokens.palette.primary = legacyPrimary;
const savedTheme = tokensToTheme(customTokens, DEFAULT_DELIVERY_CHANNEL_THEME);

function Harness() {
  const draft = useThemeDraft(savedTheme);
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
    const selector = ui.getByText('Selecione o elemento para customizar a cor:');
    const target = ui.getByTestId('palette-target-accent');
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
    fireEvent.click(ui.getByTestId('palette-target-accent'));
    const color = customTokens.palette.textMain;
    fireEvent.change(ui.getByTestId('palette-color-picker-hex-input'), { target: { value: color } });
    const palette = JSON.parse(ui.getByTestId('draft-palette').textContent!);
    expect(palette.accent).toBe(color);
    expect(palette.primary).toBe(legacyPrimary);
  });
});
