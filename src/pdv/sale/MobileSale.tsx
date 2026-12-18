import { useEffect, useState } from "react";
import {
  ArrowLeft,
  Bell,
  ChevronDown,
  CircleUserRound,
  Smartphone,
  Package,
  Boxes,
  Users,
  Zap,
  CircleDollarSign,
  ChartColumn,
  Settings,
  Banknote,
  Store,
  ChevronRight,
  ClipboardList,
  Pencil,
  Info,
  ShoppingCart,
} from "lucide-react";
import { pdvClient } from "../device/pdvDeviceApi";
import { formatBRL } from "../pdvErrors";
import type { Product } from "./pdvCatalogApi";
import "./mobile.css";

const links = [
  ["Produtos", Package, "products"],
  ["Estoque", Boxes, "inventory"],
  ["Clientes", Users, "customers"],
  ["Produto Rápido", Zap, "quick"],
  ["Caixa", CircleDollarSign, "cash"],
  ["Relatórios", ChartColumn, "reports"],
] as const;
const panel = (page: string) =>
  window.open("/#/painel/est-" + page, "_blank", "noopener");
export function MobileHome({
  token,
  store,
  online,
  sale,
  quick,
  cash,
  profile,
}: {
  token: string;
  store: string;
  online: boolean;
  sale: () => void;
  quick: () => void;
  cash: () => void;
  profile: () => void;
}) {
  const [today, setToday] = useState<{
    pending: number | null;
    sales: number;
    amount: number;
  }>();
  useEffect(() => {
    let live = true;
    async function refresh() {
      try {
        const { data, error } = await pdvClient().rpc("pdv_mobile_today", {
          p_device_token: token,
        });
        if (live) setToday(error ? undefined : data);
      } catch {
        if (live) setToday(undefined);
      }
    }
    void refresh();
    const timer = setInterval(refresh, 60000);
    return () => {
      live = false;
      clearInterval(timer);
    };
  }, [token, online]);
  const badge = today?.pending != null && <i>{today.pending}</i>;
  return (
    <div className="dc-home">
      <header>
        <div>
          <svg
            className="dc-logo"
            aria-hidden="true"
            viewBox="0 0 90 48"
            fill="#00c525"
          >
            <path
              fillRule="evenodd"
              d="M4 2h21a22 22 0 1 1 0 44H1l1-19h13l-1 7h10a10 10 0 1 0 0-20h-8l-1 7H3z"
            />
            <path d="M88 10a23 23 0 1 0 0 28L78 30a11 11 0 1 1 0-12z" />
          </svg>
          <b>
            Delivery
            <br />
            Channel
            <br />
            PDV
          </b>
          <button aria-label="Notificações" onClick={() => panel("orders")}>
            <Bell />
            {badge}
          </button>
          <button aria-label="Perfil do operador" onClick={profile}>
            <CircleUserRound />
          </button>
        </div>
        <div>
          <button onClick={() => panel("dashboard")}>
            <Store size={25} />
            {store}
            <ChevronDown />
          </button>
          <span>
            {online ? (
              <>
                <em /> Online
              </>
            ) : (
              "Offline"
            )}
          </span>
        </div>
      </header>
      <main>
        <div className="dc-pair">
          <button className="dc-green" onClick={sale}>
            <Register />
            Nova Venda (PDV)
          </button>
          <button onClick={() => panel("orders")}>
            <Smartphone size={34} />
            <span>Pedidos do App</span>
            {badge}
          </button>
        </div>
        <div className="dc-grid">
          {links.map(([label, Icon, key]) => (
            <button
              key={key}
              className={key === "quick" ? "dc-gold" : ""}
              onClick={
                key === "quick"
                  ? quick
                  : key === "cash"
                    ? cash
                    : () => panel(key)
              }
            >
              <Icon />
              {label}
            </button>
          ))}
        </div>
        <div className="dc-config">
          <button onClick={() => panel("settings")}>
            <Settings />
            Configurações
          </button>
          <button className="dc-row dc-banner" onClick={quick}>
            <Zap />
            <span>
              Produto Rápido
              <small>
                Venda itens sem cadastro (ex.: bala, bombom, dose, etc.)
              </small>
            </span>
            <ChevronRight />
          </button>
        </div>
        <article>
          <div className="dc-row">
            Resumo do Dia
            <button onClick={() => panel("reports")}>
              Ver mais <ChevronRight size={17} />
            </button>
          </div>
          <div className="dc-pair">
            <div>
              <ChartColumn />
              Vendas<strong>{today?.sales ?? "—"}</strong>
            </div>
            <div>
              <Banknote />
              Faturamento
              <strong>{today ? formatBRL(today.amount) : "—"}</strong>
            </div>
          </div>
        </article>
      </main>
      <nav>
        <button aria-current="page" onClick={sale}>
          <Register />
          PDV
        </button>
        <button onClick={() => panel("orders")}>
          <ClipboardList />
          Pedidos
        </button>
        <button onClick={() => panel("products")}>
          <Package />
          Produtos
        </button>
        <button onClick={() => panel("reports")}>
          <ChartColumn />
          Relatórios
        </button>
      </nav>
    </div>
  );
}
type Suggestion = { name: string; unitPrice: number };
const defaults: Suggestion[] = [
  { name: "Bala", unitPrice: 0.5 },
  { name: "Chocolate", unitPrice: 5 },
  { name: "Salgadinho", unitPrice: 4 },
  { name: "Dose", unitPrice: 5 },
  { name: "Gelo", unitPrice: 2 },
];
const icons = [
  "🍬",
  "🍫",
  <svg key="snack" width="32" height="32" viewBox="0 0 32 32">
    <path
      fill="#ffb905"
      stroke="#df7905"
      d="M4 2h24l-2 5q4 9 0 18l2 5H4l2-5Q2 16 6 7z"
    />
    <path stroke="#fff082" strokeWidth="2" d="M6 5h20M6 27h20M8 9q-3 7 0 13" />
    <ellipse
      fill="#ffe05a"
      cx="17"
      cy="16"
      rx="8"
      ry="6"
      transform="rotate(-30 17 16)"
    />
  </svg>,
  "🥃",
  "🧊",
];

