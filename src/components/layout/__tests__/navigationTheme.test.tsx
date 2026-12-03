// @vitest-environment happy-dom
import { afterEach, expect, it } from 'vitest';
import { cleanup, render } from '@testing-library/react';
import { MobileNavigation } from '../MobileNavigation';
import { PhonePreview } from '../../common/PhonePreview';
import { createDefaultThemeTokens, tokensToTheme, contrastRatio } from '../../../lib/theme/themeEngine';

afterEach(cleanup);
it.each(['#ebc934', '#121245', '#ffffff', '#747474', '#888888'])('uses the independent tab color %s in customer navigation and preview with readable ink', color => {
  const tokens = createDefaultThemeTokens({ storeName: 'Loja' });
  tokens.meta = { ...tokens.meta, appTabBarColor: color, systemBars: { navBarColor: tokens.palette.bgHeader } };
  // Same JSON round trip as persisted theme configuration.
  const theme = JSON.parse(JSON.stringify(tokensToTheme(tokens, { storeName: 'Loja' })));
  const ui = render(<><MobileNavigation type="customer" activeTab="home" onTabChange={() => {}} theme={theme} /><PhonePreview storeSlug="loja" theme={theme} /></>);
  expect(ui.getByTestId('customer-bottom-nav').style.backgroundColor).toBe(color);
  expect(ui.getByTestId('phone-nav-bar').style.backgroundColor).toBe(tokens.palette.bgHeader);
  expect(contrastRatio(ui.getByTestId('phone-nav-bar').style.color, tokens.palette.bgHeader)).toBeGreaterThanOrEqual(4.5);
  const icon = tokens.palette.iconColor;
  for (const button of ui.getByTestId('customer-bottom-nav').querySelectorAll('button')) {
    // Contrato da Entrega 6: cor do dono mantida a partir de 3:1; abaixo disso, tinta legível (≥ 4,5:1).
    if (contrastRatio(icon, color) >= 3) expect(button.style.color.toLowerCase()).toBe(icon.toLowerCase());
    else expect(contrastRatio(button.style.color, color)).toBeGreaterThanOrEqual(4.5);
  }
});

it.each([
  ['#3b82f6', true], ['#ef4444', true], ['#a855f7', true], ['#64748b', true],
  ['#eab308', false], ['#22c55e', false], ['#9ca3af', false],
])('na barra branca, a cor de ícone %s é mantida? %s', (iconColor, kept) => {
  const tokens = createDefaultThemeTokens({ storeName: 'Loja' });
  tokens.meta = { ...tokens.meta, appTabBarColor: '#ffffff' };
  tokens.palette = { ...tokens.palette, iconColor };
  const theme = JSON.parse(JSON.stringify(tokensToTheme(tokens, { storeName: 'Loja' })));
  const ui = render(<MobileNavigation type="customer" activeTab="home" onTabChange={() => {}} theme={theme} />);
  const ink = ui.getByTestId('nav-home').style.color;
  if (kept) expect(ink.toLowerCase()).toBe(iconColor);
  else {
    expect(ink.toLowerCase()).not.toBe(iconColor);
    expect(contrastRatio(ink, '#ffffff')).toBeGreaterThanOrEqual(4.5);
  }
});
