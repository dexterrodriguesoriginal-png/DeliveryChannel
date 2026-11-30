// @vitest-environment happy-dom
import React from 'react';
import { afterEach, describe, expect, it } from 'vitest';
import { cleanup, render } from '@testing-library/react';
import { ColorsTab } from '../tabs/ColorsTab';
import { ThemeEditorContext } from '../ThemeEditorContext';
import { useThemeDraft } from '../useThemeDraft';
import { useThemeControls } from '../useThemeControls';
import { DEFAULT_DELIVERY_CHANNEL_THEME } from '../../../../lib/theme/themeEngine';
import type { Tenant } from '../../../../types';

afterEach(cleanup);

function Harness() {
  const draft = useThemeDraft(DEFAULT_DELIVERY_CHANNEL_THEME);
  const controls = useThemeControls(draft.draftTokens, draft.updateTokens);
  const activeTenant = { id: 'loja', slug: 'loja', name: 'Loja', theme: DEFAULT_DELIVERY_CHANNEL_THEME } as Tenant;
  return (
    <ThemeEditorContext.Provider value={{ ...draft, ...controls, activeTenant }}>
      <ColorsTab afterBars={<button type="button">Confirmar revisão das barras</button>} />
    </ThemeEditorContext.Provider>
  );
}

describe('ordem dos controles da aba Cores', () => {
  it('deixa o seletor e o editor fino depois da cor principal e das barras', () => {
    const ui = render(<Harness />);
    const main = ui.getByText('Cor principal', { exact: true });
    const bars = ui.getByTestId('system-bars-card');
    const review = ui.getByRole('button', { name: 'Confirmar revisão das barras' });
    const selector = ui.getByText('Selecione o elemento para customizar a cor:');
    const target = ui.getByTestId('palette-target-primary');
    const editor = ui.getByText(/Ajustando:/);
    const follows = (first: Element, second: Element) =>
      Boolean(first.compareDocumentPosition(second) & Node.DOCUMENT_POSITION_FOLLOWING);
    expect(follows(main, bars)).toBe(true);
    expect(follows(bars, review)).toBe(true);
    expect(follows(review, selector)).toBe(true);
    expect(follows(selector, target)).toBe(true);
    expect(follows(target, editor)).toBe(true);
  });
});
