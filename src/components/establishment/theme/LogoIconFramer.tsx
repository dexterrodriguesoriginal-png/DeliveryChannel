import React, { useCallback, useRef, useState } from 'react';
import { useFramePanZoom } from './useFramePanZoom';

export const ICON_SIZE = 512;
type Frame = { zoom: number; x: number; y: number };

/** Geometria do PNG quadrado; a prévia mostra este mesmo quadro dentro de um único círculo (Entrega 7). */
export function iconFrameGeometry(width: number, height: number, frame: Frame) {
  const scale = ICON_SIZE / Math.max(width, height) * frame.zoom;
  const w = width * scale;
  const h = height * scale;
  const offset = (length: number, position: number) =>
    (ICON_SIZE - length) / 2 + Math.abs(length - ICON_SIZE) / 2 * position / 100;
  return { x: offset(w, frame.x), y: offset(h, frame.y), width: w, height: h };
}

export async function exportLogoIcon(image: HTMLImageElement, frame: Frame): Promise<File> {
  if (!image.naturalWidth || !image.naturalHeight) throw new Error('A imagem ainda não carregou.');
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = ICON_SIZE;
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('O navegador não oferece suporte ao recorte.');
  const g = iconFrameGeometry(image.naturalWidth, image.naturalHeight, frame);
  ctx.drawImage(image, g.x, g.y, g.width, g.height);
  const blob = await new Promise<Blob>((resolve, reject) => {
    canvas.toBlob(value => value ? resolve(value) : reject(new Error('Não foi possível gerar o PNG.')), 'image/png');
  });
  return new File([blob], 'icone-enquadrado.png', { type: 'image/png' });
}

const initial: Frame = { zoom: 1, x: 0, y: 0 };

export function LogoIconFramer({ source, onApply, onCancel, applyLabel = 'Aplicar recorte', disabled = false }: {
  source: string; onApply: (file: File) => void | Promise<void>; onCancel?: () => void; applyLabel?: string; disabled?: boolean;
}) {
  const imageRef = useRef<HTMLImageElement>(null);
  const [dimensions, setDimensions] = useState({ width: 0, height: 0 });
  const [frame, setFrame] = useState<Frame>(initial);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const ready = dimensions.width > 0 && dimensions.height > 0;
  const g = ready ? iconFrameGeometry(dimensions.width, dimensions.height, frame) : null;
  const percent = (n: number) => `${n / ICON_SIZE * 100}%`;
  const geometry = useCallback((f: Frame) => ready ? iconFrameGeometry(dimensions.width, dimensions.height, f) : null, [ready, dimensions.width, dimensions.height]);
  const { ref: previewRef, handlers } = useFramePanZoom<HTMLDivElement>({
    frame, setFrame, geometry, canvas: { width: ICON_SIZE, height: ICON_SIZE }, boxFraction: 1, disabled: disabled || busy || !ready,
  });

  const apply = async () => {
    if (!imageRef.current || !ready || busy || disabled) return;
    setBusy(true);
    setError('');
    try { await onApply(await exportLogoIcon(imageRef.current, frame)); }
    catch { setError('Não foi possível recortar esta imagem. Se for um link externo, baixe a imagem e envie pelo Upload para permitir o recorte.'); }
    finally { setBusy(false); }
  };

  return (
    <section data-testid="logo-icon-framer" className="space-y-3 rounded-xl border border-slate-200 bg-white p-3">
      <h4 className="text-xs font-bold text-slate-900">Enquadramento do ícone</h4>
      <p className="text-xs text-slate-600">Arraste a logo e use o zoom até ela ficar do jeito que você quer dentro do círculo, como numa foto de perfil. O que aparece no círculo é o seu ícone. Deixe uma pequena folga nas bordas: cada celular arredonda o ícone de um jeito.</p>
      {/* Um único círculo: o quadro inteiro do PNG exportado, mascarado em círculo (sem guia interno). */}
      <div ref={previewRef} {...handlers} style={{ touchAction: 'none' }} className="relative mx-auto aspect-square w-full max-w-[240px] cursor-grab overflow-hidden rounded-full border-2 border-emerald-600 bg-white shadow-sm select-none active:cursor-grabbing" data-testid="logo-maskable-preview">
        <img ref={imageRef} src={source} crossOrigin="anonymous" alt="Prévia circular do ícone"
          onLoad={e => { setDimensions({ width: e.currentTarget.naturalWidth, height: e.currentTarget.naturalHeight }); setError(''); }}
          onError={() => { setDimensions({ width: 0, height: 0 }); setError('Não foi possível carregar a imagem para recorte. Envie o arquivo pelo Upload.'); }}
          draggable={false}
          className="pointer-events-none absolute max-w-none"
          style={g ? { left: percent(g.x), top: percent(g.y), width: percent(g.width), height: percent(g.height) } : { visibility: 'hidden' }} />
      </div>
      <p data-testid="logo-framer-help" className="text-center text-[11px] text-slate-600">Arraste a imagem e use o zoom. O círculo mostra como o ícone aparece na tela inicial.</p>
      <fieldset disabled={disabled || busy || !ready} className="space-y-2">
        <label className="block text-xs font-semibold text-slate-700">Zoom ({Math.round(frame.zoom * 100)}%)
          <input aria-label="Zoom do ícone" type="range" min={0.5} max={3} step={0.05} value={frame.zoom} onChange={e => setFrame(f => ({ ...f, zoom: Number(e.target.value) }))} className="block w-full accent-emerald-700" />
        </label>
        <label className="block text-xs font-semibold text-slate-700">Posição horizontal
          <input type="range" min={-100} max={100} value={frame.x} onChange={e => setFrame(f => ({ ...f, x: Number(e.target.value) }))} className="block w-full accent-emerald-700" />
        </label>
        <label className="block text-xs font-semibold text-slate-700">Posição vertical
          <input type="range" min={-100} max={100} value={frame.y} onChange={e => setFrame(f => ({ ...f, y: Number(e.target.value) }))} className="block w-full accent-emerald-700" />
        </label>
        <div className="flex flex-wrap gap-2">
          <button type="button" className="theme-secondary" onClick={() => setFrame(initial)}>Centralizar</button>
          <button type="button" className="rounded-lg bg-emerald-700 px-3 py-2 text-xs font-bold text-white disabled:opacity-50" onClick={() => void apply()}>{busy ? 'Gerando ícone…' : applyLabel}</button>
        </div>
      </fieldset>
      {onCancel && <div className="flex justify-end"><button type="button" className="theme-secondary" onClick={onCancel} disabled={busy}>Cancelar</button></div>}
      {error && <p role="alert" className="text-xs text-rose-700">{error}</p>}
    </section>
  );
}
