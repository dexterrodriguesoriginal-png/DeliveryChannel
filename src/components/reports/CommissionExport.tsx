import React, { useState, useRef, useEffect } from 'react';
import { quote } from './Export';
import { channels, dateTime, type Query } from '../../repositories/salesReport';
import {
  fetchCommission,
  fetchDetail,
  type Entry,
  type Member,
} from '../../repositories/commission';
const amount = (n: number) => n.toFixed(2).replace('.', ',');
export function commissionCsv(rows: Member[]) {
  return (
    '\uFEFFFuncionário;Função;Regra;Pedidos;Base;Comissão bruta;Devoluções;Comissão líquida;% efetivo\r\n' +
    rows
      .map((r) =>
        [
          quote(r.name),
          quote(r.role ?? ''),
          quote(r.rule_label),
          r.orders,
          ...[
            r.base,
            r.gross_commission,
            r.returns_commission,
            r.commission,
            r.effective_percent,
          ].map(amount),
        ].join(';'),
      )
      .join('\r\n')
  );
}
export function detailCsv(rows: Entry[]) {
  return (
    '\uFEFFPedido;Data e hora (São Paulo);Canal;Tipo;Base;Percentual;Comissão\r\n' +
    rows
      .map((r) =>
        [
          r.order_number,
          quote(dateTime(r.created_at)),
          quote(channels[r.channel]),
          r.type === 'SALE' ? 'Venda' : 'Devolução',
          ...[r.base, r.percent, r.commission].map(amount),
        ].join(';'),
      )
      .join('\r\n')
  );
}
export function CommissionExport({
  tenant,
  query,
  count,
  staff,
}: {
  tenant: string;
  query: Query;
  count: number;
  staff?: string;
}) {
  const [progress, show] = useState<number>();
  const [error, fail] = useState(false);
  const active = useRef(true);
  useEffect(() => {
    active.current = true;
    return () => {
      active.current = false;
    };
  }, []);
  async function collect<T>(
    read: (page: number) => Promise<{ rows: T[]; count: number }>,
  ) {
    const rows: T[] = [];
    for (let page = 1; rows.length < count; page++) {
      const batch = await read(page);
      if (!active.current || batch.count !== count || !batch.rows.length)
        throw Error('Dados alterados');
      rows.push(...batch.rows);
      show(rows.length);
    }
    if (rows.length !== count) throw Error('Dados alterados');
    return rows;
  }
  async function download() {
    show(0);
    fail(false);
    try {
      let csv: string;
      if (staff)
        csv = detailCsv(
          await collect((page) => fetchDetail(tenant, query, staff, page)),
        );
      else {
        const rows = await collect(async (page) => {
          const data = await fetchCommission(tenant, query, page);
          return { rows: data.by_staff, count: data.kpis.staff_count };
        });
        if (new Set(rows.map((r) => r.user_id)).size !== count)
          throw Error('Dados alterados');
        csv = commissionCsv(rows);
      }
      if (!active.current) return;
      const a = document.createElement('a');
      a.href = URL.createObjectURL(
        new Blob([csv], { type: 'text/csv;charset=utf-8' }),
      );
      a.download =
        (staff ? 'lancamentos-' : 'comissao-') +
        query.from.slice(0, 10) +
        '.csv';
      a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 1000);
    } catch {
      fail(true);
    } finally {
      show(undefined);
    }
  }
  return (
    <div className="flex flex-wrap gap-2 text-sm print:hidden">
      <button
        className="min-h-11 rounded-xl border px-3"
        disabled={!count || progress != null}
        onClick={download}
      >
        {progress == null
          ? 'Exportar CSV'
          : 'Preparando ' + progress + ' / ' + count}
      </button>
      {!staff && (
        <button
          className="min-h-11 rounded-xl border px-3"
          onClick={() => window.print()}
        >
          Imprimir / Salvar como PDF
        </button>
      )}
      {error && (
        <p role="alert">
          Falha na exportação. Atualize os dados e tente novamente.
        </p>
      )}
    </div>
  );
}
