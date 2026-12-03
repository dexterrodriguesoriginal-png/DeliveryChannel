import type { ThemePalette, ThemeTokens } from '../../types/theme';
import { contrastRatio, resolvePalette } from './themeEngine';
import { ensureContrast } from './templates/palettes';
import { appTabBarColor } from './appTabBar';

/** Piso de contraste para ícones/abas da barra (WCAG 1.4.11: componentes de interface). */
export const BAR_ICON_MIN_CONTRAST = 3;
export interface ContrastGuidance { foreground: keyof ThemePalette; background: keyof ThemePalette; label: string; ratio: number; minimum: number; suggestion: string }
export function themeContrastGuidance(tokens: ThemeTokens): ContrastGuidance[] {
  const p = resolvePalette(tokens.palette);
  const pairs: [keyof ThemePalette, keyof ThemePalette, string, number][] = [
    ['textStoreName', 'bgHeader', 'Nome da loja / cabeçalho', 4.5],
    ['textTitle', 'bgGeneral', 'Títulos / fundo geral', 4.5],
    ['textTitle', 'bgCard', 'Títulos / cartões', 4.5],
    ['textMain', 'bgCard', 'Descrições / cartões', 4.5],
    ['textMain', 'bgGeneral', 'Texto / fundo geral', 4.5],
    ['textSecondary', 'bgGeneral', 'Texto auxiliar / fundo geral', 4.5],
    ['textSecondary', 'bgHeader', 'Texto auxiliar / cabeçalho', 4.5],
    ['textSecondary', 'bgCard', 'Texto auxiliar / cartões', 4.5],
    ['textSecondary', 'bgMenu', 'Legendas / menu', 4.5],
    ['buttonText', 'buttonBg', 'Texto / botão', 4.5],
    ['textCategory', 'categoryBg', 'Texto / botão de categoria', 4.5],
    ['textSearch', 'bgGeneral', 'Texto da pesquisa / fundo geral', 4.5],
    ['textHeaderInfo', 'bgHeader', 'Tempo de preparo / cabeçalho', 4.5],
    ['price', 'bgCard', 'Preço / cartão', 4.5],
    ['promoPrice', 'bgCard', 'Preço promocional / cartão', 4.5],
    ['iconColor', 'bgMenu', 'Ícones / menu', BAR_ICON_MIN_CONTRAST],
  ];
  // A barra de abas real usa appTabBarColor (meta.appTabBarColor tem prioridade sobre bgMenu).
  const surfaceOf = (foreground: keyof ThemePalette, background: keyof ThemePalette) => foreground === 'iconColor' ? appTabBarColor(tokens) : p[background];
  const issues: ContrastGuidance[] = pairs.map(([foreground, background, label, minimum]) => ({ foreground, background, label, minimum,
    ratio: contrastRatio(p[foreground], surfaceOf(foreground, background)), suggestion: suggestInk(p[foreground], surfaceOf(foreground, background), minimum),
  })).filter(issue => issue.ratio < issue.minimum);
  for (const surface of ['general', 'header', 'card'] as const) {
    const config = tokens.backgrounds[surface];
    if (!config.type.startsWith('gradient')) continue;
    const background = surface === 'general' ? 'bgGeneral' : surface === 'header' ? 'bgHeader' : 'bgCard';
    for (const [index, color] of (config.gradientColors || []).entries()) {
      for (const foreground of ['textTitle', 'textMain', 'textSecondary'] as const) {
        const ratio = contrastRatio(p[foreground], color);
        if (ratio >= 4.5) continue;
        const suggestion = (['lighter', 'darker'] as const).map(direction => ensureContrast(p[foreground], color, 4.5, direction)).find(ink => contrastRatio(ink, color) >= 4.5) || p[foreground];
        issues.push({ foreground, background, label: `${foreground === 'textTitle' ? 'Título' : foreground === 'textMain' ? 'Texto' : 'Texto auxiliar'} / gradiente ${surface === 'general' ? 'geral' : surface === 'header' ? 'do cabeçalho' : 'dos cartões'} (cor ${index + 1})`, ratio, minimum: 4.5, suggestion });
      }
    }
  }
  return issues;
}

/** Menor ajuste da cor (clareando ou escurecendo) que atinge o contraste mínimo. */
export function suggestInk(color: string, background: string, minimum: number): string {
  return (['lighter', 'darker'] as const).map(direction => ensureContrast(color, background, minimum, direction)).find(candidate => contrastRatio(candidate, background) >= minimum) || color;
}

/** Cor sugerida para os ícones da barra de abas, medida contra o fundo real da barra. */
export function barIconSuggestion(tokens: ThemeTokens): string {
  return suggestInk(tokens.palette.iconColor, appTabBarColor(tokens), BAR_ICON_MIN_CONTRAST);
}

/** Ícones da barra de abas: mantém a cor do dono a partir de 3:1; abaixo disso usa tinta legível (4,5:1). */
export function iconInkFor(tokens: ThemeTokens, background: string, preferred: string): string {
  if (contrastRatio(preferred, background) >= BAR_ICON_MIN_CONTRAST) return preferred;
  return readablePaletteInkFor(tokens, background, preferred);
}

/** Selects ink from the owner's existing palette, without injecting a fixed color. */
export function paletteInkFor(tokens: ThemeTokens, background: string): string {
  return [tokens.palette.buttonText, tokens.palette.textTitle, tokens.palette.textMain, tokens.palette.bgGeneral]
    .reduce((best, color) => contrastRatio(color, background) > contrastRatio(best, background) ? color : best);
}

/** Keep the owner's ink when readable; otherwise derive an accessible shade from their palette. */
export function readablePaletteInkFor(tokens: ThemeTokens, background: string, preferred: string): string {
  if (contrastRatio(preferred, background) >= 4.5) return preferred;
  const ink = paletteInkFor(tokens, background);
  return (['lighter', 'darker'] as const)
    .map(direction => ensureContrast(ink, background, 4.5, direction))
    .find(candidate => contrastRatio(candidate, background) >= 4.5) || ink;
}
