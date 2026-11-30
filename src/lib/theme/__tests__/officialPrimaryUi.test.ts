import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';

const read = (file: string) => readFileSync(resolve(process.cwd(), 'src', file), 'utf8');

describe('acentos oficiais independentes da Cor Principal legada', () => {
  it('usa verde oficial nos três placeholders do cabeçalho e no treinamento', () => {
    const header = read('components/storefront/ThemedStoreHeader.tsx');
    expect(header.match(/backgroundColor: DEFAULT_PALETTE\.primary/g)).toHaveLength(3);
    expect(header).not.toContain('var(--dc-primary');
    const checklist = read('pages/establishment/theme/OwnerBrandChecklist.tsx');
    expect(checklist).toContain('backgroundColor: DEFAULT_PALETTE.primary');
    expect(checklist).not.toContain('tokens.palette.primary');
  });
  it('fixa placeholders e prévia da equipe sem afetar o botão configurável', () => {
    const client = read('pages/client/ClientApp.tsx');
    expect(client.match(/<StoreLogo[^>]*color=\{DEFAULT_PALETTE\.primary\}/g)).toHaveLength(3);
    expect(client).toMatch(/data-testid="staff-preview-bar"[^\n]*backgroundColor: DEFAULT_PALETTE\.primary/);
    expect(client).toContain('const buttonColor = theme.buttonColor || theme.tokens?.palette?.buttonBg || DEFAULT_DELIVERY_CHANNEL_THEME.buttonColor;');
    expect(client).toContain('color={buttonColor}');
    for (const path of ['components/establishment/dashboard/StoreHeaderCard.tsx', 'components/layout/StoreContextBar.tsx', 'components/pwa/VersionInstallScreen.tsx']) {
      expect(read(path)).toMatch(/<StoreLogo[^>]*color=\{DEFAULT_PALETTE\.primary\}/);
    }
  });
  it('fixa acentos CEO, módulos e mesa sem herdar primary', () => {
    for (const file of ['CeoDashboard', 'CeoTenantsPage']) {
      expect(read('pages/ceo/' + file + '.tsx')).toContain('backgroundColor: DEFAULT_PALETTE.primary');
    }
    expect(read('pages/establishment/ModulesPage.tsx')).toMatch(/data-testid="presentation-enable"[^\n]*text-emerald-700/);
    expect(read('components/client/dinein/TableAccessPanels.tsx').match(/const accentStyle = \{ backgroundColor: DEFAULT_PALETTE\.primary \}/g)).toHaveLength(2);
  });
  it('usa verde oficial apenas como default dos cartões de marketing', () => {
    const marketing = read('pages/establishment/MarketingPage.tsx');
    expect(marketing).toContain('setBackgroundColor(DEFAULT_PALETTE.primary);');
    expect(marketing).toContain('setBackgroundColor(card.backgroundColor || DEFAULT_PALETTE.primary);');
  });
});
