import { describe, expect, it } from 'vitest';
import fs from 'node:fs';
import path from 'node:path';
import { createDefaultThemeTokens, generateCssVariables, paletteColor, PALETTE_FALLBACKS, resolvePalette, setPaletteColorIsolated, themeToTokens, tokensToTheme, DEFAULT_PALETTE } from '../themeEngine';
import type { ThemePalette } from '../../../types/theme';

/** Entrega 7: cada quadrado da aba Cores pinta só a sua parte da vitrine. */
const NEW_VARS: Record<keyof typeof PALETTE_FALLBACKS, string> = {
  textStoreName: '--dc-text-store-name',
  textCategory: '--dc-text-category',
  textSearch: '--dc-text-search',
  textQuantity: '--dc-text-quantity',
  textHeaderInfo: '--dc-text-header-info',
  iconSearch: '--dc-icon-search',
  iconHeader: '--dc-icon-header',
  categoryActiveBorder: '--dc-category-active-border',
};
const PARENT_VARS: Record<string, string> = {
  textTitle: '--dc-text-title', textMain: '--dc-text-main', textSecondary: '--dc-text-secondary', iconColor: '--dc-icon-color',
};

describe('cores opcionais da paleta', () => {
  it('sem valor salvo herdam a cor antiga (loja existente não muda de aparência)', () => {
    const tokens = themeToTokens({ tokens: { version: 1, palette: { textTitle: '#111111', textMain: '#222222', textSecondary: '#333333', iconColor: '#444444' } } } as never);
    const vars = generateCssVariables(tokens);
    for (const [key, cssVar] of Object.entries(NEW_VARS)) {
      const parent = PALETTE_FALLBACKS[key as keyof typeof PALETTE_FALLBACKS];
      expect(vars[cssVar], key).toBe(vars[PARENT_VARS[parent]]);
    }
    // Não entram no padrão: o merge com DEFAULT_PALETTE não pode esconder a herança.
    for (const key of Object.keys(PALETTE_FALLBACKS)) expect(key in DEFAULT_PALETTE).toBe(false);
    for (const key of Object.keys(PALETTE_FALLBACKS)) expect(key in tokens.palette).toBe(false);
  });

  it('cada cor nova muda só a sua variável, e a antiga não arrasta a nova depois de escolhida', () => {
    const base = createDefaultThemeTokens();
    const baseVars = generateCssVariables(base);
    for (const [key, cssVar] of Object.entries(NEW_VARS)) {
      const tokens = createDefaultThemeTokens();
      (tokens.palette as ThemePalette)[key as keyof ThemePalette] = '#abcdef';
      const vars = generateCssVariables(tokens);
      const changed = Object.keys(vars).filter(name => vars[name] !== baseVars[name]);
      expect(changed, key).toEqual([cssVar]);
      const parent = PALETTE_FALLBACKS[key as keyof typeof PALETTE_FALLBACKS];
      tokens.palette[parent] = '#010203';
      expect(generateCssVariables(tokens)[cssVar]).toBe('#abcdef');
    }
  });

  it('descrição do produto (textMain) não muda mais a barra de pesquisa nem a quantidade', () => {
    const tokens = createDefaultThemeTokens();
    tokens.palette.textSearch = '#123456';
    tokens.palette.textQuantity = '#654321';
    tokens.palette.textMain = '#7c2d12';
    const vars = generateCssVariables(tokens);
    expect(vars['--dc-text-main']).toBe('#7c2d12');
    expect(vars['--dc-text-search']).toBe('#123456');
    expect(vars['--dc-text-quantity']).toBe('#654321');
  });

  it('sobrevive a salvar e recarregar (JSON do tema)', () => {
    const tokens = createDefaultThemeTokens();
    tokens.palette.textSearch = '#0a0b0c';
    const saved = JSON.parse(JSON.stringify(tokensToTheme(tokens, { storeName: 'Loja' })));
    const reloaded = themeToTokens(saved);
    expect(reloaded.palette.textSearch).toBe('#0a0b0c');
    expect(paletteColor(reloaded.palette, 'textStoreName')).toBe(reloaded.palette.textTitle);
    expect(resolvePalette(reloaded.palette).textSearch).toBe('#0a0b0c');
  });

  it('a vitrine do cliente usa uma variável por elemento', () => {
    const src = fs.readFileSync(path.resolve(__dirname, '../../../pages/client/ClientApp.tsx'), 'utf8');
    const near = (marker: string, size = 600) => { const at = src.indexOf(marker); expect(at, marker).toBeGreaterThan(-1); return src.slice(at, at + size); };
    expect(near('data-testid="store-header-title"', 220)).toContain('var(--dc-text-store-name)');
    expect(near('data-testid="store-header-subtitle"', 220)).toContain('var(--dc-text-header-info)');
    expect(near('data-testid="store-header-clock"', 220)).toContain('var(--dc-icon-header)');
    expect(near('data-testid="store-search-icon"', 160)).toContain('var(--dc-icon-search)');
    expect(near('data-testid="store-search-input"', 220)).toContain('var(--dc-text-search)');
    expect(near('data-testid="store-search-input"', 220)).not.toContain('var(--dc-text-main)');
    const categories = near('{/* Filtro Horizontal de Categorias */}', 3000);
    expect(categories).toContain('var(--dc-text-category)');
    expect(categories).toContain('var(--dc-category-active-border)');
    expect(categories).not.toContain('var(--dc-text-title)');
    expect(categories).not.toContain('var(--dc-icon-color)');
  });

  it('mudar os ícones do menu (barra) não arrasta a lupa, o relógio nem o contorno da categoria', () => {
    const tokens = createDefaultThemeTokens();
    const old = tokens.palette.iconColor;
    const palette = setPaletteColorIsolated(tokens.palette, 'iconColor', '#ff0000');
    expect(palette.iconColor).toBe('#ff0000');
    expect(palette.iconSearch).toBe(old);
    expect(palette.iconHeader).toBe(old);
    expect(palette.categoryActiveBorder).toBe(old);
    expect(palette.textSearch).toBeUndefined();
  });
});
