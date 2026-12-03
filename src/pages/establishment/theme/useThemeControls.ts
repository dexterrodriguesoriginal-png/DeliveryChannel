import { useState, useRef, useEffect, useCallback } from 'react';
import { ThemePalette, ThemeTokens, BackgroundStyleConfig } from '../../../types/theme';
import { normalizeHexColor, paletteColor, setPaletteColorIsolated, validateHexColor } from '../../../lib/theme/themeEngine';
import { systemBarsFromTokens } from '../../../lib/pwa/systemBars';
import type { BarLocks } from './useThemeDraft';

function protectHeaderBars(previous: ThemeTokens, next: ThemeTokens, enabled: BarLocks): ThemeTokens {
  if (previous.palette.bgHeader === next.palette.bgHeader) return next;
  const before = systemBarsFromTokens(previous);
  const after = systemBarsFromTokens(next);
  const patch = {
    ...(!enabled.status && before.status !== after.status ? { statusBarColor: before.status } : {}),
    ...(!enabled.nav && before.nav !== after.nav ? { navBarColor: before.nav } : {}),
  };
  if (!Object.keys(patch).length) return next;
  return { ...next, meta: { ...next.meta, systemBars: { ...next.meta?.systemBars, ...patch } } };
}

type PaletteTarget = keyof ThemePalette;
export function useThemeControls(
  draftTokens: ThemeTokens,
  updateTokens: (fn: (tokens: ThemeTokens) => ThemeTokens) => void,
  barsEnabled: BarLocks = { status: false, nav: false }
) {
  const [activeColorTarget, setActiveColorTarget] = useState<PaletteTarget>('accent');
  const [hexInputError, setHexInputError] = useState<string | null>(null);
  const [activeBgTarget, setActiveBgTarget] = useState<'general' | 'header' | 'card'>('general');
  const [activeGradientStopIndex, setActiveGradientStopIndex] = useState(0);
  const imageFrameRef = useRef<HTMLDivElement>(null);
  const isDraggingImageRef = useRef(false);
  const dragStartRef = useRef({ clientX: 0, clientY: 0, startX: 50, startY: 50 });
  // Paleta de cores: lista de alvos configuráveis 100% independentes
  const paletteTargets: Array<{ id: PaletteTarget; label: string; group: string; desc: string }> = [
    {
      id: 'bgCard',
      label: 'Fundo dos Cards',
      group: 'Superfícies',
      desc: 'Controla somente o fundo dos cartões de produtos',
    },
    {
      id: 'bgMenu',
      label: 'Fundo dos Menus',
      group: 'Superfícies',
      desc: 'Controla exclusivamente o fundo da barra de navegação inferior',
    },
    {
      id: 'categoryBg',
      label: 'Fundo dos botões de categoria',
      group: 'Superfícies',
      desc: 'Controla exclusivamente o fundo dos botões de categorias',
    },
    {
      id: 'iconColor',
      label: 'Ícones do menu inferior',
      group: 'Ícones',
      desc: 'Somente os ícones e os nomes da barra de menu de baixo do app (Início, Buscar, Sacola…). É a mesma cor de “Cor dos ícones da barra” acima.',
    },
    {
      id: 'iconSearch',
      label: 'Lupa da pesquisa',
      group: 'Ícones',
      desc: 'Somente a lupa dentro da barra de pesquisa da vitrine',
    },
    {
      id: 'iconHeader',
      label: 'Relógio do cabeçalho',
      group: 'Ícones',
      desc: 'Somente o reloginho ao lado do tempo de preparo, no cabeçalho da loja',
    },
    {
      id: 'bgHeader',
      label: 'Fundo do Cabeçalho',
      group: 'Superfícies',
      desc: 'Controla exclusivamente o fundo do cabeçalho da loja',
    },
    {
      id: 'bgGeneral',
      label: 'Fundo Geral',
      group: 'Superfícies',
      desc: 'Controla exclusivamente a superfície de fundo geral da tela',
    },
    {
      id: 'textStoreName',
      label: 'Nome da loja',
      group: 'Textos',
      desc: 'Somente o nome da loja no cabeçalho da vitrine',
    },
    {
      id: 'textHeaderInfo',
      label: 'Tempo de preparo (cabeçalho)',
      group: 'Textos',
      desc: 'Somente a linha de tempo de preparo e entrega, abaixo do nome da loja',
    },
    {
      id: 'textSearch',
      label: 'Texto da barra de pesquisa',
      group: 'Textos',
      desc: 'Somente o texto que o cliente digita e a dica dentro da barra de pesquisa',
    },
    {
      id: 'textCategory',
      label: 'Texto dos botões de categoria',
      group: 'Textos',
      desc: 'Somente o nome escrito nos botões de categoria (Todos, Lanches, Bebidas…)',
    },
    {
      id: 'textTitle',
      label: 'Nome do produto',
      group: 'Textos',
      desc: 'Somente o nome dos produtos nos cartões. Também pinta os títulos da tela de chamada (TV), que usa a mesma paleta.',
    },
    {
      id: 'textMain',
      label: 'Descrição do produto',
      group: 'Textos',
      desc: 'Somente a descrição dos produtos nos cartões. Também pinta os textos da tela de chamada (TV), que usa a mesma paleta.',
    },
    {
      id: 'textSecondary',
      label: 'Detalhes do produto',
      group: 'Textos',
      desc: 'Somente a unidade (/kg, /un), o preço antigo riscado e o aviso “Esgotado” nos cartões dos produtos',
    },
    {
      id: 'textQuantity',
      label: 'Quantidade no cartão',
      group: 'Textos',
      desc: 'Somente o número da quantidade e o botão “–” quando o produto já está na sacola',
    },
    {
      id: 'buttonBg',
      label: 'Fundo do Botão',
      group: 'Botões',
      desc: 'Fundo dos botões de ação principal (Adicionar, Sacola)',
    },
    {
      id: 'buttonText',
      label: 'Texto do Botão',
      group: 'Botões',
      desc: 'Cor do texto e conteúdo interno dos botões de ação',
    },
    {
      id: 'price',
      label: 'Cor do Preço',
      group: 'Preços',
      desc: 'Preço normal dos produtos sem promoção',
    },
    {
      id: 'promoPrice',
      label: 'Preço Promocional',
      group: 'Preços',
      desc: 'Preço promocional dos produtos em oferta (só aparece em produto com preço promocional)',
    },
    {
      id: 'accent',
      label: 'Selo de desconto (% OFF)',
      group: 'Selos',
      desc: 'Cor do selo “% OFF” nos cartões de oferta do app do cliente. Também pinta os códigos “Prontos para retirada” na tela de chamada (TV).',
    },
    {
      id: 'categoryActiveBorder',
      label: 'Contorno da categoria escolhida',
      group: 'Linhas',
      desc: 'Somente o contorno que marca a categoria selecionada',
    },
    {
      id: 'border',
      label: 'Cor das Bordas',
      group: 'Linhas',
      desc: 'Contornos e divisórias de cartões, cabeçalho e busca',
    },
    {
      id: 'secondary',
      label: 'Cor Secundária',
      group: 'Marca',
      desc: 'Detalhe complementar no banner institucional',
    },
  ];

  const currentTargetColor = paletteColor(draftTokens.palette, activeColorTarget) || '#15803d';

  const handleColorChange = (hex: string) => {
    if (activeColorTarget === 'primary') return;
    if (!validateHexColor(hex)) {
      setHexInputError('Código HEX inválido');
      return;
    }
    setHexInputError(null);
    const normalized = normalizeHexColor(hex);
    updateTokens((prev) => {
      // Entrega 7: mudar um quadrado nunca arrasta outro elemento (veja setPaletteColorIsolated).
      const nextPalette: ThemePalette = setPaletteColorIsolated(prev.palette, activeColorTarget, normalized);
      const nextBackgrounds = { ...prev.backgrounds };

      // Sincroniza apenas a superfície correspondente quando editada pela aba Paleta
      if (activeColorTarget === 'bgGeneral') {
        nextBackgrounds.general = { ...nextBackgrounds.general, color: normalized };
      } else if (activeColorTarget === 'bgHeader') {
        nextBackgrounds.header = { ...nextBackgrounds.header, color: normalized };
      } else if (activeColorTarget === 'bgCard') {
        nextBackgrounds.card = { ...nextBackgrounds.card, color: normalized };
      }

      return protectHeaderBars(prev, {
        ...prev,
        palette: nextPalette,
        backgrounds: nextBackgrounds,
      }, barsEnabled);
    });
  };

  // Atualização de fundo na aba Fundos & Efeitos com sincronia estrita por superfície
  /** Cores das barras do sistema Android do app instalado (vazio = segue a cor do cabeçalho). */
  const updateSystemBars = useCallback(
    (patch: { statusBarColor?: string | null; navBarColor?: string | null }) => {
      updateTokens((prev) => {
        const current = { ...(prev.meta?.systemBars || {}) } as Record<string, string>;
        for (const [k, v] of Object.entries(patch)) {
          if (v === null || v === '') delete current[k];
          else if (typeof v === 'string' && validateHexColor(v)) current[k] = normalizeHexColor(v);
        }
        const meta = { ...(prev.meta || {}) };
        if (Object.keys(current).length) meta.systemBars = current;
        else delete meta.systemBars;
        return { ...prev, meta };
      });
    },
    [updateTokens]
  );
  const updateAppTabBar = useCallback((color: string | null) => {
    if (color !== null && !validateHexColor(color)) return;
    updateTokens(prev => ({
      ...prev,
      meta: { ...prev.meta, appTabBarColor: color === null ? null : normalizeHexColor(color) },
    }));
  }, [updateTokens]);
  const updateSurfaceBackground = useCallback(
    (surface: 'general' | 'header' | 'card', updates: Partial<BackgroundStyleConfig>) => {
      updateTokens((prev) => {
        const updatedBg: BackgroundStyleConfig = {
          ...prev.backgrounds[surface],
          ...updates,
        };
        const nextPalette = { ...prev.palette };
        if (updates.color && validateHexColor(updates.color)) {
          const norm = normalizeHexColor(updates.color);
          updatedBg.color = norm;
          if (surface === 'general') nextPalette.bgGeneral = norm;
          if (surface === 'header') nextPalette.bgHeader = norm;
          if (surface === 'card') nextPalette.bgCard = norm;
        }
        return protectHeaderBars(prev, {
          ...prev,
          palette: nextPalette,
          backgrounds: {
            ...prev.backgrounds,
            [surface]: updatedBg,
          },
        }, barsEnabled);
      });
    },
    [updateTokens, barsEnabled.status, barsEnabled.nav]
  );

  // Listeners globais para arraste interativo de enquadramento da imagem de fundo
  useEffect(() => {
    const handleMove = (clientX: number, clientY: number) => {
      if (!isDraggingImageRef.current || !imageFrameRef.current) return;
      const rect = imageFrameRef.current.getBoundingClientRect();
      const width = rect.width || 300;
      const height = rect.height || 180;

      const deltaX = ((clientX - dragStartRef.current.clientX) / width) * 100;
      const deltaY = ((clientY - dragStartRef.current.clientY) / height) * 100;

      const nextX = Math.max(0, Math.min(100, Math.round(dragStartRef.current.startX + deltaX)));
      const nextY = Math.max(0, Math.min(100, Math.round(dragStartRef.current.startY + deltaY)));

      updateSurfaceBackground(activeBgTarget, {
        positionX: nextX,
        positionY: nextY,
      });
    };

    const onMouseMove = (e: MouseEvent) => {
      if (!isDraggingImageRef.current) return;
      e.preventDefault();
      handleMove(e.clientX, e.clientY);
    };

    const onMouseUp = () => {
      isDraggingImageRef.current = false;
    };

    const onTouchMove = (e: TouchEvent) => {
      if (!isDraggingImageRef.current || !e.touches[0]) return;
      handleMove(e.touches[0].clientX, e.touches[0].clientY);
    };

    const onTouchEnd = () => {
      isDraggingImageRef.current = false;
    };

    window.addEventListener('mousemove', onMouseMove);
    window.addEventListener('mouseup', onMouseUp);
    window.addEventListener('touchmove', onTouchMove, { passive: true });
    window.addEventListener('touchend', onTouchEnd);

    return () => {
      window.removeEventListener('mousemove', onMouseMove);
      window.removeEventListener('mouseup', onMouseUp);
      window.removeEventListener('touchmove', onTouchMove);
      window.removeEventListener('touchend', onTouchEnd);
    };
  }, [activeBgTarget, updateSurfaceBackground]);

  return {
    activeColorTarget,
    setActiveColorTarget,
    hexInputError,
    activeBgTarget,
    setActiveBgTarget,
    activeGradientStopIndex,
    setActiveGradientStopIndex,
    imageFrameRef,
    isDraggingImageRef,
    dragStartRef,
    paletteTargets,
    currentTargetColor,
    handleColorChange,
    updateSurfaceBackground,
    updateSystemBars,
    updateAppTabBar,
  };
}
