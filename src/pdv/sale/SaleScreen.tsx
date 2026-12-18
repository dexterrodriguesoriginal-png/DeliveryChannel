import { Modes } from '../modes/Modes';
import {useCustomerDisplay} from '../display/useCustomerDisplay';
import type {Pix, Branding} from '../display/state';
import { ReturnDialog } from '../returns/ReturnDialog';
import { CameraPanel } from '../camera/CameraPanel';
import { transition, type Step } from './steps';
import { usePdvLayout } from '../device/usePdvLayout';
import { ScalePanel } from '../scale/ScalePanel';
import { useScale } from '../scale/useScale';
import { WeightPanel, kilos } from './WeightPanel';
import { scaleApi } from '../../repositories/pdvScaleRepository';
import { parseScaleLabel, type ScaleFormat } from './scaleLabel';
import { scaleItem } from './scaleItem';
import {PixPanel,type PixAttempt} from '../payment/PixPanel';
import {pixApi} from '../payment/pixRepository';
import { CashDrawer } from '../cash/CashDrawer';
import { PaymentScreen, type Attempt } from '../payment/PaymentScreen';
import { SaleDone, type Receipt } from '../payment/SaleDone';
import type { Delivery } from '../screensaver/keyBuffer';
import type { PdvDesignResolved } from '../design/types';
import type { SelectedProductOption } from '../../types';
import { ProductOptionsSelector } from '../../components/client/customer/ProductOptionsSelector';
import { validateOptionSelection } from '../../lib/addons';
import { useCoupon } from './useCoupon';
import React, { useEffect, useMemo, useRef, useState } from 'react';
import { Search, ShoppingCart, ChevronRight, Zap, Camera, Menu, SearchX, ScanBarcode, ShoppingBasket, RefreshCw, Store, Package, ReceiptText } from 'lucide-react';
import type { CashSession, Operator, DeviceContext } from '../device/pdvDeviceApi';
import { formatBRL } from '../pdvErrors';
import { loadCatalog, type Product } from './pdvCatalogApi';
import { add, edit, remove, subtotal, lineCents, unitCents, emptyCart, type Cart } from './cart';
import { newSaleKey } from './saleInput';
import { quantity, displayQty } from './quantity';
import { indexCatalog } from './search';
import { buildTabs, filterByTab } from './categories';
import { CategoryTabs } from './CategoryTabs';
import { ProductGrid } from './ProductGrid';
import { CurrentItem } from './CurrentItem';
import { HERO_REST_MS } from './hero';
import './sale.css';
import './models.css';
import { MobileHome, MobileTitle, QuickProduct } from './MobileSale';

const labels = {
  F2: 'Nova venda',
  F3: 'Quantidade',
  F4: 'Salvar',
  F5: 'Fechamento',
  F6: 'Devolução',
  F7: 'Cupom',
  F8: 'Imprimir',
  F9: 'Ver produtos',
  F10: 'Avulso',
  F11: 'Excluir item',
};
type Key = keyof typeof labels;
type Panel = 'Adicionais' | 'Quantidade' | 'Excluir item' | 'Nova venda' | 'Sair' | 'Cupom' | 'Peso' | 'Balança';
type Props = {
  lockControls?: React.ReactNode;
  attempt?: React.RefObject<Attempt | null>;
  deviceToken?: string;
  onClosed?: () => void;
  media?: Branding["items"];
  design?: PdvDesignResolved;
  preview?: { products: Product[]; grid: boolean; item: boolean; device?: ReturnType<typeof usePdvLayout>['layout'] };
  ctx: Partial<Pick<DeviceContext,'slug'|'deviceId'|'register'>> & Pick<DeviceContext, 'tenantId' | 'storeName' | 'deviceName' | 'logoUrl'>;
  session: Pick<CashSession, 'register'> & Partial<Pick<CashSession,'id'>>;
  operator: Pick<Operator, 'name'>;
  online: boolean;
  covered?: boolean;
  delivery?: React.RefObject<Delivery | null>;
  onSaleEnded?: () => void;
  cart: Cart;
  setCart: (cart: Cart) => void;
  onLogout: () => void;
};
const money = (cents: number) => formatBRL(cents / 100);


function Clock() {
  const [now, setNow] = useState(() => new Date());
  useEffect(() => {
    const timer = setInterval(() => setNow(new Date()), 1000);
    return () => clearInterval(timer);
  }, []);
  return <time>{now.toLocaleString('pt-BR')}</time>;
}

