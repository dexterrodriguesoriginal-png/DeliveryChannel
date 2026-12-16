import { ScalePanel } from './ScalePanel';
import './cashAdmin.css';
import { CashRulesPanel } from './CashRulesPanel';
import { time, labels, Loading, Failure } from './cashUi';
import { CashHistory } from './CashHistory';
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
      <div className="ca-row"><span>Devoluções ({s.return_count ?? 0})</span><strong>{brl(s.return_total ?? 0)}</strong></div>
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
            <button id={i === 2 ? "pdv-rules" : undefined} type="button" key={name} aria-pressed={tab === i} onClick={() => select(i)}>
              <Icon size={18} />
              {name}
            </button>
          ),
        )}
      </nav>
      {tab === 0 && <Live tenant={tenant} />}
      {tab === 1 && <CashHistory tenant={tenant} can={access.reconcile} />}
      {tab === 2 && access.reconcile && <CashRulesPanel tenant={tenant} />}
      {tab === 2 && access.reconcile && <ScalePanel key={tenant} tenant={tenant} />}
    </section>
  );
}
