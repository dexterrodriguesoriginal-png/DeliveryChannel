import { describe, expect, it } from 'vitest';
import { barIconSuggestion, iconInkFor, themeContrastGuidance } from '../contrastGuidance';
import { contrastRatio, createDefaultThemeTokens } from '../themeEngine';

const tokens = () => createDefaultThemeTokens({ storeName: 'Loja' });

describe('cor dos ícones da barra (piso 3:1)', () => {
  it('mantém a cor do dono a partir de 3:1 e troca abaixo disso por tinta ≥ 4,5', () => {
    const t = tokens();
    expect(iconInkFor(t, '#ffffff', '#3b82f6')).toBe('#3b82f6');
    const replaced = iconInkFor(t, '#ffffff', '#eab308');
    expect(replaced).not.toBe('#eab308');
    expect(contrastRatio(replaced, '#ffffff')).toBeGreaterThanOrEqual(4.5);
    const dark = iconInkFor(t, '#111827', '#1f2937');
    expect(contrastRatio(dark, '#111827')).toBeGreaterThanOrEqual(4.5);
    expect(iconInkFor(t, '#111827', '#fbbf24')).toBe('#fbbf24');
  });

  it('o guia mede os ícones contra o fundo real da barra (appTabBarColor)', () => {
    const t = tokens();
    t.palette = { ...t.palette, bgMenu: '#ffffff', iconColor: '#1f2937' };
    expect(themeContrastGuidance(t).some(i => i.foreground === 'iconColor')).toBe(false);
    t.meta = { ...t.meta, appTabBarColor: '#000000' };
    const issue = themeContrastGuidance(t).find(i => i.foreground === 'iconColor');
    expect(issue).toBeTruthy();
    expect(contrastRatio(issue!.suggestion, '#000000')).toBeGreaterThanOrEqual(3);
    expect(contrastRatio(barIconSuggestion(t), '#000000')).toBeGreaterThanOrEqual(3);
  });
});
