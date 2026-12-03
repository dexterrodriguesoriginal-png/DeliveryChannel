import React, { useCallback, useRef, useState } from 'react';
import { useFramePanZoom } from './theme/useFramePanZoom';

/** Tamanho exato do card promocional da vitrine (16:9). */
export const CARD_IMAGE_WIDTH = 1200;
export const CARD_IMAGE_HEIGHT = 675;
export const CARD_IMAGE_SIZE_HINT = 'Tamanho recomendado: 1200 × 675 px (proporção 16:9)';
const MIN_ZOOM = 1;
const MAX_ZOOM = 3;

type Frame = { zoom: number; x: number; y: number };
const initial: Frame = { zoom: 1, x: 0, y: 0 };

/** Imagem cobre o quadro 1200×675 (como o `object-cover` do carrossel) e o zoom amplia a partir daí. */
export function cardFrameGeometry(width: number, height: number, frame: Frame) {
  const scale = Math.max(CARD_IMAGE_WIDTH / width, CARD_IMAGE_HEIGHT / height) * frame.zoom;
  const w = width * scale;
  const h = height * scale;
  const offset = (length: number, target: number, position: number) =>
    (target - length) / 2 + Math.abs(length - target) / 2 * position / 100;
  return { x: offset(w, CARD_IMAGE_WIDTH, frame.x), y: offset(h, CARD_IMAGE_HEIGHT, frame.y), width: w, height: h };
}

export async function exportCardImage(image: HTMLImageElement, frame: Frame, sourceType: string): Promise<File> {
  if (!image.naturalWidth || !image.naturalHeight) throw new Error('A imagem ainda não carregou.');
  const canvas = document.createElement('canvas');
  canvas.width = CARD_IMAGE_WIDTH;
  canvas.height = CARD_IMAGE_HEIGHT;
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('O navegador não oferece suporte ao recorte.');
  const g = cardFrameGeometry(image.naturalWidth, image.naturalHeight, frame);
  ctx.drawImage(image, g.x, g.y, g.width, g.height);
  const png = sourceType === 'image/png';
  const type = png ? 'image/png' : 'image/jpeg';
  const blob = await new Promise<Blob>((resolve, reject) => {
    canvas.toBlob(value => value ? resolve(value) : reject(new Error('Não foi possível gerar a imagem.')), type, png ? undefined : 0.9);
  });
  return new File([blob], png ? 'card-recortado.png' : 'card-recortado.jpg', { type });
}

/** Recorte da arte do card no formato exato do carrossel: arrastar, zoom (roda/pinça/slider). */
export function CardImageFramer({ source, sourceType, onApply, onCancel, disabled = false }: {
  source: string;
  sourceType: string;
  onApply: (file: File) => void | Promise<void>;
  onCancel: () => void;
  disabled?: boolean;
}) {
  const imageRef = useRef<HTMLImageElement>(null);
  const [dimensions, setDimensions] = useState({ width: 0, height: 0 });
  const [frame, setFrame] = useState<Frame>(initial);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const ready = dimensions.width > 0 && dimensions.height > 0;
  const g = ready ? cardFrameGeometry(dimensions.width, dimensions.height, frame) : null;
  const geometry = useCallback((f: Frame) => ready ? cardFrameGeometry(dimensions.width, dimensions.height, f) : null, [ready, dimensions.width, dimensions.height]);
  const { ref: previewRef, handlers } = useFramePanZoom<HTMLDivElement>({
    frame, setFrame, geometry, canvas: { width: CARD_IMAGE_WIDTH, height: CARD_IMAGE_HEIGHT }, disabled: disabled || busy || !ready, minZoom: MIN_ZOOM, maxZoom: MAX_ZOOM,
  });
  const pctX = (n: number) => `${n / CARD_IMAGE_WIDTH * 100}%`;
  const pctY = (n: number) => `${n / CARD_IMAGE_HEIGHT * 100}%`;

  const apply = async () => {
    if (!imageRef.current || !ready || busy || disabled) return;
    setBusy(true);
    setError('');
    try { await onApply(await exportCardImage(imageRef.current, frame, sourceType)); }
    catch { setError('Não foi possível recortar esta imagem. Tente outro arquivo.'); }
    finally { setBusy(false); }
  };

  return (
    <section data-testid="card-image-framer" className="space-y-3 rounded-2xl border border-emerald-200 bg-white p-3">
      <div>
        <h4 className="text-xs font-bold text-gray-900">Recorte da arte do card</h4>
        <p data-testid="card-image-size-hint" className="text-[11px] font-semibold text-emerald-800">{CARD_IMAGE_SIZE_HINT}</p>
        <p className="text-[11px] text-gray-500">Arraste a imagem e use o zoom. A área abaixo é exatamente o que aparece no card da vitrine.</p>
      </div>
      <div ref={previewRef} {...handlers} data-testid="card-image-preview" style={{ touchAction: 'none' }}
        className="relative aspect-video w-full cursor-grab select-none overflow-hidden rounded-xl border border-gray-300 bg-black active:cursor-grabbing">
        <img ref={imageRef} src={source} alt="Prévia do recorte do card" draggable={false}
          onLoad={e => { setDimensions({ width: e.currentTarget.naturalWidth, height: e.currentTarget.naturalHeight }); setError(''); }}
          onError={() => { setDimensions({ width: 0, height: 0 }); setError('Não foi possível carregar a imagem para recorte.'); }}
          className="pointer-events-none absolute max-w-none"
          style={g ? { left: pctX(g.x), top: pctY(g.y), width: pctX(g.width), height: pctY(g.height) } : { visibility: 'hidden' }} />
      </div>
      <fieldset disabled={disabled || busy || !ready} className="space-y-2">
        <label className="block text-xs font-semibold text-gray-700">Zoom ({Math.round(frame.zoom * 100)}%)
          <input aria-label="Zoom da arte do card" type="range" min={MIN_ZOOM} max={MAX_ZOOM} step={0.05} value={frame.zoom}
            onChange={e => setFrame(f => ({ ...f, zoom: Number(e.target.value) }))} className="block w-full accent-emerald-700" />
        </label>
        <div className="flex flex-wrap justify-end gap-2">
          <button type="button" className="rounded-lg border border-gray-200 bg-white px-3 py-2 text-xs font-bold text-gray-700" onClick={() => setFrame(initial)}>Centralizar</button>
          <button type="button" className="rounded-lg bg-emerald-700 px-3 py-2 text-xs font-bold text-white disabled:opacity-50" onClick={() => void apply()}>{busy ? 'Gerando arte…' : 'Usar este recorte'}</button>
        </div>
      </fieldset>
      <div className="flex justify-end">
        <button type="button" className="rounded-lg border border-gray-200 bg-white px-3 py-2 text-xs font-bold text-gray-700" onClick={onCancel} disabled={busy}>Cancelar</button>
      </div>
      {error && <p role="alert" className="text-xs text-rose-700">{error}</p>}
    </section>
  );
}
