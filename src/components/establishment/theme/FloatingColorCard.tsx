import React, { useCallback, useEffect, useLayoutEffect, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import { GripHorizontal, X } from 'lucide-react';

type Point = { x: number; y: number };

const MARGIN = 8;
const DEFAULT_WIDTH = 352;
const DEFAULT_HEIGHT = 420;
const SMALL_SCREEN = 640;
/** Última posição usada na sessão (só em memória). */
let lastPosition: Point | null = null;

/** Só para testes: esquece a posição lembrada. */
export function resetFloatingColorCardPosition() { lastPosition = null; }

const isSmallScreen = () => typeof window !== 'undefined' && window.innerWidth < SMALL_SCREEN;

export function clampToViewport(point: Point, size: { width: number; height: number }): Point {
  const maxX = Math.max(MARGIN, window.innerWidth - size.width - MARGIN);
  const maxY = Math.max(MARGIN, window.innerHeight - size.height - MARGIN);
  return { x: Math.min(maxX, Math.max(MARGIN, point.x)), y: Math.min(maxY, Math.max(MARGIN, point.y)) };
}

/** Cartão flutuante, não modal e arrastável pela alça; no celular vira folha ancorada na base. */
export function FloatingColorCard({ id, title, description, hex, onClose, children }: {
  id: string;
  title: string;
  description?: string;
  hex?: string;
  onClose: () => void;
  children: React.ReactNode;
}) {
  const ref = useRef<HTMLDivElement>(null);
  const [small, setSmall] = useState(isSmallScreen);
  const size = useCallback(() => ({
    width: ref.current?.offsetWidth || Math.min(DEFAULT_WIDTH, window.innerWidth * 0.92),
    height: ref.current?.offsetHeight || DEFAULT_HEIGHT,
  }), []);
  const [position, setPosition] = useState<Point>(() => clampToViewport(
    lastPosition ?? { x: window.innerWidth - Math.min(DEFAULT_WIDTH, window.innerWidth * 0.92) - 16, y: 88 },
    { width: Math.min(DEFAULT_WIDTH, window.innerWidth * 0.92), height: DEFAULT_HEIGHT },
  ));
  const drag = useRef<{ pointerId: number; start: Point; origin: Point } | null>(null);
  const [dragging, setDragging] = useState(false);
  const closeRef = useRef(onClose);
  closeRef.current = onClose;

  const move = useCallback((next: Point) => {
    const clamped = clampToViewport(next, size());
    lastPosition = clamped;
    setPosition(clamped);
  }, [size]);

  useLayoutEffect(() => { if (!small) move(position); }, [small]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    const onResize = () => {
      setSmall(isSmallScreen());
      setPosition(current => clampToViewport(current, size()));
    };
    const onKey = (event: KeyboardEvent) => { if (event.key === 'Escape') closeRef.current(); };
    window.addEventListener('resize', onResize);
    window.addEventListener('orientationchange', onResize);
    document.addEventListener('keydown', onKey);
    return () => {
      window.removeEventListener('resize', onResize);
      window.removeEventListener('orientationchange', onResize);
      document.removeEventListener('keydown', onKey);
    };
  }, [size]);

  const onPointerDown = (event: React.PointerEvent<HTMLDivElement>) => {
    if (small || (event.target as HTMLElement).closest('button')) return;
    event.preventDefault();
    try { event.currentTarget.setPointerCapture?.(event.pointerId); } catch { /* sem captura no ambiente */ }
    drag.current = { pointerId: event.pointerId, start: { x: event.clientX, y: event.clientY }, origin: position };
    setDragging(true);
  };
  const onPointerMove = (event: React.PointerEvent<HTMLDivElement>) => {
    const current = drag.current;
    if (!current || current.pointerId !== event.pointerId) return;
    move({ x: current.origin.x + event.clientX - current.start.x, y: current.origin.y + event.clientY - current.start.y });
  };
  const endDrag = (event: React.PointerEvent<HTMLDivElement>) => {
    if (!drag.current || drag.current.pointerId !== event.pointerId) return;
    drag.current = null;
    setDragging(false);
  };
  const onHandleKey = (event: React.KeyboardEvent<HTMLDivElement>) => {
    if (small) return;
    const step = event.shiftKey ? 48 : 16;
    const delta: Record<string, Point> = { ArrowLeft: { x: -step, y: 0 }, ArrowRight: { x: step, y: 0 }, ArrowUp: { x: 0, y: -step }, ArrowDown: { x: 0, y: step } };
    const d = delta[event.key];
    if (!d) return;
    event.preventDefault();
    move({ x: position.x + d.x, y: position.y + d.y });
  };

  const style: React.CSSProperties = small
    ? { zIndex: 1100 }
    : { zIndex: 1100, left: position.x, top: position.y, width: 'min(92vw, 22rem)' };

  return createPortal(
    <div
      ref={ref}
      id={id}
      role="dialog"
      aria-modal="false"
      aria-label={`Escolher cor: ${title}`}
      data-testid="floating-color-card"
      data-layout={small ? 'sheet' : 'floating'}
      style={style}
      className={small
        ? 'theme-floating-card fixed inset-x-0 bottom-0 max-h-[70vh] overflow-y-auto rounded-t-2xl border border-slate-200 bg-white pb-[max(12px,env(safe-area-inset-bottom))] shadow-xl'
        : 'theme-floating-card fixed max-h-[calc(100vh-16px)] overflow-y-auto rounded-2xl border border-slate-200 bg-white shadow-xl'}
    >
      <div
        data-testid="floating-color-card-handle"
        tabIndex={small ? -1 : 0}
        aria-label={small ? undefined : 'Mover o cartão de cor (use as setas)'}
        onPointerDown={onPointerDown}
        onPointerMove={onPointerMove}
        onPointerUp={endDrag}
        onPointerCancel={endDrag}
        onKeyDown={onHandleKey}
        className={`sticky top-0 z-10 flex items-start justify-between gap-2 border-b border-slate-100 bg-white px-4 pb-3 pt-2 ${small ? '' : dragging ? 'cursor-grabbing' : 'cursor-grab'}`}
        style={small ? undefined : { touchAction: 'none' }}
      >
        <div className="min-w-0 flex-1">
          <div aria-hidden="true" className="mb-1 flex justify-center text-slate-300">
            {small ? <span className="block h-1 w-10 rounded-full bg-slate-300" /> : <GripHorizontal size={16} />}
          </div>
          <h4 className="text-xs font-bold text-gray-900">Ajustando: {title}</h4>
          {description && <p className="text-[11px] text-gray-500">{description}</p>}
          {hex && <span className="mt-1 inline-block rounded-md border bg-white px-2 py-0.5 font-mono text-xs font-bold text-gray-700">{hex}</span>}
        </div>
        <button type="button" aria-label="Fechar" onClick={onClose}
          className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full bg-slate-100 text-slate-600 hover:bg-slate-200">
          <X size={18} />
        </button>
      </div>
      <div className="space-y-3 p-4">{children}</div>
    </div>,
    document.body,
  );
}
