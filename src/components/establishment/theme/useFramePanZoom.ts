import { useEffect, useRef, type PointerEvent as ReactPointerEvent } from 'react';

export type PanZoomFrame = { zoom: number; x: number; y: number };
export const MIN_FRAME_ZOOM = 0.5;
export const MAX_FRAME_ZOOM = 3;

const clamp = (n: number, min: number, max: number) => Math.min(max, Math.max(min, n));
export const clampZoom = (zoom: number, min = MIN_FRAME_ZOOM, max = MAX_FRAME_ZOOM) => clamp(Math.round(zoom * 100) / 100, min, max);

/**
 * Converte um arraste em pixels de tela para o percentual de posição (−100..100) usado pelos recortes.
 * `screenToCanvas` = unidades de canvas por pixel de tela; `length`/`target` = tamanho da imagem e do quadro
 * no eixo, em unidades de canvas. Sem folga no eixo (imagem do tamanho exato do quadro) não há movimento.
 */
export function panDelta(dxScreen: number, screenToCanvas: number, length: number, target: number): number {
  const slack = Math.abs(length - target) / 2;
  if (slack < 0.5) return 0;
  return (dxScreen * screenToCanvas) / slack * 100;
}

type Geometry = { width: number; height: number };

/**
 * Arrastar (1 dedo/mouse), pinça (2 dedos) e roda do mouse sobre a prévia de um recorte.
 * `geometry(frame)` devolve o tamanho da imagem no canvas; `canvas` é o tamanho do quadro final.
 */
export function useFramePanZoom<T extends HTMLElement>({ frame, setFrame, geometry, canvas, boxFraction = 1, disabled = false, minZoom = MIN_FRAME_ZOOM, maxZoom = MAX_FRAME_ZOOM }: {
  frame: PanZoomFrame;
  setFrame: (updater: (f: PanZoomFrame) => PanZoomFrame) => void;
  geometry: (frame: PanZoomFrame) => Geometry | null;
  canvas: { width: number; height: number };
  /** Fração da largura da prévia ocupada pelo quadro do canvas (logo: 0,8). */
  boxFraction?: number;
  disabled?: boolean;
  minZoom?: number;
  maxZoom?: number;
}) {
  const ref = useRef<T>(null);
  const pointers = useRef(new Map<number, { x: number; y: number }>());
  const start = useRef<{ frame: PanZoomFrame; x: number; y: number; distance: number } | null>(null);
  const latest = useRef({ frame, geometry, disabled, minZoom, maxZoom });
  latest.current = { frame, geometry, disabled, minZoom, maxZoom };

  const scale = () => {
    const width = ref.current?.getBoundingClientRect().width || ref.current?.offsetWidth || 0;
    return width > 0 ? canvas.width / (width * boxFraction) : 1;
  };
  const distance = () => {
    const [a, b] = [...pointers.current.values()];
    return a && b ? Math.hypot(a.x - b.x, a.y - b.y) : 0;
  };
  const begin = () => {
    const [first] = [...pointers.current.values()];
    start.current = first ? { frame: latest.current.frame, x: first.x, y: first.y, distance: distance() } : null;
  };

  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    const onWheel = (event: WheelEvent) => {
      if (latest.current.disabled) return;
      event.preventDefault();
      setFrame(f => ({ ...f, zoom: clampZoom(f.zoom * Math.exp(-event.deltaY * 0.0015), latest.current.minZoom, latest.current.maxZoom) }));
    };
    el.addEventListener('wheel', onWheel, { passive: false });
    return () => el.removeEventListener('wheel', onWheel);
  }, [setFrame]);

  const handlers = {
    onPointerDown: (event: ReactPointerEvent<T>) => {
      if (latest.current.disabled) return;
      event.preventDefault();
      try { event.currentTarget.setPointerCapture?.(event.pointerId); } catch { /* ambiente sem captura */ }
      pointers.current.set(event.pointerId, { x: event.clientX, y: event.clientY });
      begin();
    },
    onPointerMove: (event: ReactPointerEvent<T>) => {
      if (!pointers.current.has(event.pointerId) || !start.current) return;
      pointers.current.set(event.pointerId, { x: event.clientX, y: event.clientY });
      const origin = start.current;
      if (pointers.current.size >= 2) {
        const d = distance();
        if (origin.distance > 0 && d > 0) setFrame(f => ({ ...f, zoom: clampZoom(origin.frame.zoom * d / origin.distance, latest.current.minZoom, latest.current.maxZoom) }));
        return;
      }
      const g = latest.current.geometry(origin.frame);
      if (!g) return;
      const s = scale();
      const nx = clamp(origin.frame.x + panDelta(event.clientX - origin.x, s, g.width, canvas.width), -100, 100);
      const ny = clamp(origin.frame.y + panDelta(event.clientY - origin.y, s, g.height, canvas.height), -100, 100);
      setFrame(f => ({ ...f, x: Math.round(nx), y: Math.round(ny) }));
    },
    onPointerUp: (event: ReactPointerEvent<T>) => {
      pointers.current.delete(event.pointerId);
      begin();
    },
    onPointerCancel: (event: ReactPointerEvent<T>) => {
      pointers.current.delete(event.pointerId);
      begin();
    },
  };
  return { ref, handlers };
}
