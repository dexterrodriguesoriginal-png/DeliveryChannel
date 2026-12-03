import { appTabBarColor } from '../../../../lib/theme/appTabBar';
import { BAR_ICON_MIN_CONTRAST, barIconSuggestion } from '../../../../lib/theme/contrastGuidance';
import { contrastRatio, setPaletteColorIsolated } from '../../../../lib/theme/themeEngine';

export const INSTALLED_APP_BARS_HINT = 'Uma identidade consistente fortalece sua marca. Mudanças futuras de ícone ou da cor da barra de navegação geram o aviso “Baixar nova versão” para clientes antigos, que continuam comprando normalmente. Em instalações compatíveis, o ícone pode levar 24 a 72 horas para atualizar, sem garantia; no fluxo versionado, pode ser necessário baixar a nova versão.';
import { BarSwitches } from '../BrandGuide';
import { Smartphone } from 'lucide-react';
import { ColorPicker } from '../../../../components/ui/ColorPicker';
import { Card } from '../../../../components/ui/Card';
import { BAR_PRESETS, systemBarsFromTokens } from '../../../../lib/pwa/systemBars';
import { useThemeEditorContext } from '../ThemeEditorContext';

type Which = 'statusBarColor' | 'navBarColor' | 'appTabBarColor';
const FIELDS: { key: Which; label: string; hint: string; testId: string }[] = [
  { key: 'appTabBarColor', label: 'Cor da barra de ícones', hint: 'Barra de abas do app: Início, Busca, Ofertas, Sacola, Pedidos e Perfil.', testId: 'bar-icons' },
  { key: 'statusBarColor', label: 'Cor da barra de status', hint: 'Barra de cima do celular (hora, sinal, bateria).', testId: 'bar-status' },
  { key: 'navBarColor', label: 'Cor da barra de navegação', hint: 'Barra de baixo do Android (voltar, início, recentes).', testId: 'bar-nav' },
];

