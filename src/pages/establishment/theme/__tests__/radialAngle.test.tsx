// @vitest-environment happy-dom
import React from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render } from '@testing-library/react';
import { BackgroundsTab } from '../tabs/BackgroundsTab';
import { ThemeEditorContext } from '../ThemeEditorContext';
import { useThemeDraft } from '../useThemeDraft';
import { useThemeControls } from '../useThemeControls';
import { DEFAULT_DELIVERY_CHANNEL_THEME } from '../../../../lib/theme/themeEngine';
import type { Tenant } from '../../../../types';

vi.mock('../../../../lib/supabase', () => ({ supabase: {} }));
afterEach(cleanup);

function Harness() {
  const draft = useThemeDraft(DEFAULT_DELIVERY_CHANNEL_THEME);
  const controls = useThemeControls(draft.draftTokens, draft.updateTokens);
  const activeTenant = { id: 'loja', slug: 'loja', theme: DEFAULT_DELIVERY_CHANNEL_THEME } as Tenant;
  return <ThemeEditorContext.Provider value={{ ...draft, ...controls, activeTenant }}>
    <BackgroundsTab />
    <output data-testid="radial-state">{JSON.stringify(draft.draftTokens.backgrounds.general)}</output>
  </ThemeEditorContext.Provider>;
}

describe('ângulo livre do radial', () => {
  it('sincroniza slider, número, atalhos e prévia; centro limpa o ângulo', () => {
    const ui = render(<Harness />);
    fireEvent.click(ui.getByTestId('bg-type-gradient-linear'));
    fireEvent.change(ui.getByTestId('gradient-angle-range'), { target: { value: '90' } });
    fireEvent.click(ui.getByTestId('bg-type-gradient-radial'));
    expect(ui.getByTestId('gradient-angle-control')).toBeTruthy();
    const preview = ui.getByTestId('gradient-preview-bar');
    const range = ui.getByTestId('gradient-angle-range') as HTMLInputElement;
    const number = ui.getByTestId('gradient-angle-input') as HTMLInputElement;
    const state = () => JSON.parse(ui.getByTestId('radial-state').textContent!);
    expect(state().angle).toBe(90);
    expect(state().radialAngle).toBeUndefined();
    expect(preview.style.backgroundImage).toContain('circle at center');
    fireEvent.change(range, { target: { value: '270' } });
    expect(state().radialAngle).toBe(270);
    expect(state().angle).toBe(90);
    expect(number.value).toBe('270');
    expect(preview.style.backgroundImage).toContain('circle at 0% 50%');
    fireEvent.change(number, { target: { value: '90' } });
    expect(range.value).toBe('90');
    expect(state().radialAngle).toBe(90);
    expect(preview.style.backgroundImage).toContain('circle at 100% 50%');
    fireEvent.click(ui.getByTestId('gradient-angle-preset-45'));
    expect(preview.style.backgroundImage).toContain('circle at 85.36% 14.64%');
    expect(state().radialAngle).toBe(45);
    expect(ui.getByTestId('gradient-radial-top-right').getAttribute('aria-pressed')).toBe('true');
    fireEvent.click(ui.getByTestId('gradient-radial-bottom'));
    expect(state()).toMatchObject({ radialPosition: 'bottom', radialAngle: 180, angle: 90 });
    expect(preview.style.backgroundImage).toContain('circle at 50% 100%');
    fireEvent.click(ui.getByTestId('gradient-radial-center'));
    expect(state().radialPosition).toBe('center');
    expect(state().radialAngle).toBeUndefined();
    expect(state().angle).toBe(90);
    expect(preview.style.backgroundImage).toContain('circle at center');
    fireEvent.click(ui.getByTestId('bg-type-gradient-linear'));
    expect((ui.getByTestId('gradient-angle-range') as HTMLInputElement).value).toBe('90');
    fireEvent.click(ui.getByTestId('bg-type-gradient-radial'));
    expect(ui.getByTestId('gradient-preview-bar').style.backgroundImage).toContain('circle at center');
  });
});
