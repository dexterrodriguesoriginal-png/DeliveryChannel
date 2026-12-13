import React, { useEffect, useState } from 'react';
import {
  Wallet,
  Radio,
  History,
  SlidersHorizontal,
  ShieldCheck,
  ArrowDownLeft,
  ArrowUpRight,
} from 'lucide-react';
import { cashAdmin, type CashCard, type CashAccess } from '../../../repositories/pdvCashAdminRepository';
import { formatBRL as brl, toPdvError } from '../../../pdv/pdvErrors';

export const zone = 'America/Sao_Paulo';
export const time = (iso: string, date = false) =>
  new Date(iso).toLocaleString('pt-BR', {
    timeZone: zone,
    ...(date ? ({ day: '2-digit', month: '2-digit', year: 'numeric' } as const) : {}),
    hour: '2-digit',
    minute: '2-digit',
  });
export const labels: Record<string, string> = {
  CASH: 'Dinheiro',
  PIX: 'Pix',
  CREDIT: 'Crédito',
  DEBIT: 'Débito',
  OTHER: 'Outros',
  VOUCHER: 'Vale',
};
export const Loading = () => <div className="ca-loading" role="status" aria-label="Carregando caixas" />;
export const Failure = ({ error }: { error: unknown }) => <p role="alert">{toPdvError(error).message}</p>;
function duration(start: string) {
  const mins = Math.max(0, Math.floor((Date.now() - Date.parse(start)) / 60000));
  return (mins >= 60 ? Math.floor(mins / 60) + ' h ' : '') + (mins % 60) + ' min';
}
function Register({ s }: { s: CashCard }) {
  const name = s.operator_name || 'Operador';
  return (
    <article className="ca-card">
      <div className="ca-row">
        <strong>
          {s.register.name} · Nº {s.register.number}
        </strong>
        <small className="ca-chip">
          <ShieldCheck size={15} />
          {s.approvals} {s.approvals === 1 ? 'aprovação' : 'aprovações'}
        </small>
      </div>
      <div className="ca-person">
        <b>
          {name
            .split(/\s+/)
            .slice(0, 2)
            .map((w) => w[0])
            .join('')
            .toUpperCase()}
        </b>
        <div>
          <strong>{name}</strong>
          <small>
            Aberto há {duration(s.opened_at)} · desde {time(s.opened_at)}
          </small>
        </div>
      </div>
      <div className="ca-balance">
        <small>Dinheiro esperado</small>
        <strong>{brl(s.expected.CASH)}</strong>
        <small>Fundo de troco de {brl(s.opening_float)}</small>
      </div>
      <div className="ca-row">
        <span>
          {s.sale_count} {s.sale_count === 1 ? 'venda' : 'vendas'}
        </span>
        <strong>{brl(s.total)}</strong>
      </div>
      <div className="ca-tags">
        {Object.entries(s.methods ?? {}).map(([k, v]) => (
          <small key={k}>
            {labels[k]} {brl(v)}
          </small>
        ))}
      </div>
      <div className="ca-row">
        <span>
          <ArrowUpRight size={16} /> Sangrias
        </span>
        {brl(s.withdrawal)}
      </div>
      <div className="ca-row">
        <span>
          <ArrowDownLeft size={16} /> Suprimentos
        </span>
        {brl(s.supply)}
      </div>
      <footer>
        {s.last_sale
          ? 'Última venda Nº ' +
            s.last_sale.number +
            ' · ' +
            time(s.last_sale.at_time) +
            ' · ' +
            brl(s.last_sale.amount)
          : 'Aguardando a primeira venda'}
      </footer>
    </article>
  );
}
function Live({ tenant }: { tenant: string }) {
  const [cards, set] = useState<CashCard[]>(),
    [online, connect] = useState(false),
    [error, fail] = useState<unknown>();
  useEffect(() => {
    let seq = 0;
    const load = async () => {
      const id = ++seq;
      try {
        const data = await cashAdmin.live(tenant);
        if (seq === id) {
          set(data);
          fail(null);
        }
      } catch (e) {
        if (seq === id) {
          fail(e);
          set(undefined);
        }
      }
    };
    void load();
    const stop = cashAdmin.watch(tenant, load, connect);
    return () => {
      seq++;
      stop();
    };
  }, [tenant]);
  return (
    <>
      <div className="ca-row">
        <h3>Caixas ao vivo</h3>
        <span className={'ca-chip ' + (online && !error ? 'good' : 'pending')}>
          <Radio size={16} />
          {online && !error ? 'Ao vivo' : 'Reconectando'}
        </span>
      </div>
      {error ? (
        <Failure error={error} />
      ) : !cards ? (
        <Loading />
      ) : cards.length ? (
        <div className="ca-grid">
          {cards.map((s) => (
            <Register key={s.id} s={s} />
          ))}
        </div>
      ) : (
        <div className="ca-empty">
          <Wallet />
          <h3>Nenhum caixa aberto agora</h3>
          <p>Quando alguém abrir um turno, você verá as vendas aqui.</p>
        </div>
      )}
    </>
  );
}
export function CashAdmin({ tenant }: { tenant: string }) {
  const [access, set] = useState<CashAccess>(),
    [tab, select] = useState(0),
    [error, fail] = useState<unknown>();
  useEffect(() => {
    let active = true;
    cashAdmin.access(tenant).then(
      (a) => {
        if (active) set(a);
      },
      (e) => {
        if (active) fail(e);
      },
    );
    return () => {
      active = false;
    };
  }, [tenant]);
  if (error) return <Failure error={error} />;
  if (!access) return <Loading />;
  if (!access.view) return null;
  const tabs = [
    ['Ao vivo', Radio],
    ['Histórico', History],
    ['Regras do caixa', SlidersHorizontal],
  ] as const;
  return (
    <section className="ca" aria-label="Caixas">
      <nav aria-label="Gestão de caixas">
        {tabs.map(([name, Icon], i) =>
          i === 2 && !access.reconcile ? null : (
            <button type="button" key={name} aria-pressed={tab === i} onClick={() => select(i)}>
              <Icon size={18} />
              {name}
            </button>
          ),
        )}
      </nav>
      {tab === 0 && <Live tenant={tenant} />}
    </section>
  );
}
