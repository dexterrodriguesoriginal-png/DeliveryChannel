import { useEffect, useMemo } from 'react';
import { SaverView, type Display } from './Saver';
import { useLayoutEffect, useRef, useState, type ReactNode } from 'react';
import { createPortal } from 'react-dom';
import { Monitor, Tablet, Smartphone } from 'lucide-react';
import { SaleScreen } from '../sale/SaleScreen';
import { designToCssVars } from '../design/cssVars';
import { Choice } from './Controls';
import '../shell/shell.css';
const categories = [
  { category: 'Cafeteria', categoryColor: '#744331' },
  { category: 'Padaria', categoryColor: '#F5C16A' },
  { category: 'Bebidas', categoryColor: '#14766B' },
].map((category, i) => ({ ...category, categoryId: String(i), categoryOrder: i }));
const prices = [650, 490, 1250, 990, 1150, 850, 590, 400];
const products = [
  'Café coado',
  'Pão de queijo',
  'Croissant',
  'Suco de laranja',
  'Cappuccino',
  'Bolo de cenoura',
  'Expresso',
  'Água mineral',
].map((name, i) => ({
  name,
  id: String(i),
  sku: '00' + (i + 1),
  priceCents: prices[i],
  listPriceCents: i === 2 ? 1500 : prices[i],
  unit: 'un',
  soldByWeight: false,
  codes: [],
  ...categories[[0, 1, 1, 2, 0, 1, 0, 2][i]],
  categoryImage: null,
  photo:
    [
      (globalThis.location?.origin ?? '') + '/demo/cafe-doceria/placeholder.svg',
      null,
      (globalThis.location?.origin ?? '') + '/demo/padaria/placeholder.svg',
      (globalThis.location?.origin ?? '') + '/demo/acai/placeholder.svg',
    ][i] ?? null,
  groups: [],
}));
const lines = products
  .slice(0, 3)
  .map((product, i) => ({ product, key: product.id, qty: i === 1 ? 2 : 1, options: [] }));
const sizes = [
  ['Desktop', 1366, 768, Monitor],
  ['Tablet', 820, 1024, Tablet],
  ['Celular', 390, 844, Smartphone],
] as const;
function Frame({
  title,
  width,
  height,
  children,
}: {
  title: string;
  width: number;
  height: number;
  children: ReactNode;
}) {
  const box = useRef<HTMLDivElement>(null);
  const frame = useRef<HTMLIFrameElement>(null);
  const [body, set] = useState<HTMLElement>();
  const [scale, resize] = useState(0.4);
  useLayoutEffect(() => {
    const doc = frame.current!.contentDocument!;
    doc.documentElement.lang = 'pt-BR';
    document.head
      .querySelectorAll('style,link[rel=stylesheet]')
      .forEach((n) => doc.head.append(n.cloneNode(true)));
    set(doc.body);
    return () => doc.head.replaceChildren();
  }, []);
  useLayoutEffect(() => {
    const el = box.current!;
    const fit = () =>
      resize(
        Math.min(
          1,
          Math.max(0, el.clientWidth - 16) / width,
          Math.max(320, window.innerHeight * 0.68) / height,
        ),
      );
    fit();
    const observer = typeof ResizeObserver !== 'undefined' ? new ResizeObserver(fit) : null;
    observer?.observe(el);
    window.addEventListener('resize', fit);
    return () => {
      observer?.disconnect();
      window.removeEventListener('resize', fit);
    };
  }, [width, height]);
  return (
    <div ref={box} className="ap-frame">
      <div style={{ width: width * scale, height: height * scale }}>
        <iframe
          title={title}
          tabIndex={-1}
          ref={frame}
          style={{
            width,
            height,
            transform: 'scale(' + scale + ')',
            transformOrigin: 'top left',
            pointerEvents: 'none',
            transition: 'transform .24s',
          }}
        />
        {body && createPortal(children, body)}
      </div>
    </div>
  );
}
export function PdvPreview({
  tenant,
  d,
  items,
  idle,
  thumbnail,
}: Display & { idle: boolean; thumbnail?: string }) {
  const [device, pick] = useState(0);
  const [mode, simulate] = useState(
    thumbnail ? (d.layout.shell === 'STAGE' ? 2 : d.type.family === 'serif' ? 1 : 3) : 0,
  );
  const [visible, setVisible] = useState(false);
  useEffect(() => {
    setVisible(false);
    if (!idle || mode !== 0 || d.screensaver.content === 'OFF' || !d.screensaver.timeout_seconds) return;
    const timer = setTimeout(() => setVisible(true), 3000);
    return () => clearTimeout(timer);
  }, [idle, mode, d.screensaver.content, d.screensaver.timeout_seconds]);
  // A moldura pode ficar oculta em telas pequenas. O som é testado em tela cheia.
  const silent = useMemo(() => ({ ...d, screensaver: { ...d.screensaver, sound: 'MUTED' as const } }), [d]);
  const [, width, height] = sizes[device];
  const { style, attributes } = designToCssVars(d);
  const grid = mode === 3 || (mode === 0 && d.layout.rest_panel === 'PRODUCTS');
  const frame = (
    <Frame title={thumbnail ?? 'Prévia do caixa'} width={width} height={height}>
      <main
        data-testid="pdv-device"
        className="sale-frame"
        inert
        style={{ ...style, ...{ '--brand': tenant.theme.primaryColor } }}
        {...attributes}
      >
        {visible ? (
          <SaverView tenant={tenant} d={silent} items={items} />
        ) : (
          <SaleScreen
            key={mode + String(grid)}
            design={d}
            preview={{
              products,
              device: (['desktop', 'tablet', 'phone'] as const)[device],
              grid: device === 2 || grid,
              item: mode === 2,
            }}
            ctx={{
              tenantId: tenant.id,
              storeName: tenant.name,
              deviceName: 'Balcão',
              logoUrl: tenant.theme.logoUrl ?? null,
            }}
            session={{ register: { number: 1, id: '1', name: 'Balcão' } }}
            operator={{ name: 'Marina' }}
            online
            cart={mode === 0 ? { lines: [] } : { lines, selected: mode === 2 ? '2' : '0' }}
            setCart={() => {}}
            onLogout={() => {}}
          />
        )}
      </main>
    </Frame>
  );
  if (thumbnail) return frame;
  return (
    <section className="ap-preview">
      <div className="ap-row">
        <strong>
          <span className="ap-live" /> Prévia ao vivo
        </strong>
        {sizes.map(([name, , , Icon], i) => (
          <button key={name} aria-pressed={i === device} onClick={() => pick(i)}>
            <Icon size={16} />
            {name}
          </button>
        ))}
      </div>
      <Choice
        label="Simular"
        value={mode}
        options={[
          [0, 'Parado'],
          [1, 'Venda'],
          [2, 'Item atual'],
          [3, 'Ver produtos'],
        ]}
        onChange={simulate}
      />
      {frame}
      <small>
        {width} × {height} px · Dados de exemplo
        {idle &&
          mode === 0 &&
          d.screensaver.content !== 'OFF' &&
          !!d.screensaver.timeout_seconds &&
          ' · Prévia acelerada em 3 s'}
      </small>
    </section>
  );
}
