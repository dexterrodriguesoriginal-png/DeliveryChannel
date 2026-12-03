/**
 * Especificação e Tipagem Completa do Sistema de Design do App (DeliveryChannel)
 * Tokens centralizados, paletas semânticas isoladas, fundos, tipografia e componentes.
 */

export type ColorHex = string;

export const RADIAL_POSITIONS = ['center', 'top', 'bottom', 'left', 'right', 'top left', 'top right', 'bottom left', 'bottom right'] as const;
export type RadialPosition = (typeof RADIAL_POSITIONS)[number];

export interface BackgroundStyleConfig {
  type: 'solid' | 'gradient-linear' | 'gradient-radial' | 'image';
  color: ColorHex;
  gradientStops?: number; // Número de paradas (2 a 5)
  gradientColors?: ColorHex[];
  angle?: number; // 0 a 360 graus para linear
  radialAngle?: number; // 0 a 360 graus para o centro radial, independente do linear
  radialPosition?: RadialPosition; // Centro do gradiente radial (padrão: center)
  imageUrl?: string;
  position?: 'center' | 'top' | 'bottom';
  positionX?: number; // 0 a 100 (%) para enquadramento horizontal interativo
  positionY?: number; // 0 a 100 (%) para enquadramento vertical interativo
  zoom?: number; // 100 a 250 (%) para zoom do enquadramento
  size?: 'cover' | 'contain' | 'auto';
  overlayColor?: ColorHex;
  overlayOpacity?: number; // 0 a 100 (%)
}

export interface ThemePalette {
  // Cores de marca e destaque
  primary: ColorHex;
  secondary: ColorHex;
  accent: ColorHex;

  // Fundos estruturais independentes
  bgGeneral: ColorHex;
  bgHeader: ColorHex;
  bgCard: ColorHex;
  bgMenu: ColorHex;
  categoryBg: ColorHex;

  // Ícones independentes
  iconColor: ColorHex;

  // Textos e legibilidade independentes
  textTitle: ColorHex;
  textMain: ColorHex;
  textSecondary: ColorHex;

  // Botões de ação principal independentes
  buttonBg: ColorHex;
  buttonText: ColorHex;

  // Comercial e Preços independentes
  price: ColorHex;
  promoPrice: ColorHex;

  // Linhas e Contornos
  border: ColorHex;

  // Entrega 7: cada parte da vitrine com a sua própria cor. Opcionais: sem valor salvo, usam a cor
  // antiga (veja PALETTE_FALLBACKS em themeEngine), então lojas existentes não mudam de aparência.
  /** Nome da loja no cabeçalho (antes: textTitle). */
  textStoreName?: ColorHex;
  /** Texto dos botões de categoria (antes: textTitle). */
  textCategory?: ColorHex;
  /** Texto digitado e dica da barra de pesquisa (antes: textMain). */
  textSearch?: ColorHex;
  /** Quantidade no cartão do produto: número e botão de menos (antes: textMain). */
  textQuantity?: ColorHex;
  /** Tempo de preparo e entrega no cabeçalho (antes: textSecondary). */
  textHeaderInfo?: ColorHex;
  /** Lupa da barra de pesquisa (antes: iconColor). */
  iconSearch?: ColorHex;
  /** Relógio do cabeçalho (antes: iconColor). */
  iconHeader?: ColorHex;
  /** Contorno da categoria escolhida (antes: iconColor). */
  categoryActiveBorder?: ColorHex;
}

export interface TypographyConfig {
  fontFamily: string;
  headingFontFamily?: string;
  titleWeight: 'normal' | 'medium' | 'semibold' | 'bold' | 'extrabold';
  bodyWeight: 'normal' | 'medium' | 'semibold';
  scale: 'compact' | 'standard' | 'spacious';
  scalePercent?: number; // 85 a 125 (%)
  titleUppercase?: boolean;
  titleItalic?: boolean;
  letterSpacing?: 'tight' | 'normal' | 'wide';
  lineHeight?: 'tight' | 'normal' | 'relaxed';
}

export interface LayoutConfig {
  productLayout: 'grid-2' | 'grid-3' | 'list' | 'list-large-photo' | 'featured-first';
  photoSize: 'small' | 'medium' | 'large';
  photoRatio: 'square' | 'landscape' | 'portrait';
  headerStyle: 'classic' | 'centered-logo' | 'banner-overlay' | 'compact';
  categoryStyle: 'pill' | 'chip-outline' | 'tabs-underline' | 'icon-cards';
  density: 'compact' | 'standard' | 'airy';
}

export interface ThemeMeta {
  templateId?: string;
  legacyPresetId?: string;
  storeDefault?: Omit<ThemeTokens, 'meta'>;
  /** Cores das barras do sistema Android (status e navegação) do app instalado. Vazio = cor do cabeçalho. */
  /** Fundo das abas do app. null ou ausente = palette.bgMenu, independente do cabeçalho. */
  appTabBarColor?: string | null;
  systemBars?: { statusBarColor?: string; navBarColor?: string };
  /** Logo que a loja confirmou como definitiva ('' = não confirmou; ausente = loja antiga, logo atual vale). Ver src/lib/pwa/logoConfirmation.ts. */
  logoConfirmedUrl?: string;
  /** Logo do app instalado sem versão (/app/<slug>/); gravada na 1ª troca de logo. Ver src/lib/pwa/appBaseLogo.ts. */
  appBaseLogoUrl?: string;
  /** Barra de navegação original antes da primeira mudança: habilita app versionado. */
  appBaseNavColor?: string;
}

export interface ComponentStyles {
  borderRadius: string; // Ex: '0.75rem', '1rem', '16px'
  cardRadius: string;
  buttonRadius: string;
  borderRadiusPx?: number; // 0 a 32 px
  borderWidthPx?: number; // 0 a 4 px
  cardShadow: 'none' | 'sm' | 'md' | 'lg';
  buttonShadow: 'none' | 'sm' | 'md';
  shadowLevel?: number; // 0 a 5 níveis de sombra
  shadowIntensity?: number; // 0 a 100 (%)
  shadowBlur?: number; // 0 a 40 (px)
  shadowSpread?: number; // -10 a 20 (px)
  shadowColor?: ColorHex;
  cardBorder: boolean;
  headerStyle: 'solid' | 'gradient' | 'translucent';
  categoryStyle: 'solid' | 'outline' | 'pill' | 'subtle';
}

export interface ThemeTokens {
  version: 1;
  palette: ThemePalette;
  backgrounds: {
    general: BackgroundStyleConfig;
    header: BackgroundStyleConfig;
    card: BackgroundStyleConfig;
  };
  typography: TypographyConfig;
  components: ComponentStyles;
  layout?: LayoutConfig;
  meta?: ThemeMeta;
}

export interface PresetTheme {
  id: string;
  name: string;
  category: string;
  description: string;
  tokens: ThemeTokens;
}

export interface StoreTemplate {
  id: string;
  name: string;
  segmentId: string;
  segmentLabel: string;
  style: string[];
  mode: 'light' | 'dark';
  colorFamily: string;
  shade: string;
  tokens: ThemeTokens;
}

export interface ContrastResult {
  ratio: number;
  passNormal: boolean; // >= 4.5:1 (WCAG AA para texto padrão)
  passLarge: boolean;  // >= 3.0:1 (WCAG AA para texto grande / UI)
  level: 'AAA' | 'AA' | 'FAIL';
}
