import { Receive } from './Receive';
import React, { useEffect, useRef, useState } from 'react';
import { listBills, modes, type Bill, type Mode } from './api';
import { money } from '../payment/payment';
import { newSaleKey } from '../sale/saleInput';
import './modes.css';

const keys = Object.keys(modes) as Mode[];
const empty = {
  TABLE: 'Nenhuma mesa aberta',
  TAB: 'Nenhuma comanda aberta',
  ORDER: 'Nenhum pedido para receber',
  DELIVERY: 'Nenhuma entrega para receber',
};
const states: Record<string, string> = {
  OPEN: 'Aberta',
  BILL_REQUESTED: 'Conta pedida',
  WAITER_AUTHORIZED: 'Garçom autorizado',
  AWAITING_PAYMENT: 'Aguardando pagamento',
  PENDING: 'Pendente',
  CONFIRMED: 'Confirmado',
  WAITING_FOR_DRIVER: 'Aguardando entregador',
  PREPARING: 'Em preparo',
  READY: 'Pronto',
  OUT_FOR_DELIVERY: 'Em entrega',
  DELIVERED: 'Entregue',
};
const agreed: Record<string, string> = {
  CASH: 'Dinheiro',
  CREDIT_CARD: 'Crédito',
  DEBIT_CARD: 'Débito',
  MEAL_VOUCHER: 'Vale-refeição',
  OTHER: 'Outro',
  PIX: 'Pix',
};
const title = (b: Bill) =>
  b.guests === null
    ? b.label
    : (b.channel === 'INDIVIDUAL'
        ? 'Comanda ' + (b.card_number ?? '—') + ' · '
        : '') +
      'Mesa ' +
      b.label;
const badge = (b: Bill) =>
  b.pending
    ? b.guests === null
      ? 'Aguardando Pix online'
      : 'Pix pendente'
    : b.paid_pix
      ? 'Pix confirmado'
      : (states[b.status] ?? b.status);