function Register() {
  return (
    <svg
      aria-hidden="true"
      width="46"
      height="40"
      viewBox="0 0 50 42"
      fill="none"
      stroke="currentColor"
      strokeWidth="3"
      strokeLinejoin="round"
    >
      <rect x="3" y="31" width="44" height="9" rx="2" />
      <path d="M6 31l5-16h28l5 16M13 15V5h12v10M12 10h14M36 15v-3M8 36h5m4 0h5" />
      <rect x="30" y="2" width="13" height="10" rx="1" />
      <path d="M14 20h3m2 0h3m2 0h3m-14 5h3m2 0h3m2 0h3" />
      <rect x="31" y="20" width="6" height="6" rx="1" />
    </svg>
  );
}
export function quickProduct(name: string, raw: string): Product {
  const cents = Math.round(Number(raw.replace(",", ".")) * 100);
  if (
    !name.trim() ||
    name.trim().length > 80 ||
    !/^\d{1,5}([.,]\d{1,2})?$/.test(raw) ||
    cents < 1
  )
    throw Error("Confira a descrição e o preço de R$ 0,01 a R$ 99.999,99.");
  return {
    custom: true,
    name: name.trim(),
    priceCents: cents,
    listPriceCents: cents,
    id: crypto.randomUUID(),
    unit: "un",
    soldByWeight: false,
    sku: "",
    codes: [],
    category: "",
    categoryId: null,
    categoryColor: null,
    categoryImage: null,
    categoryOrder: 0,
    photo: null,
    groups: [],
  };
}
export function QuickProduct({
  tenant,
  back,
  add,
}: {
  tenant: string;
  back: () => void;
  add: (p: Product, n: number) => void;
}) {
  const [name, setName] = useState(""),
    [price, setPrice] = useState(""),
    [qty, setQty] = useState(1);
  const [items, setItems] = useState(defaults),
    [canEdit, allow] = useState(false),
    [editing, edit] = useState<number | null>(null),
    [busy, save] = useState(false),
    [error, warn] = useState("");
  useEffect(() => {
    let live = true;
    async function load() {
      try {
        const { data, error } = await pdvClient().rpc("pdv_mobile_settings", {
          p_tenant: tenant,
        });
        if (!live || error) return;
        setItems(data.suggestions ?? defaults);
        allow(["OWNER", "MANAGER"].includes(data.role));
      } catch {
        if (live) warn("Usando sugestões padrão.");
      }
    }
    void load();
    return () => {
      live = false;
    };
  }, [tenant]);
  function fill(i: number) {
    setName(items[i].name);
    setPrice(items[i].unitPrice.toFixed(2).replace(".", ","));
    warn("");
    if (editing !== null) edit(i);
  }
  return (
    <div className="dc-quick">
      <header>
        <button aria-label="Voltar" onClick={back}>
          <ArrowLeft />
        </button>
        <Zap /> Produto Rápido
        <p>Venda um item sem precisar cadastrar</p>
      </header>
      <main>
        <form
          onSubmit={async (e) => {
            e.preventDefault();
            try {
              const p = quickProduct(name, price);
              if (editing === null) return add(p, qty);
              const next = items.map((item, i) =>
                i === editing
                  ? { name: p.name, unitPrice: p.priceCents / 100 }
                  : item,
              );
              save(true);
              const { error } = await pdvClient().rpc("pdv_mobile_settings", {
                p_tenant: tenant,
                p_suggestions: next,
              });
              if (error) throw Error("Não foi possível salvar as sugestões.");
              setItems(next);
              edit(null);
              warn("");
            } catch (e) {
              warn((e as Error).message);
            } finally {
              save(false);
            }
          }}
        >
          <label>
            Descrição do item <em>*</em>
            <input
              required
              maxLength={80}
              placeholder="Bala, Bombom, Chocolate, Dose, etc."
              value={name}
              onChange={(e) => setName(e.target.value)}
            />
          </label>
          <div className="dc-pair">
            <label>
              Preço (R$) <em>*</em>
              <input
                required
                inputMode="decimal"
                placeholder="0,00"
                value={price}
                onChange={(e) => setPrice(e.target.value)}
              />
            </label>
            {editing === null && (
              <div>
                Quantidade
                <div className="dc-row">
                  <button
                    type="button"
                    disabled={qty <= 1}
                    onClick={() => setQty(qty - 1)}
                  >
                    −
                  </button>
                  {qty}
                  <button
                    type="button"
                    disabled={qty >= 999}
                    onClick={() => setQty(qty + 1)}
                  >
                    +
                  </button>
                </div>
              </div>
            )}
          </div>
          {error && <p role="alert">{error}</p>}
          <button disabled={busy} className="dc-green">
            {editing === null ? "+ Adicionar à venda" : "Salvar sugestão"}
          </button>
          {editing !== null && (
            <button type="button" onClick={() => edit(null)}>
              Cancelar edição
            </button>
          )}
        </form>
        <section>
          <h2>
            Sugestões Rápidas{" "}
            <small>
              {editing === null ? "(toque para usar)" : "Escolha qual editar"}
            </small>
          </h2>
          <div className="dc-grid">
            {items.map(({ name, unitPrice }, i) => {
              return (
                <button
                  disabled={busy}
                  className={editing === i ? "dc-gold" : ""}
                  key={i}
                  onClick={() => fill(i)}
                >
                  <span aria-hidden="true">{icons[i]}</span>
                  {name}
                  <strong>{formatBRL(unitPrice)}</strong>
                </button>
              );
            })}
            {canEdit && (
              <button
                disabled={busy}
                onClick={() => {
                  edit(0);
                  fill(0);
                }}
              >
                <Pencil />
                Personalizar Sugestões
              </button>
            )}
          </div>
        </section>
        <div className="dc-row dc-banner">
          <Info />
          Ideal para produtos de giro rápido, itens avulsos ou quando o produto
          ainda não estiver cadastrado.
        </div>
      </main>
    </div>
  );
}
export function MobileTitle({
  back,
  cart,
  menu,
  count,
}: {
  back: () => void;
  cart: () => void;
  menu: () => void;
  count: number;
}) {
  return (
    <>
      <button aria-label="Início" onClick={back}>
        <ArrowLeft />
      </button>
      <button
        className="dc-sale-title"
        aria-label="Menu"
        aria-haspopup="dialog"
        onClick={menu}
      >
        Nova Venda (PDV)
      </button>
      <button aria-label="Ver carrinho" onClick={cart}>
        <ShoppingCart />
        <i>{count}</i>
      </button>
    </>
  );
}
