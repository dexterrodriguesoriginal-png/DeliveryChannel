import { useEffect, useState } from "react";
import {
  ArrowLeft,
  ArrowRight,
  Bell,
  ChevronDown,
  CircleUserRound,
  Smartphone,
  Package,
  Boxes,
  Users,
  Zap,
  Wallet,
  ChartColumn,
  Settings,
  Banknote,
  Store,
  Candy,
  Cookie,
  Popcorn,
  Wine,
  Snowflake,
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
  ["Caixa", Wallet, "cash"],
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
          <b>DC</b> Delivery Channel PDV{" "}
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
            {store}
            <ChevronDown />
          </button>
          <span>{online ? "🟢 Online" : "Offline"}</span>
        </div>
      </header>
      <main>
        <div className="dc-pair">
          <button className="dc-green" onClick={sale}>
            <Store size={34} />
            Nova Venda PDV
          </button>
          <button onClick={() => panel("orders")}>
            <Smartphone size={34} />
            Pedidos do App{badge}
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
        <button className="dc-row" onClick={() => panel("settings")}>
          <Settings />
          Configurações
          <ArrowRight />
        </button>
        <button className="dc-row dc-banner" onClick={quick}>
          <Zap />
          <span>
            Produto Rápido
            <small>
              Venda itens sem cadastro. Ex. balas, bombom, dose etc.
            </small>
          </span>
          <ArrowRight />
        </button>
        <article>
          <div className="dc-row">
            Resumo do Dia
            <button onClick={() => panel("reports")}>Ver mais</button>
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
          <Store />
          PDV
        </button>
        <button onClick={() => panel("orders")}>
          <Smartphone />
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
const icons = [Candy, Cookie, Popcorn, Wine, Snowflake];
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
        <Zap color="#ffcf38" /> Produto Rápido
      </header>
      <main>
        <p>Venda um item sem precisar cadastrar</p>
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
            Descrição do item *
            <input
              required
              maxLength={80}
              placeholder="Bala, Bombom, Chocolate, Dose etc."
              value={name}
              onChange={(e) => setName(e.target.value)}
            />
          </label>
          <div className="dc-pair">
            <label>
              Preço R$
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
        <h2>
          Sugestões Rápidas{" "}
          <small>
            {editing === null ? "Toque para usar" : "Escolha qual editar"}
          </small>
        </h2>
        <div className="dc-grid">
          {items.map(({ name, unitPrice }, i) => {
            const Icon = icons[i];
            return (
              <button
                disabled={busy}
                className={editing === i ? "dc-gold" : ""}
                key={i}
                onClick={() => fill(i)}
              >
                <Icon />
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
  count,
}: {
  back: () => void;
  cart: () => void;
  count: number;
}) {
  return (
    <>
      <button aria-label="Início" onClick={back}>
        <ArrowLeft />
      </button>
      <span>Nova Venda PDV</span>
      <button aria-label="Ver carrinho" onClick={cart}>
        <ShoppingCart />
        <i>{count}</i>
      </button>
    </>
  );
}
