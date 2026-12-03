import { themeContrastGuidance } from '../../../../lib/theme/contrastGuidance';
import { ColorPicker } from '../../../../components/ui/ColorPicker';
import { paletteColor } from '../../../../lib/theme/themeEngine';
import { Card } from '../../../../components/ui/Card';
import { Palette, AlertTriangle } from 'lucide-react';
import { useThemeEditorContext } from '../ThemeEditorContext';

import { useRef, useState, type ReactNode } from 'react';
import { FloatingColorCard } from '../../../../components/establishment/theme/FloatingColorCard';
import { SystemBarsCard } from './SystemBarsCard';

export function ColorsTab({ afterBars }: { afterBars?: ReactNode } = {}) {
  return (
    <div className="space-y-4">
      <MainColorsCard />
      <SystemBarsCard />
      {afterBars}
      <FineColorsCard />
    </div>
  );
}

function MainColorsCard() {
  const {
    draftTokens,
    openBackgrounds,
  } = useThemeEditorContext();
  const issues = themeContrastGuidance(draftTokens);
  return (
    <Card className="theme-tab-card p-5 space-y-5">
      <div className="pb-3 border-b border-gray-100 flex items-center justify-between">
        <div>
          <h3 className="text-sm font-bold text-gray-900 flex items-center gap-2">
            <Palette className="w-4 h-4 text-emerald-700" />
            Cores da sua loja
          </h3>
          <p className="text-xs text-gray-500">
            Cada controle de cor possui destino visual exclusivo e independente no aplicativo do
            cliente
          </p>
        </div>
      </div>

      <section className="space-y-2"><h4 className="text-xs font-bold">Fundos e cartões</h4><p className="text-xs text-gray-500">Cores sólidas, gradientes e imagens ficam juntos na aba Fundos. Cada superfície usa apenas o modo escolhido; a cor base permanece como alternativa à imagem.</p><div className="flex flex-wrap gap-2">{([['general', 'Fundo geral'], ['header', 'Cabeçalho'], ['card', 'Cartões']] as const).map(([surface, label]) => <button type="button" className="theme-secondary" key={surface} onClick={() => openBackgrounds?.(surface)}>{label}</button>)}</div></section>
      {issues.length > 0 && <div role="status" className="space-y-2 text-xs">
        <p className="font-bold">Contraste: algumas combinações podem dificultar a leitura.</p>
        {issues.map(issue => <p key={issue.label}>{issue.label}: {issue.ratio.toFixed(2)}:1 (recomendado {issue.minimum}:1). Sugestão para a cor do texto/ícone: <code>{issue.suggestion}</code>.</p>)}
        <p>Sua escolha será mantida. Em gradientes e imagens, confira também as áreas claras e escuras na prévia.</p>
      </div>}
    </Card>
  );
}

/** Ajustes finos, montados após as barras do celular. */
function FineColorsCard() {
  const {
    draftTokens,
    activeColorTarget,
    setActiveColorTarget,
    hexInputError,
    paletteTargets,
    currentTargetColor,
    handleColorChange,
  } = useThemeEditorContext();
  const [cardOpen, setCardOpen] = useState(false);
  const tileRefs = useRef<Partial<Record<string, HTMLButtonElement | null>>>({});
  const activeTarget = paletteTargets.find((t) => t.id === activeColorTarget);
  const closeCard = () => {
    setCardOpen(false);
    tileRefs.current[activeColorTarget]?.focus();
  };
  const onTileClick = (id: typeof activeColorTarget) => {
    if (cardOpen && id === activeColorTarget) return closeCard();
    setActiveColorTarget(id);
    setCardOpen(true);
  };
  const colorTargets = paletteTargets.filter(item => !['primary', 'bgGeneral', 'bgHeader', 'bgCard', 'secondary', 'bgMenu'].includes(item.id));
  return (
    <Card className="theme-tab-card p-5 space-y-5">
      {/* Seletor de Alvos de Cor */}
      <div className="space-y-2">
        <span className="text-xs font-bold text-gray-700 block">
          Mude as cores do seu jeito
        </span>
        <p className="text-[11px] text-gray-500">Toque numa cor para abrir a caixa de cores. Arraste o cartão para onde preferir e feche quando terminar.</p>
        <div className="grid grid-cols-2 sm:grid-cols-3 gap-2">
          {['Selos', 'Fundos', 'Textos', 'Botões', 'Preços', 'Ícones', 'Linhas'].map(group => <fieldset key={group} className="col-span-full"><legend className="text-xs font-bold mb-2">{group}</legend><div className="grid grid-cols-2 sm:grid-cols-3 gap-2">{colorTargets.filter(item => (item.id === 'bgCard' ? 'Cartões' : item.group === 'Superfícies' ? 'Fundos' : item.group) === group).map((item) => {
            const isSelected = activeColorTarget === item.id;
            const hex = paletteColor(draftTokens.palette, item.id);
            return (
              <button
                key={item.id}
                type="button"
                data-testid={`palette-target-${item.id}`}
                ref={(node) => { tileRefs.current[item.id] = node; }}
                aria-expanded={cardOpen && isSelected}
                aria-controls={cardOpen && isSelected ? 'floating-color-card' : undefined}
                onClick={() => onTileClick(item.id)}
                className={`p-2 rounded-xl text-left border transition-all cursor-pointer flex items-center gap-2 ${
                  isSelected
                    ? 'border-emerald-600 bg-emerald-50/70 shadow-2xs font-bold text-gray-900'
                    : 'border-gray-200 hover:bg-gray-50 text-gray-700'
                }`}
              >
                <span
                  className="w-5 h-5 rounded-md border border-black/15 shrink-0 shadow-2xs"
                  style={{ backgroundColor: hex }}
                />
                <div className="min-w-0">
                  <p className="text-xs font-semibold truncate leading-tight">{item.label}</p>
                  <p className="text-[10px] text-gray-400 font-mono uppercase">{hex}</p>
                </div>
              </button>
            );
          })}</div></fieldset>)}
        </div>
      </div>

      {cardOpen && activeTarget && (
        <FloatingColorCard
          id="floating-color-card"
          title={activeTarget.label}
          description={activeTarget.desc}
          hex={currentTargetColor}
          onClose={closeCard}
        >
          <ColorPicker
            color={currentTargetColor}
            onChange={handleColorChange}
            label={`Cor Hexadecimal de ${activeTarget.label}`}
            defaultColor={currentTargetColor}
            testIdPrefix="palette-color-picker"
          />
          {hexInputError && (
            <p className="text-xs font-medium text-rose-600 flex items-center gap-1">
              <AlertTriangle className="w-3.5 h-3.5" />
              {hexInputError}
            </p>
          )}
        </FloatingColorCard>
      )}
    </Card>
  );
}
