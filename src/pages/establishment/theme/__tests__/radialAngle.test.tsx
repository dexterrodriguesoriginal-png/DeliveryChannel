// @vitest-environment happy-dom
import React from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { act, cleanup, fireEvent, render } from '@testing-library/react';
import { BackgroundsTab } from '../tabs/BackgroundsTab';
import { ThemeEditorContext } from '../ThemeEditorContext';
import { useThemeDraft } from '../useThemeDraft';
import { useThemeControls } from '../useThemeControls';
import { DEFAULT_DELIVERY_CHANNEL_THEME, formatCssBackground, themeToTokens, tokensToTheme } from '../../../../lib/theme/themeEngine';
import type { Tenant, TenantTheme } from '../../../../types';
import type { BackgroundStyleConfig } from '../../../../types/theme';

vi.mock('../../../../lib/supabase', () => ({ supabase: {} }));
afterEach(() => { cleanup(); localStorage.clear(); });

function themeWith(general: Partial<BackgroundStyleConfig> | null): TenantTheme {
  if (!general) return DEFAULT_DELIVERY_CHANNEL_THEME;
  const tokens = themeToTokens(DEFAULT_DELIVERY_CHANNEL_THEME);
  tokens.backgrounds.general = { ...tokens.backgrounds.general, ...general } as BackgroundStyleConfig;
  return JSON.parse(JSON.stringify(tokensToTheme(tokens, DEFAULT_DELIVERY_CHANNEL_THEME)));
}

let api: ReturnType<typeof useThemeDraft>;
function Harness({ saved }: { saved: TenantTheme }) {
  const draft = useThemeDraft(saved);
  api = draft;
  const controls = useThemeControls(draft.draftTokens, draft.updateTokens);
  const activeTenant = { id: 'loja', slug: 'loja', theme: saved } as Tenant;
  return <ThemeEditorContext.Provider value={{ ...draft, ...controls, activeTenant }}>
    <BackgroundsTab />
    <output data-testid="bg-state">{JSON.stringify(draft.draftTokens.backgrounds.general)}</output>
    <output data-testid="dirty">{String(draft.isDirty)}</output>
  </ThemeEditorContext.Provider>;
}

const radial = { type: 'gradient-radial' as const, gradientColors: ['#111111', '#eeeeee'], gradientStops: 2, radialPosition: 'top left' as const, radialAngle: 90, angle: 45 };

describe('editor só com gradiente linear e radial salvo preservado', () => {
  it('não oferece mais o tipo radial nem as 9 posições', () => {
    const ui = render(<Harness saved={themeWith(null)} />);
    expect(ui.queryByTestId('bg-type-gradient-radial')).toBeNull();
    expect(ui.queryByTestId('bg-radial-saved')).toBeNull();
    fireEvent.click(ui.getByTestId('bg-type-gradient-linear'));
    expect(ui.container.querySelector('[data-testid^="gradient-radial"]')).toBeNull();
    expect(ui.getByTestId('gradient-angle-control')).toBeTruthy();
    expect(ui.queryByTestId('gradient-angle-slider')).toBeNull();
    expect(ui.getAllByTestId('gradient-angle-range')).toHaveLength(1);
  });

  it('radial salvo abre sem escrever no rascunho, com aviso e sem controle de ângulo', () => {
    const saved = themeWith(radial);
    const savedGeneral = themeToTokens(saved).backgrounds.general;
    const ui = render(<Harness saved={saved} />);
    expect(ui.getByTestId('dirty').textContent).toBe('false');
    expect(JSON.parse(ui.getByTestId('bg-state').textContent!)).toEqual(JSON.parse(JSON.stringify(savedGeneral)));
    expect(ui.getByTestId('gradient-preview-bar').style.backgroundImage).toContain('circle at 100% 50%');
    const chip = ui.getByTestId('bg-radial-saved');
    expect(chip.getAttribute('aria-pressed')).toBe('true');
    expect(chip.getAttribute('aria-disabled')).toBe('true');
    expect(ui.getByTestId('bg-radial-notice').textContent).toContain('continua igual no app');
    expect(ui.queryByTestId('gradient-angle-control')).toBeNull();
  });

  it('converter mantém cores, usa o ângulo residual e Desfazer volta ao radial', () => {
    const ui = render(<Harness saved={themeWith(radial)} />);
    const state = () => JSON.parse(ui.getByTestId('bg-state').textContent!);
    fireEvent.click(ui.getByTestId('bg-radial-convert'));
    expect(state()).toMatchObject({ type: 'gradient-linear', angle: 45, gradientColors: ['#111111', '#eeeeee'], radialAngle: 90 });
    expect(ui.queryByTestId('bg-radial-saved')).toBeNull();
    expect(ui.getByTestId('gradient-preview-bar').style.backgroundImage).toContain('45deg');
    act(() => api.undo());
    expect(state()).toMatchObject({ type: 'gradient-radial', radialAngle: 90, angle: 45 });
    expect(ui.getByTestId('bg-radial-saved')).toBeTruthy();
  });

  it('sem ângulo residual converte com 135 e o chip Gradiente Linear faz o mesmo', () => {
    const { angle: _drop, ...noAngle } = radial;
    const ui = render(<Harness saved={themeWith({ ...noAngle, angle: undefined })} />);
    const state = () => JSON.parse(ui.getByTestId('bg-state').textContent!);
    fireEvent.click(ui.getByTestId('bg-type-gradient-linear'));
    expect(state()).toMatchObject({ type: 'gradient-linear', angle: 135 });
  });

  it('editar a cor de uma parada mantém o radial', () => {
    const ui = render(<Harness saved={themeWith(radial)} />);
    const state = () => JSON.parse(ui.getByTestId('bg-state').textContent!);
    fireEvent.change(ui.getByTestId('gradient-picker-stop-1-hex-input'), { target: { value: '#222222' } });
    expect(state().type).toBe('gradient-radial');
    expect(state().gradientColors[0]).toBe('#222222');
    expect(state().radialAngle).toBe(90);
  });

  it('ida e volta do tema radial salvo gera exatamente o mesmo CSS', () => {
    const saved = themeWith(radial);
    const before = formatCssBackground(themeToTokens(saved).backgrounds.general);
    const again = JSON.parse(JSON.stringify(tokensToTheme(themeToTokens(saved), saved)));
    expect(before).toContain('radial-gradient(circle at 100% 50%');
    expect(formatCssBackground(themeToTokens(again).backgrounds.general)).toBe(before);
  });
});
