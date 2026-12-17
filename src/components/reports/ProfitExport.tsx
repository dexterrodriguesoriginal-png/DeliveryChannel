import React, { useState, useEffect, useRef } from 'react';
import { quote } from './Export';
import {
  fetchProfit,
  fetchProfitDetail,
  origins,
  type ProfitRow,
  type ProfitLine,
} from '../../repositories/profitability';
import { dateTime, channels, type Query } from '../../repositories/salesReport';
const number = (n: number | null, digits = 2) =>
  n == null ? '' : n.toFixed(digits).replace('.', ',');
export const profitCsv = (rows: ProfitRow[]) =>
  '\uFEFFNome;Quantidade;Receita líquida;Custo;Lucro;Margem %;Cobertura %;Origem predominante\r\n' +
  rows
    .map((r) =>
      [
        quote(r.name),
        number(r.quantity, 3),
        number(r.revenue),
        number(r.cost),
        number(r.profit),
        number(r.margin_percent, 1),
        number(r.cost_coverage_percent, 1),
        quote(origins[r.origin]),
      ].join(';'),
    )
    .join('\r\n');
export const lineCsv = (rows: ProfitLine[]) =>
  '\uFEFFPedido;Data e hora (São Paulo);Canal;Movimento;Quantidade;Receita líquida;Custo unitário;Origem;Custo;Lucro;Margem %\r\n' +
  rows
    .map((r) =>
      [
        r.order_number,
        quote(dateTime(r.created_at)),
        quote(channels[r.channel]),
        r.restocked == null
          ? 'Venda'
          : r.restocked
            ? 'Devolução com reposição'
            : 'Devolução com avaria',
        number(r.quantity, 3),
        number(r.revenue),
        number(r.unit_cost, 4),
        quote(r.origin_label),
        number(r.cost),
        number(r.profit),
        number(r.margin_percent, 1),
      ].join(';'),
    )
    .join('\r\n');
export function ProfitExport({
  tenant,
  query,
  count,
  product,
}: {
  tenant: string;
  query: Query;
  count: number;
  product?: string;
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
      if (product)
        csv = lineCsv(
          await collect((page) =>
            fetchProfitDetail(tenant, query, product, page),
          ),
        );
      else
        csv = profitCsv(
          await collect((page) => fetchProfit(tenant, query, page)),
        );
      if (!active.current) return;
      const a = document.createElement('a');
      a.href = URL.createObjectURL(
        new Blob([csv], { type: 'text/csv;charset=utf-8' }),
      );
      a.download =
        (product ? 'rentabilidade-produto-' : 'rentabilidade-') +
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
      {!product && (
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