type Props = {
  token: string;
  online: boolean;
  cash: () => void;
  paused: boolean;
  onActive?: (open: boolean) => void;
};
export function Modes({ token, online, cash, paused, onActive }: Props) {
  const [mode, setMode] = useState<Mode>();
  const [query, search] = useState('');
  const [data, setData] = useState<Partial<Record<Mode, Bill[]>>>({});
  const [failed, fail] = useState<Partial<Record<Mode, boolean>>>({});
  const [version, reload] = useState(0);
  const [selected, select] = useState<Bill>();
  const dialog = useRef<HTMLDialogElement>(null);
  const [key, setKey] = useState('');
  const [pay, paying] = useState(false);
  useEffect(() => {
    if (!mode) return;
    const node = dialog.current!;
    node.showModal();
    onActive?.(true);
    return () => {
      node.close();
      onActive?.(false);
    };
  }, [!!mode, onActive]);
  useEffect(() => {
    if (!online || paused || selected) return;
    let live = true;
    let timer: ReturnType<typeof setTimeout>;
    async function refresh() {
      await Promise.all(
        keys.map(async (k) => {
          try {
            const rows = await listBills(token, k);
            if (live) {
              setData((old) => ({ ...old, [k]: rows }));
              fail((old) => ({ ...old, [k]: false }));
            }
          } catch {
            if (live) fail((old) => ({ ...old, [k]: true }));
          }
        }),
      );
      if (live) timer = setTimeout(refresh, 15000);
    }
    void refresh();
    return () => {
      live = false;
      clearTimeout(timer);
    };
  }, [token, online, paused, version, selected]);
  const [matches, filter] = useState<Bill[]>();
  const [searchError, setSearchError] = useState(false);
  useEffect(() => {
    filter(undefined);
    setSearchError(false);
    if (!mode || !query.trim() || !online || selected) return;
    let live = true;
    const timer = setTimeout(() => {
      void listBills(token, mode, query)
        .then((rows) => {
          if (live) filter(rows);
        })
        .catch(() => {
          if (live) setSearchError(true);
        });
    }, 350);
    return () => {
      live = false;
      clearTimeout(timer);
    };
  }, [mode, query, token, online, selected, version, data[mode ?? 'TABLE']]);
  function go(next?: Mode) {
    paying(false);
    search('');
    select(undefined);
    setMode(next);
  }
  const rows = mode && (query.trim() ? matches : data[mode]);
  const bar = (
    <nav className="mode-bar" aria-label="Modos do PDV">
      <button aria-pressed={!mode} onClick={() => go()}>
        Venda
      </button>
      {keys.map((k) => (
        <button key={k} aria-pressed={mode === k} onClick={() => go(k)}>
          {modes[k]}{' '}
          <span>
            {failed[k]
              ? '—'
              : data[k]?.length === 100
                ? '100+'
                : (data[k]?.length ?? '…')}
          </span>
        </button>
      ))}
      <button
        disabled={!online}
        onClick={() => {
          go();
          cash();
        }}
      >
        Caixa <kbd>F1</kbd>
      </button>
    </nav>
  );
  return (
    <>
      {!mode && bar}
      {mode && (
        <dialog
          ref={dialog}
          className="mode-page"
          aria-label={modes[mode]}
          onCancel={(e) => {
            e.preventDefault();
            if (e.target === e.currentTarget) selected ? go(mode) : go();
          }}
          onKeyDown={(e) => {
            if ((e.target as Element).closest('.pdv-pay')) return;
            if (e.key === 'F1') {
              e.preventDefault();
              if (online) {
                go();
                cash();
              }
              return;
            }
            if (selected) return;
            const cards = Array.from(
              e.currentTarget.querySelectorAll<HTMLButtonElement>('.bill-card'),
            );
            if (!cards.length) return;
            const index = cards.indexOf(
              document.activeElement as HTMLButtonElement,
            );
            if (e.key === 'Enter' && e.target instanceof HTMLInputElement) {
              e.preventDefault();
              cards[0].click();
            }
            if (
              e.key.startsWith('Arrow') &&
              !(
                e.target instanceof HTMLInputElement &&
                ['ArrowLeft', 'ArrowRight'].includes(e.key)
              )
            ) {
              e.preventDefault();
              const columns = cards.filter(
                (c) => c.offsetTop === cards[0].offsetTop,
              ).length;
              const step = (
                {
                  ArrowDown: columns,
                  ArrowUp: -columns,
                  ArrowLeft: -1,
                  ArrowRight: 1,
                } as Record<string, number>
              )[e.key];
              cards[
                index < 0
                  ? 0
                  : Math.max(0, Math.min(cards.length - 1, index + step))
              ].focus();
            }
          }}
        >
          {bar}
          {pay && selected ? (
            <Receive
              bill={selected}
              token={token}
              online={online}
              clientKey={key}
              back={() => paying(false)}
              finish={() => {
                setData({});
                go(mode);
              }}
            />
          ) : !online ? (
            <p role="alert">Sem conexão — vendas pausadas</p>
          ) : selected ? (
            <article className="bill-detail">
              <button onClick={() => select(undefined)}>← Voltar · Esc</button>
              <h2>{title(selected)}</h2>
              <strong>{badge(selected)}</strong>
              {selected.items.map((item, i) => (
                <React.Fragment key={i}>
                  {item.round &&
                    item.round !== selected.items[i - 1]?.round && (
                      <h3>Rodada {item.round}</h3>
                    )}
                  <p>
                    {item.quantity.toLocaleString('pt-BR')} × {item.name}
                    <b>{money(item.amount)}</b>
                  </p>
                </React.Fragment>
              ))}
              <p>
                Subtotal <b>{money(selected.subtotal)}</b>
              </p>
              {selected.guests !== null ? (
                <p>
                  Taxa de serviço <b>{money(selected.fee)}</b>
                </p>
              ) : (
                selected.total !== selected.subtotal && (
                  <p>
                    Entrega e ajustes{' '}
                    <b>{money(selected.total - selected.subtotal)}</b>
                  </p>
                )
              )}
              <button
                className="bill-confirm"
                disabled={selected.pending || selected.total <= 0}
                onClick={() => paying(true)}
              >
                Receber {money(selected.total)}
              </button>
            </article>
          ) : (
            <>
              <input
                autoFocus
                aria-label="Buscar por número ou nome"
                placeholder="Buscar por número ou nome"
                value={query}
                onChange={(e) => search(e.target.value)}
              />
              {failed[mode] || searchError ? (
                <p role="alert">
                  Não foi possível atualizar.{' '}
                  <button onClick={() => reload((v) => v + 1)}>
                    Tentar de novo
                  </button>
                </p>
              ) : !rows ? (
                <div className="bill-grid" aria-label="Carregando">
                  {[1, 2, 3].map((i) => (
                    <div key={i} className="bill-card animate-pulse" />
                  ))}
                </div>
              ) : !rows.length ? (
                <p role="status">{query ? 'Nenhum resultado' : empty[mode]}</p>
              ) : (
                <div className="bill-grid">
                  {rows.map((b) => (
                    <button
                      key={b.id}
                      className="bill-card"
                      onClick={() => {
                        setKey(newSaleKey());
                        select(b);
                      }}
                    >
                      <span data-wait={b.pending}>{badge(b)}</span>
                      <strong>{title(b)}</strong>
                      <small>
                        {b.guests !== null
                          ? b.guests + (b.guests === 1 ? ' pessoa' : ' pessoas')
                          : (mode === 'DELIVERY' ? 'Entrega' : 'Retirada') +
                            ' · ' +
                            (agreed[b.agreed ?? ''] ?? 'A combinar')}{' '}
                        ·{' '}
                        {Math.max(
                          0,
                          Math.floor(
                            (Date.now() - Date.parse(b.opened_at)) / 60000,
                          ),
                        )}{' '}
                        min
                      </small>
                      {b.short_name && (
                        <small>
                          {b.guests !== null ? 'Garçom · ' : ''}
                          {b.short_name}
                        </small>
                      )}
                      <b>{money(b.total)}</b>
                    </button>
                  ))}
                </div>
              )}
            </>
          )}
        </dialog>
      )}
    </>
  );
}
