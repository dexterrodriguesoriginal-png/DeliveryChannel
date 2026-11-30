import type { ThemeTokens } from '../../types/theme';
import { normalizeBarColor } from '../pwa/systemBars';
import { DEFAULT_PALETTE } from './themeEngine';

/** Fundo interno das abas, independente do cabeçalho e das barras Android. */
export function appTabBarColor(tokens: ThemeTokens): string {
  return normalizeBarColor(tokens.meta?.appTabBarColor) || normalizeBarColor(tokens.palette.bgMenu) || DEFAULT_PALETTE.bgMenu;
}