export function SaleScreen({ lockControls, media, attempt: saved, deviceToken, onClosed, preview, covered, delivery, onSaleEnded, design, ctx, session, operator, online, cart, setCart, onLogout }: Props) {
  const device = usePdvLayout();
  const layout = preview?.device ?? device.layout;
  const orientation = preview?.device === 'tablet' ? 'portrait' : device.orientation;
  const slots = design?.layout;
  const [drawer, toggleDrawer] = useState(false);
  const logo = (design?.colors.mode === 'DARK' && design.brand.logo_dark) || design?.brand.logo || ctx.logoUrl;
  const [products, setProducts] = useState<Product[]>(preview?.products ?? []);
  const [labelFormat, setScale] = useState<ScaleFormat>();
  const formatRequest = useRef<{ token: string; session?: string; result: Promise<ScaleFormat> }>(null);
  useEffect(() => {
    setScale(undefined);
    if (!deviceToken || preview || !online) return;
    let live = true;
    if (!formatRequest.current || formatRequest.current.session !== session.id || formatRequest.current.token !== deviceToken) {
      formatRequest.current = { token: deviceToken, session: session.id, result: scaleApi.device(deviceToken) };
    }
    formatRequest.current.result.then(
      format => { if (live) setScale(format); },
      () => {
        if (live) {
          formatRequest.current = null;
          setNotice('Etiquetas indisponíveis. Digite o peso manualmente.');
        }
      },
    );
    return () => { live = false; };
  }, [deviceToken, session.id, !!preview, online]);
  const [reload, setReload] = useState(0);
  const [loading, setLoading] = useState(!preview);
  const [failure, setFailure] = useState('');
  const [query, setQuery] = useState('');
  const [cursor, setCursor] = useState(-1);
  const [category, setCategory] = useState('');
  const [manualGrid, setGrid] = useState<boolean>();
  const [recent, setRecent] = useState(false);
  const scale = useScale(preview || layout !== 'desktop' ? undefined : ctx.deviceId);
  const [manualWeight, setManualWeight] = useState(false);
  const liveWeight = scale.live && !manualWeight;
  const [panel, setPanel] = useState<Panel | null>(null);
  const [value, setValue] = useState('');
  const [grams, setGrams] = useState(false);
  const [choices, setChoices] = useState<SelectedProductOption[]>([]);
  const [pendingQty, setPendingQty] = useState(1);
  const [pending, setPending] = useState<Product>();
  const local = useRef<Attempt | null>(null);
  const attempt = saved ?? local;
  const phone = layout === 'phone';
  const [page, navigate] = useState<'home'|'sale'|'quick'>(()=>cart.lines.length ? 'sale' : 'home');
  const [origin, from] = useState<'home'|'sale'>('sale');
  const mobile = phone && !preview && !!deviceToken;
  const overlay = mobile && page !== 'sale';
  const count = cart.lines.reduce((n,l)=>n+(l.product.soldByWeight ? 1 : l.qty),0);
  const [step, setStep] = useState<Step>(() => attempt.current ? 'Pagamento' : 'Produtos');
  const paying = step === 'Pagamento';
  const rail = !phone && slots?.categories === 'RAIL_LEFT';
  const stage = !phone && slots?.shell === 'STAGE';
  const Catalog = rail || stage ? 'div' : React.Fragment;
  const touchDrawer = !phone && slots?.catalog === 'BIG_TOUCH';
  const useMenu = phone || slots?.fkeys === 'MENU';
  const viewingCart = phone && step === 'Carrinho';
  const [camera, setCamera] = useState(false);
  const closeCamera = React.useCallback(() => setCamera(false), []);
  const menu = useRef<HTMLDialogElement>(null);
  function setPaying(open: boolean) {
    setStep(open ? 'Pagamento' : transition(step, 'back', cart.lines.length));
  }
  const [receipt, setReceipt] = useState<Receipt>();
  const [returnOpen, setReturnOpen] = useState(false);
  const [modeOpen, setModeOpen] = useState(false);
  const [cashOpen, setCashOpen] = useState(false);
  const [pix,setPix]=useState<PixAttempt>();
  const [reviews,setReviews]=useState<string|null>(null);
  const [renew,setRenew]=useState(false);
  const pixKey='pdv-pix:'+session.id;
  useEffect(()=>{
    if(!online||!deviceToken||preview||pix||paying||receipt||returnOpen||cashOpen||modeOpen)return;
    let live=true;
    async function resume(){
      if(document.hidden)return;
      try{
        const result=await pixApi.resume(deviceToken!);
        if(!live)return;
        setReviews(result.reviews);
        if(result.sale){
          setPix({sale:result.sale});
          try{
            const saved=JSON.parse(sessionStorage.getItem(pixKey)??'null');
            if(saved?.order===result.sale.order_id && Array.isArray(saved.cart?.lines))setCart(saved.cart);
          }catch{/* O resumo no servidor continua disponível. */}
        }
      }catch{/* Repete quando o aparelho estiver conectado. */}
    }
    void resume();
    const timer=setInterval(resume,15000);
    return ()=>{live=false;clearInterval(timer);};
  },[pixKey,deviceToken,online,preview,!!pix,paying,!!receipt,returnOpen,cashOpen,modeOpen]);
  const checkingOut = !!pix || paying || !!receipt || returnOpen || cashOpen;
  useEffect(() => {
    if (modeOpen || checkingOut || panel || covered || viewingCart || !online || layout === 'desktop') closeCamera();
  }, [modeOpen, checkingOut, panel, covered, viewingCart, online, layout, closeCamera]);
  function openDrawer() {
    if (!deviceToken || preview || checkingOut || !online) return;
    if (cart.lines.length || attempt.current) return setNotice('Conclua ou descarte a venda antes de acessar o caixa.');
    close();
    setCashOpen(true);
  }
  const reprice = useRef(false);
  const latestCart = useRef(cart);
  React.useLayoutEffect(() => { latestCart.current = cart; }, [cart]);
  const [notice, setNotice] = useState('');
  const input = useRef<HTMLInputElement>(null);
  const root = useRef<HTMLElement>(null);
  React.useLayoutEffect(() => {
    const viewport = window.visualViewport;
    const frame = root.current?.closest<HTMLElement>('.sale-frame');
    if (!phone || !frame || !viewport || preview) return;
    const fit = () => {
      frame.style.setProperty('--pdv-viewport', Math.round(viewport.height) + 'px');
    };
    fit();
    viewport.addEventListener('resize', fit);
    return () => {
      viewport.removeEventListener('resize', fit);
      frame.style.removeProperty('--pdv-viewport');
    };
  }, [phone, preview]);
  const dialog = useRef<HTMLDialogElement>(null);
  const selected = cart.lines.find((l) => l.key === cart.selected);
  const index = useMemo(() => indexCatalog(products), [products]);
  const tabs = useMemo(() => buildTabs(products), [products]);
  const { term, prefix, matches: allMatches, exact, ambiguous } = index(query);
  const showItem = preview ? preview.item : recent && !!selected;
  const portraitTablet = layout === 'tablet' && orientation === 'portrait';
  const grid = preview?.grid ?? (phone || (manualGrid ?? (!showItem && (portraitTablet || design?.layout.rest_panel === 'PRODUCTS'))));
  React.useLayoutEffect(() => {
    if (preview || checkingOut) return;
    setRecent(!!selected);
    if (!selected) return;
    const timer = setTimeout(() => setRecent(false), HERO_REST_MS);
    return () => clearTimeout(timer);
  }, [selected, preview, checkingOut]);
  const matches = grid && !term && slots?.categories !== 'NONE' ? filterByTab(allMatches, category) : allMatches;
  const results = grid ? matches : term ? matches.slice(0, 8) : [];
  const coupon = useCoupon(ctx.tenantId, cart, online && !preview);
  const orderSubtotal = subtotal(cart);
  const total = orderSubtotal - coupon.discount;
  const [displayPix, setDisplayPix] = useState<Pix>();
  const openDisplay = useCustomerDisplay(!preview && ctx.register?.customerDisplayEnabled ? ctx.register.id : undefined,
    deviceToken, design && {name:ctx.storeName, logo:ctx.logoUrl, items:media ?? [],
      design:{type:design.type,colors:design.colors,brand:design.brand,screensaver:design.screensaver}},
    cart, coupon.discount, pix ? displayPix : undefined, receipt);
  useEffect(() => {
    if (preview) return;
    let live = true;
    setLoading(true);
    setFailure('');
    setProducts([]);
    loadCatalog(ctx.tenantId)
      .then((data) => {
        if (!live) return;
        setProducts(data);
        if (reprice.current) {
          reprice.current = false;
          const prices = new Map(data.map(product => [product.id, product]));
          setCart({ ...latestCart.current, lines: latestCart.current.lines.map(line => ({
            ...line, product: prices.get(line.product.id) ?? line.product,
          })) });
        }
        setCategory(key => filterByTab(data, key).length ? key : '');
      })
      .catch((e) => {
        if (live)
          setFailure(
            e instanceof Error && e.message.startsWith('Sessão do operador')
              ? e.message
              : 'Não foi possível carregar os produtos.',
          );
      })
      .finally(() => {
        if (live) setLoading(false);
      });
    return () => {
      live = false;
    };
  }, [ctx.tenantId, reload]);
  useEffect(() => {
    if (preview || checkingOut) return;
    if (panel) {
      dialog.current?.showModal();
      if (panel === 'Peso' && liveWeight) dialog.current?.focus();
      else if (panel !== 'Balança') dialog.current?.querySelector('input')?.select();
    } else if (online && layout === 'desktop') input.current?.focus();
  }, [panel, online, loading, checkingOut, layout]);
  useEffect(() => {
    if (preview) return;
    document.querySelector('.sale-line[aria-pressed=true]')?.scrollIntoView?.({ block: 'nearest' });
  }, [cart.lines, cart.selected]);
  const search = React.useCallback((text: string) => {
    setQuery(text);
    setCursor(-1);
    setNotice('');
  }, []);
  function close() {
    setPanel(null);
    setNotice('');
    setValue('');
    setPending(undefined);
    if (layout === 'desktop') input.current?.focus();
  }
  function reset() {
    setStep(transition(step, 'done', 0));
    onSaleEnded?.();
    setCart(emptyCart);
    search('');
    setGrid(undefined);
    close();
  }
  function insert(product: Product, qty: number) {
    if (product.groups.length && panel !== 'Adicionais') {
      setPending(product);
      setPendingQty(qty);
      setChoices([]);
      setNotice('');
      setPanel('Adicionais');
      return;
    }
    setCart(
      add(cart, product, qty, cart.idempotencyKey ?? newSaleKey(), product.groups.length ? choices : []),
    );
    if (!manualGrid) setGrid(undefined);
    search('');
    close();
  }
  function choose(product: Product) {
    try {
      if (product.soldByWeight && prefix === undefined) {
        setPending(product);
        setGrams(false);
        setManualWeight(!scale.live);
        setPanel('Peso');
        setValue('');
        setNotice('');
        return;
      }
      insert(product, quantity(prefix ?? '1', product.soldByWeight));
    } catch (e) {
      setNotice((e as Error).message);
      if (layout === 'desktop') input.current?.focus();
    }
  }
  function submit() {
    if (ambiguous && cursor < 0) return setNotice('Mais de um produto com este SKU. Escolha na lista.');
    if (cursor < 0 && !exact && labelFormat?.enabled && !loading) {
      try {
        const label = parseScaleLabel(term, labelFormat);
        if (label) {
          const item = scaleItem(label, products);
          insert(item.product, item.qty);
          if (label.cents && label.cents !== item.subtotal)
            setNotice(`Valor recalculado pelo preço atual: ${money(item.subtotal)} (etiqueta ${money(label.cents)})`);
          return;
        }
      } catch (error) {
        setNotice((error as Error).message);
        input.current?.select();
        return;
      }
    }
    const product = cursor >= 0 ? results[cursor] : (exact ?? results[0]);
    if (!term && cursor < 0) return;
    if (!product) {
      setNotice(
        loading ? 'Aguarde o catálogo e pressione Enter.' : 'Produto não encontrado. Confira a referência.',
      );
      return;
    }
    choose(product);
  }
  function confirm(e: React.FormEvent) {
    e.preventDefault();
    try {
      if (panel === 'Cupom') {
        const couponCode = value.toUpperCase().replace(/\s+/g, '');
        if (!couponCode) return setNotice('Digite o código do cupom.');
        setCart({ ...cart, couponCode, lines: [...cart.lines] });
      }
      if (panel === 'Sair') return onLogout();
      if (panel === 'Nova venda') return reset();
      if (panel === 'Adicionais' && pending) {
        if (!validateOptionSelection(pending.groups, choices).valid) return;
        return insert(pending, pendingQty);
      }
      if (panel === 'Peso' && pending) {
        if (!liveWeight) return insert(pending, kilos(value, grams));
        const weight = scale.current();
        if (!weight || weight !== scale.stable) return setNotice('Aguarde o peso estável.');
        return insert(pending, kilos(String(weight), true));
      }
      if (panel === 'Quantidade' && selected) setCart(edit(cart, selected.key, value));
      if (panel === 'Excluir item' && selected) {
        if (cart.lines.length === 1) setGrid(undefined);
        setCart(remove(cart, selected.key));
      }
      close();
    } catch (error) {
      setNotice((error as Error).message);
    }
  }
  function action(key: Key) {
    setNotice('');
    if (layout === 'desktop') input.current?.focus();
    switch (key) {
      case 'F2':
        return selected ? setPanel('Nova venda') : reset();
      case 'F3':
        if (selected) setValue(displayQty(selected.qty, selected.product.soldByWeight));
        return selected ? setPanel('Quantidade') : setNotice('Selecione um item do pedido.');
      case 'F5':
        if (!cart.lines.length) return setNotice('Adicione itens antes de fechar a venda.');
        if (reprice.current) return setNotice('Atualize o catálogo antes de fechar a venda.');
        if (!preview && deviceToken) {
          if (phone) setStep(transition(step, 'next', cart.lines.length));
          else setPaying(true);
        }
        return;
      case 'F6':
        if (preview || !deviceToken || checkingOut) return;
        if (cart.lines.length || attempt.current) return setNotice('Conclua ou descarte a venda antes de devolver.');
        return setReturnOpen(true);
      case 'F7':
        return selected ? setPanel('Cupom') : setNotice('Adicione um produto antes de aplicar um cupom.');
      case 'F10':
        if (!mobile || checkingOut || viewingCart) return;
        closeCamera();
        from(page === 'home' ? 'home' : 'sale');
        return navigate('quick');
      case 'F9':
        if (phone) {
          setCategory('');
          search('');
          return setStep('Produtos');
        }
        search('');
        setCategory('');
        return setGrid(grid && showItem ? undefined : !grid);
      case 'F11':
        return selected ? setPanel('Excluir item') : setNotice('Selecione um item do pedido.');
    }
  }
  useEffect(() => {
    if (preview || checkingOut || overlay) return;
    function keydown(e: KeyboardEvent) {
      if (touchDrawer && drawer && e.key === 'Escape' && !checkingOut && !panel) return toggleDrawer(false);
      if (modeOpen || menu.current?.open || e.altKey || e.ctrlKey || e.metaKey || e.isComposing) return;
      if (e.key === 'F1') {
        e.preventDefault();
        if (!e.repeat && (!panel || panel === 'Sair')) openDrawer();
        return;
      }
      if (!online && ((e.key !== 'F5' && e.key !== 'F6') || panel)) return;
      if (e.key === 'Escape') {
        if (camera) return closeCamera();
        e.preventDefault();
        if (!panel) {
          setGrid(showItem ? undefined : false);
          search('');
        }
        close();
        return;
      }
      if (panel === 'Peso' && liveWeight && e.key === 'Enter' && !(e.target instanceof HTMLButtonElement)) {
        e.preventDefault();
        if (!e.repeat && scale.stable) dialog.current?.querySelector('form')?.requestSubmit();
        return;
      }
      if (panel) return;
      if (Object.hasOwn(labels, e.key)) {
        e.preventDefault();
        if (!e.repeat) action(e.key as Key);
        return;
      }
      if (e.target instanceof HTMLSelectElement && !/^[0-9]$/.test(e.key)) return;
      if (e.target !== input.current) {
        if (e.key.length === 1 && e.key !== ' ') {
          e.preventDefault();
          input.current?.focus();
          if (viewingCart) setStep('Produtos');
          search(query + e.key);
        }
        return;
      }
      if (e.key === 'Enter') {
        e.preventDefault();
        submit();
      }
      if (results.length && ['ArrowDown', 'ArrowUp'].includes(e.key)) {
        e.preventDefault();
        const next =
          e.key === 'ArrowDown'
            ? (cursor + 1) % results.length
            : cursor <= 0
              ? results.length - 1
              : cursor - 1;
        setCursor(next);
        document.getElementById('suggestion-' + next)?.scrollIntoView?.({ block: 'nearest' });
      }
    }
    window.addEventListener('keydown', keydown);
    return () => window.removeEventListener('keydown', keydown);
  });
  const [submitBuffered, setSubmitBuffered] = useState(false);
  const readCode = React.useCallback((text: string) => {
    search(text);
    setSubmitBuffered(true);
  }, [search]);
  React.useLayoutEffect(() => {
    if (!covered) return;
    menu.current?.close();
    setCashOpen(false);
    toggleDrawer(false);
    setReceipt(undefined);
    close();
    search('');
    setCategory('');
    setGrid(undefined);
  }, [covered]);
  React.useLayoutEffect(() => {
    if (!delivery || checkingOut || modeOpen || overlay) return;
    delivery.current = (text, key) => {
      if (key === 'F2' || key === 'F9') return action(key);
      if (layout === 'desktop') input.current?.focus();
      search(query + text);
      if (key === 'Enter') setSubmitBuffered(true);
    };
    return () => { delivery.current = null; };
  });
  // O índice, a quantidade e as sugestões precisam refletir a leitura inteira.
  React.useLayoutEffect(() => {
    if (!submitBuffered) return;
    setSubmitBuffered(false);
    if (online) submit();
  }, [submitBuffered]);
  function shortcut(key: Key) {
    const disabled = ['F4', 'F8'].includes(key) || (key === 'F10' && (!mobile || viewingCart)) || (key === 'F6' && (!!preview || !deviceToken));
    const button = (
      <button
        key={key}
        type="button"
        className={key === 'F9' || key === 'F5' ? 'accent' : 'tile'}
        title={disabled ? 'Em breve' : undefined}
        disabled={disabled}
        onClick={() => action(key)}
      >
        <kbd>{key}</kbd>
        {key === 'F9' && grid && !phone ? 'Voltar' : labels[key]}
      </button>
    );
    return button;
  }
  const refreshCatalog = (
          <button
            className="tile"
            aria-label="Atualizar catálogo"
            disabled={loading}
            onClick={() => {
              setReload(reload + 1);
              search('');
            }}
          >
            <RefreshCw size={18} />
          </button>
  );
  const cashButton = !preview && deviceToken && phone && (
    <button className="tile cash-trigger" disabled={!online} onClick={openDrawer}>Caixa <kbd>F1</kbd></button>
  );
  const status = (
      <div className="sale-status">
        <b>● {online ? 'Online' : 'Sem conexão'}</b>
        <span>Caixa {session.register.number} aberto</span>
        <span>{operator.name}</span>
        <span>PDV v2 · {ctx.deviceName}</span>
        {ctx.deviceId && !preview && <button className="tile" disabled={!online} onClick={() => {setNotice('');setPanel('Balança');}}>
          {scale.enabled ? <span className="scale-chip" data-live={scale.live}>Balança: {!scale.live ? 'desconectada' : scale.grams && !scale.stable ? 'estabilizando' : 'conectada'}</span> : 'Balança'}
        </button>}
        <Clock />
        <button
          className="tile"
          onClick={() => {
            setNotice('');
            setPanel('Sair');
          }}
        >
          Sair (trocar operador)
        </button>
      </div>
  );
  const actions = (
    <>
      <nav className="sale-tabs">
        {layout === 'desktop' && openDisplay && <button className="tile" onClick={openDisplay}>Tela do cliente</button>}
        {layout !== 'desktop' && cashButton}
        {(Object.keys(labels) as Key[]).filter(k => layout !== 'desktop' || (k !== 'F2' && k !== 'F9')).map(shortcut)}
        <button className="tile" disabled title="Chega com a aprovação do gerente">
          Desconto
        </button>
      </nav>
      {phone && status}
    </>
  );
  return (
    <section ref={root} className="sale" data-mobile={mobile || undefined} data-pdv-layout={layout} data-tile={design?.shape.tile} data-motion={design?.motion} data-testid="pdv-ready">
      {overlay && (page === 'home'
        ? <MobileHome token={deviceToken!} store={ctx.storeName} online={online}
          sale={()=>navigate('sale')} quick={()=>action('F10')}
          cash={()=>{if(cart.lines.length)navigate('sale');openDrawer()}} profile={()=>menu.current?.showModal()}/>
        : <QuickProduct tenant={ctx.tenantId} back={()=>navigate(origin)}
          add={(p,n)=>{insert(p,n);navigate('sale')}}/>)}
      {phone && !overlay && <header className="phone-steps">
        {mobile && !viewingCart && <MobileTitle menu={()=>{closeCamera();menu.current?.showModal()}} count={count} back={()=>{closeCamera();navigate('home')}} cart={()=>setStep('Carrinho')}/>}
        {(!mobile || viewingCart) && <button className="tile" aria-label="Menu" onClick={() => { closeCamera(); menu.current?.showModal(); }}><Menu /></button>}
        {(!mobile || viewingCart) && <span>{viewingCart ? '2 · Carrinho' : '1 · Produtos'} / 3</span>}
        {viewingCart && <button className="tile" onClick={() => setStep(transition(step, 'back', cart.lines.length))}>Voltar</button>}
      </header>}
      {!overlay && !viewingCart && <aside className="sale-find">
        {!phone && !preview && deviceToken && <Modes key={session.id} onActive={setModeOpen} token={deviceToken} online={online} cash={openDrawer} paused={checkingOut || !!panel || !!covered} />}
        {phone && showItem && selected && !term && <CurrentItem line={selected} money={money} orderSubtotal={orderSubtotal} />}
        {(!grid || (stage && showItem)) && !term && (showItem && selected ? (
          <CurrentItem line={selected} money={money} orderSubtotal={orderSubtotal} />
        ) : (
          <div className="sale-logo">
            {logo ? <img src={logo} alt="" /> : <Store size={68} />}
            <h1>{design?.brand.name || ctx.storeName}</h1>
            {design?.brand.tagline && <small>{design.brand.tagline}</small>}
          </div>
        ))}
        <div className="flex gap-2">
          {layout === 'desktop' && cashButton}
          <label className="reference">
            {mobile ? <Search/> : <ScanBarcode />}
            <input
              ref={input}
              aria-label="Referência + Enter"
              placeholder={phone ? 'Buscar produto ou código' : 'Referência + Enter'}
              autoComplete="off"
              value={query}
              onChange={(e) => search(e.target.value)}
            />
          </label>
          {!preview && layout !== 'desktop' && <button className="tile" aria-label="Câmera"
            title="Câmera" aria-pressed={camera} disabled={loading || !online}
            onClick={() => setCamera(!camera)}>{mobile ? <ScanBarcode/> : <Camera />}</button>}
          {!mobile && refreshCatalog}
        </div>
        {camera && online && !checkingOut && !panel && !covered && layout !== 'desktop' &&
          <CameraPanel close={closeCamera} read={readCode} />}
        {!term && !grid && <small>Código de barras, SKU ou nome · Exemplo: 3*123</small>}
        {layout === 'desktop' && <div className="flex gap-2">
          {shortcut('F2')}
          {shortcut('F9')}
        </div>}
        {!!reviews&&<p role="alert" className="pix-review">PIX recebido de venda cancelada — confira ({reviews})</p>}
        {!panel && notice && <p role="status">{notice}</p>}
        {loading ? (
          <div
            aria-label="Carregando produtos"
            className="h-12 rounded-xl bg-white/10 motion-safe:animate-pulse"
          />
        ) : failure ? (
          <div role="alert">
            {failure}{' '}
            <button className="tile" onClick={() => setReload(reload + 1)}>
              Tentar de novo
            </button>
          </div>
        ) : (
          <>
            {term && products.length > 0 && (
              <small aria-live="polite">Buscando em todas as categorias</small>
            )}
            <Catalog {...(rail || stage ? { className: 'catalog-slots' } : {})}>
              {grid && slots?.categories !== 'NONE' && products.length > 0 && (
                <CategoryTabs preview={!!preview} vertical={rail} icons={rail && slots?.shell === 'SIDE_RAIL'} tabs={tabs} active={term ? '' : category} onSelect={key => {
                  setCategory(key);
                  search('');
                }} />
              )}
              {(grid || term) && !results.length ? (
                <div className="sale-empty sale-no-results" id="sale-products" aria-live="polite">
                  {!products.length ? (
                    <>
                      <Package size={40} />
                      <b>Nenhum produto cadastrado.</b>
                      <span>Cadastre produtos no painel da loja.</span>
                    </>
                  ) : (
                    <>
                      <SearchX size={40} />
                      <b>Nenhum produto encontrado para “{query.trim()}”</b>
                      <span>Confira o código ou tente parte do nome.</span>
                    </>
                  )}
                </div>
              ) : grid ? (
                <ProductGrid key={term || category} products={results} cursor={cursor} choose={choose} money={money} />
              ) : term && (
                <div className="sale-list">
                  {results.map((p, i) => (
                    <button
                      id={'suggestion-' + i}
                      key={p.id}
                      className="tile"
                      aria-pressed={cursor === i}
                      onClick={() => choose(p)}
                    >
                      <span>
                        {p.name}
                        <small>{p.sku || p.codes[0]}</small>
                      </span>
                      <strong>
                        {money(p.priceCents)}/{p.unit}
                      </strong>
                    </button>
                  ))}
                </div>
              )}
            </Catalog>
          </>
        )}
      </aside>}
      {touchDrawer && <button className="accent order-toggle" aria-expanded={drawer}
        onClick={() => toggleDrawer(!drawer)}>{drawer ? 'Fechar pedido' : 'Pedido'} · {cart.lines.length} · {money(total)}</button>}
      {(!phone || viewingCart) && (!touchDrawer || drawer) && <article className="sale-order">
        {viewingCart && notice && <p role="status">{notice}</p>}
        {viewingCart && <div className="flex gap-2">{shortcut('F3')}{shortcut('F11')}</div>}
        <header>
          <ReceiptText size={21} /> Pedido{' '}
          <small>
            {cart.lines.length} {cart.lines.length === 1 ? 'item' : 'itens'}
          </small>
        </header>
        <div className="sale-lines">
          {!selected && (
            <div className="sale-empty">
              <ShoppingBasket size={48} />
              <b>Pedido vazio</b>Bipe um produto ou digite para buscar
            </div>
          )}
          {cart.lines.map((l, i) => (
            <button
              key={l.key}
              className="sale-line"
              aria-pressed={selected === l}
              onClick={() => {
                setCart({ ...cart, selected: l.key });
                if (layout === 'desktop') input.current?.focus();
              }}
            >
              <small>{String(i + 1).padStart(2, '0')}</small>
              <span>
                {l.product.name}
                {l.options.map((o) => (
                  <small key={o.groupId + o.optionId}>
                    + {o.qty} ×{' '}
                    {
                      l.product.groups
                        .find((g) => g.id === o.groupId)
                        ?.options.find((opt) => opt.id === o.optionId)?.name
                    }
                  </small>
                ))}
                <small>
                  {displayQty(l.qty, l.product.soldByWeight)} {l.product.unit} × {money(unitCents(l))}
                </small>
              </span>
              <strong>{money(lineCents(l))}</strong>
            </button>
          ))}
        </div>
        <footer>
          {cart.couponCode && (
            <div className="flex items-center justify-between gap-2">
              <small aria-live="polite">
                {cart.couponCode} · {coupon.message} {coupon.discount > 0 && '− ' + money(coupon.discount)}
              </small>
              <button
                className="tile"
                onClick={() => {
                  setCart({ ...cart, couponCode: undefined });
                  close();
                }}
              >
                Remover cupom
              </button>
            </div>
          )}
          {!phone && <>
          <small>Total do pedido · prévia</small>
          <strong
            key={total}
            className="sale-total"
            style={{ fontSize: 'min(var(--pdv-total, 4.6rem),' + 160 / money(total).length + 'cqi)' }}
          >
            {money(total)}
          </strong>
          </>}
        </footer>
      </article>}
      {!phone && useMenu && <div className="sale-tools">
        <button className="tile" onClick={() => menu.current?.showModal()}><Menu /> Atalhos</button>
        {layout === 'tablet' && shortcut('F9')}
        {shortcut('F5')}
      </div>}
      {useMenu ? (
        <dialog ref={menu} className="sale-dialog sale-menu" aria-label="Menu da venda"
          onClick={e => { if ((e.target as Element).closest('button')) menu.current?.close(); }}>
          <button className="tile">Fechar menu</button>
          {lockControls}
          {mobile && refreshCatalog}
          {actions}
        </dialog>
      ) : actions}
      {!phone && status}
      {mobile && !overlay && !viewingCart ? <footer className="dc-bottom">
        <div className="dc-pair"><button className="dc-gold" onClick={()=>action('F10')}><Zap/><span>Produto Rápido<small>(Venda sem cadastro)</small></span></button>
        <button className="dc-green" onClick={()=>action('F5')}>Finalizar <ChevronRight/></button></div>
        <button className="phone-total" onClick={()=>setStep('Carrinho')}><span><ShoppingCart size={34}/><i>{count}</i></span><span>{count} {count===1?'item':'itens'}<strong>Total: {money(total)}</strong></span><span className="sr-only">Ver carrinho</span></button>
      </footer> : phone && !overlay && <footer className="phone-total">
        <div><small>{cart.lines.length} {cart.lines.length === 1 ? 'item' : 'itens'} · Total</small>
          <strong>{money(total)}</strong></div>
        <button className="accent" disabled={viewingCart && !cart.lines.length}
          onClick={() => viewingCart ? action('F5') : setStep(transition(step, 'next', cart.lines.length))}>
          {viewingCart ? 'Pagar' : 'Ver carrinho'}
        </button>
      </footer>}
      {returnOpen && deviceToken && <ReturnDialog device={deviceToken} store={ctx.storeName} online={online} close={() => setReturnOpen(false)} />}
      {cashOpen && deviceToken && <CashDrawer device={deviceToken} dismiss={() => setCashOpen(false)}
        onClosed={() => { setCashOpen(false); onClosed?.(); }} />}
      {pix&&deviceToken&&<PixPanel display={openDisplay ? setDisplayPix : undefined} volume={design?.screensaver.sound==='ON'?design.screensaver.volume:0} attempt={pix} slug={ctx.slug??''} store={ctx.storeName} token={deviceToken} online={online}
        paid={paymentId=>{
          setReceipt({sale:{...pix.sale,payment_status:'PAID'},paymentId,lines:cart.lines,date:new Date(),store:ctx.storeName,
            device:[ctx.deviceName,'Caixa '+session.register.number].filter(Boolean).join(' · '),operator:operator.name});
          setPix(undefined);reset();
          try{sessionStorage.removeItem(pixKey);}catch{}
        }}
        leave={again=>{
          setPix(undefined);
          try{sessionStorage.removeItem(pixKey);}catch{}
          if(cart.lines.length){setCart({...cart,idempotencyKey:newSaleKey()});setRenew(again);setPaying(true);}
          else setNotice('PIX cancelado. Registre os itens novamente.');
        }}/>}
      {paying && deviceToken && <PaymentScreen phone={phone} slug={ctx.slug??''} renew={renew} startPix={a=>{
        try{sessionStorage.setItem(pixKey,JSON.stringify({order:a.sale.order_id,cart}));}catch{}
        setRenew(false);setPix(a);setPaying(false);
      }} attempt={attempt} deviceToken={deviceToken} cart={cart} online={online}
        total={total} coupon={coupon} removeCoupon={() => setCart({ ...cart, couponCode: undefined })}
        closed={() => { setPaying(false); onClosed?.(); }}
        back={(message = '', refresh = false) => {
          setPaying(false);
          setRenew(false);setNotice(message);
          if (refresh) {
            reprice.current = true;
            setReload(n => n + 1);
          }
        }}
        done={sale => {
          setReceipt({ sale, lines: cart.lines, date: new Date(), store: ctx.storeName,
            device: [ctx.deviceName, 'Caixa ' + session.register.number].filter(Boolean).join(' · '),
            operator: operator.name });
          setPaying(false);
          reset();
        }} />}
      {receipt && <SaleDone receipt={receipt} close={() => setReceipt(undefined)} />}
      {panel && online && (
        <dialog tabIndex={-1} ref={dialog} className={panel==='Balança'?'sale-dialog scale-settings':'sale-dialog'} aria-label={panel} onCancel={close}>
          <form onSubmit={panel==='Balança'?e=>e.preventDefault():confirm}>
            <h2>{panel}</h2>
            {panel==='Balança' && (layout === 'desktop' ? <ScalePanel scale={scale}/> :
              <p>Balança conectada só funciona no Chrome ou Edge do computador. Use a etiqueta ou digite o peso.</p>)}
            {panel === 'Adicionais' && pending && (
              <>
                <b>{pending.name}</b>
                <ProductOptionsSelector
                  groups={pending.groups}
                  selections={choices}
                  onChange={(next) => {
                    setNotice('');
                    setChoices(
                      next.map((o) => {
                        if (pending.groups.find((g) => g.id === o.groupId)?.type !== 'FLAVOR_SPLIT') return o;
                        const count = next
                          .filter((n) => n.groupId === o.groupId)
                          .reduce((sum, n) => sum + n.qty, 0);
                        return { ...o, fraction: 1 / count };
                      }),
                    );
                  }}
                />
              </>
            )}
            {panel === 'Sair' && deviceToken && <button className="tile" type="button" disabled={!online} onClick={openDrawer}>Caixa</button>}
            {panel === 'Sair' && 'Descartar a venda e sair? O caixa continuará aberto.'}
            {panel === 'Nova venda' && 'Descartar os itens deste pedido?'}
            {panel === 'Excluir item' && 'Excluir ' + selected?.product.name + ' do pedido?'}
            {panel === 'Peso' && pending && (
              <WeightPanel live={liveWeight} reading={scale.grams} stable={scale.stable}
                offline={scale.enabled && !scale.live} manual={() => {setManualWeight(true);setNotice('');}} name={pending.name} price={pending.priceCents} value={value} grams={grams}
                unit={setGrams} change={text => { setManualWeight(true); setValue(text); setNotice(''); }} />
            )}
            {(panel === 'Quantidade' || panel === 'Cupom') && (
              <label>
                {panel === 'Cupom' ? 'Código do cupom' : (pending ?? selected?.product)?.name}
                <input
                  aria-label={panel}
                  inputMode={panel === 'Cupom' ? 'text' : 'decimal'}
                  value={value}
                  onChange={(e) => {
                    setValue(e.target.value);
                    setNotice('');
                  }}
                />
              </label>
            )}
            {notice && <p role="alert">{notice}</p>}
            <div className="flex gap-2">
              <button type="button" className="tile" onClick={close}>
                {panel==='Balança'?'Fechar':'Cancelar'}
              </button>
              {panel!=='Balança' && <button type="submit" className="accent"
                disabled={panel==='Peso' && liveWeight && !scale.stable}>
                {panel === 'Sair' ? 'Deixar aberto e sair' : 'Confirmar'}
              </button>}
            </div>
          </form>
        </dialog>
      )}
    </section>
  );
}