/** Barra interna independente; apenas as barras Android seguem o cabeçalho por padrão. */
export function SystemBarsCard() {
  const { draftTokens, updateTokens, updateSystemBars, updateAppTabBar, barsEnabled = { status: false, nav: false }, setBarsEnabled } = useThemeEditorContext();
  const bars = systemBarsFromTokens(draftTokens);
  const custom = { ...draftTokens.meta?.systemBars, appTabBarColor: draftTokens.meta?.appTabBarColor };
  const locked = (key: Which) => key === 'statusBarColor' ? !barsEnabled.status : key === 'navBarColor' ? !barsEnabled.nav : false;
  const update = (key: Which, color: string | null) => locked(key) ? undefined : key === 'appTabBarColor' ? updateAppTabBar(color) : updateSystemBars({ [key]: color });
  const current: Record<Which, string> = { statusBarColor: bars.status, navBarColor: bars.nav, appTabBarColor: appTabBarColor(draftTokens) };
  const iconContrastLow = contrastRatio(draftTokens.palette.iconColor, current.appTabBarColor) < BAR_ICON_MIN_CONTRAST;
  // Só os ícones do menu inferior; lupa, relógio e contorno da categoria ficam com a cor de antes (Entrega 7).
  const setIconColor = (color: string) => updateTokens(prev => ({ ...prev, palette: setPaletteColorIsolated(prev.palette, 'iconColor', color) }));
  return (
    <Card className="theme-tab-card p-5 space-y-5" data-testid="system-bars-card">
      <div className="pb-3 border-b border-gray-100">
        <h3 className="text-sm font-bold text-gray-900 flex items-center gap-2">
          <Smartphone className="w-4 h-4 text-emerald-700" />
          Barras do celular
        </h3>
        <p className="text-xs text-gray-500">
          A barra de ícones interna é independente do cabeçalho. As barras do Android usam a cor do cabeçalho por padrão. A barra de status pode atualizar na hora; a cor da barra inferior fica gravada na instalação. Em versões recentes do Android, o sistema pode impor uma barra clara ou escura. Cardápio, preços, banners e promoções atualizam na hora após salvar.
        </p>
      </div>
      <BarSwitches enabled={barsEnabled} onChange={value => setBarsEnabled?.(value)} />
      {FIELDS.map((f) => (
        <div key={f.key} className="space-y-2" data-testid={`${f.testId}-field`}>
          <div className="flex items-center justify-between gap-2">
            <div>
              <p className="text-xs font-bold text-gray-800">{f.label}</p>
              <p className="text-[11px] text-gray-500">{f.hint}</p>
            </div>
            <button
              type="button"
              data-testid={`${f.testId}-auto`}
              disabled={locked(f.key) || !custom[f.key]}
              onClick={() => update(f.key, null)}
              className="theme-secondary text-[11px]"
            >
              {f.key === 'appTabBarColor' ? 'Usar cor padrão' : 'Usar cor do cabeçalho'}
            </button>
          </div>
          {f.key === 'navBarColor' && (
            <div className="space-y-2">
            <p data-testid="installed-app-bars-hint" className="text-[11px] text-slate-600 bg-slate-50 border border-slate-200 rounded-md px-2 py-1.5">
              {INSTALLED_APP_BARS_HINT}
            </p>
            <p data-testid="neutral-nav-bars-tip" className="rounded-md border border-slate-200 bg-slate-50 px-2 py-1.5 text-[11px] text-slate-600">
              <strong>Dica de marca:</strong> prefira branco, preto ou cinza neutro (como grafite) na barra inferior. Evite cores sazonais, como a combinação de preto e vermelho da Black Friday. A barra não muda em tempo real; uma cor neutra combina melhor com as próximas mudanças do tema interno.
            </p>
            </div>
          )}
          <fieldset disabled={locked(f.key)} className={`min-w-0 space-y-2 border-0 p-0 ${locked(f.key) ? "opacity-50" : ""}`}>
          <div className="flex flex-wrap gap-1.5" role="group" aria-label={`Atalhos de cor: ${f.label}`}>
            {BAR_PRESETS.map((p) => (
              <button
                key={p.id}
                type="button"
                data-testid={`${f.testId}-preset-${p.id}`}
                disabled={locked(f.key)}
                aria-pressed={current[f.key] === p.color}
                onClick={() => update(f.key, p.color)}
                className={`flex items-center gap-1.5 rounded-full border px-2 py-1 text-[11px] font-semibold ${
                  current[f.key] === p.color ? 'border-emerald-700 bg-emerald-50 text-emerald-900' : 'border-gray-200 bg-white text-gray-700'
                }`}
              >
                <span className="h-3.5 w-3.5 rounded-full border border-black/20" style={{ backgroundColor: p.color }} />
                {p.label}
              </button>
            ))}
          </div>
          <ColorPicker
            color={current[f.key]}
            onChange={(hex: string) => update(f.key, hex)}
            label={f.label}
            defaultColor={current[f.key]}
            testIdPrefix={`${f.testId}-picker`}
          />
          </fieldset>
          {f.key === 'appTabBarColor' && (
            <section className="space-y-2 border-t border-gray-200 pt-3" data-testid="bar-icon-ink-field">
              <p className="text-xs font-bold text-gray-800">Cor dos ícones da barra</p>
              <p className="text-[11px] text-gray-500">Cor dos ícones e dos nomes das abas. Se a cor ficar difícil de ver sobre a barra, o app usa automaticamente uma cor legível.</p>
              <ColorPicker color={draftTokens.palette.iconColor}
                onChange={setIconColor}
                label="Cor dos ícones da barra" defaultColor={draftTokens.palette.iconColor} testIdPrefix="bar-icon-ink-picker" />
              {iconContrastLow && (
                <div role="status" data-testid="bar-icon-ink-warning" className="space-y-2 rounded-xl border border-amber-200 bg-amber-50 p-3 text-xs text-amber-900">
                  <p>Esta cor tem pouco contraste com a barra e será trocada por uma cor legível no app. Escolha uma cor mais forte ou use a sugestão.</p>
                  <button type="button" data-testid="bar-icon-ink-suggest" className="theme-secondary" onClick={() => setIconColor(barIconSuggestion(draftTokens))}>Usar cor sugerida</button>
                </div>
              )}
            </section>
          )}
        </div>
      ))}
    </Card>
  );
}
