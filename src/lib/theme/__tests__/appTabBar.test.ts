import { expect, it } from 'vitest';
import { appTabBarColor } from '../appTabBar';
import { createDefaultThemeTokens, themeToTokens, tokensToTheme } from '../themeEngine';
import { TEMPLATES } from '../templates';

it.each([undefined, '#121245', '#ebc934'])('uses the menu background independently of Android navigation (%s)', nav => {
  const legacy = createDefaultThemeTokens();
  legacy.meta = { systemBars: { navBarColor: nav } };
  const expected = legacy.palette.bgMenu;
  const theme = tokensToTheme(legacy, { storeName: 'Loja' });
  const normalized = themeToTokens(theme);
  expect(appTabBarColor(normalized)).toBe(expected);
  normalized.palette.bgHeader = legacy.palette.textMain;
  normalized.meta!.systemBars = { navBarColor: '#747474' };
  const published = JSON.parse(JSON.stringify(tokensToTheme(normalized, theme)));
  expect(appTabBarColor(themeToTokens(published))).toBe(expected);
});

it('all 500 templates use the menu background independently of header and system navigation', () => {
  expect(TEMPLATES).toHaveLength(500);
  for (const template of TEMPLATES) {
    const tokens = structuredClone(template.tokens);
    expect(tokens.meta?.appTabBarColor).toBeNull();
    tokens.meta!.systemBars = { navBarColor: '#747474' };
    tokens.palette.bgHeader = tokens.palette.textMain;
    expect(appTabBarColor(tokens)).toBe(tokens.palette.bgMenu);
  }
});

it('honors an explicit internal background without depending on Android bars', () => {
  const tokens = createDefaultThemeTokens();
  const chosen = tokens.palette.textTitle;
  tokens.meta = { appTabBarColor: chosen, systemBars: { navBarColor: tokens.palette.primary } };
  tokens.palette.bgHeader = tokens.palette.secondary;
  expect(appTabBarColor(tokens)).toBe(chosen);
  tokens.meta.appTabBarColor = null;
  expect(appTabBarColor(tokens)).toBe(tokens.palette.bgMenu);
});
