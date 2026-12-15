import React, { useState, useEffect, useRef } from 'react';
import { quote } from './Export';
import {
  fetchBook,
  fetchStock,
  situations,
  type Balance,
  type Movement,
} from '../../repositories/stockReport';
import { dateTime, type Query } from '../../repositories/salesReport';
const amount = (n: number | null) =>
  n == null ? '' : n.toFixed(2).replace('.', ',');
const number = (n: number) =>
  n.toLocaleString('pt-BR', { useGrouping: false, maximumFractionDigits: 3 });
export const stockCsv = (rows: Balance[]) =>
  '\uFEFFProduto;SKU;Categoria;Local;Unidade;Físico;Reservado;Bloqueado;Disponível;Mínimo;Situação;Custo unitário atual;Valor em estoque;Saída por venda;Cobertura em dias\r\n' +
  rows
    .map((r) =>
      [
        quote(r.name),
        quote(r.sku ?? ''),
        quote(r.category ?? ''),
        quote(r.location),
        quote(r.unit),
        ...[r.physical, r.reserved, r.blocked, r.available, r.min_stock].map(
          number,
        ),
        quote(situations[r.status]),
        amount(r.cost_price),
        amount(r.value),
        number(r.sold_qty),
        amount(r.coverage_days),
      ].join(';'),
    )
    .join('\r\n');
export const bookCsv = (rows: Movement[]) =>
  '\uFEFFData e hora (São Paulo);Tipo;Grupo;Unidade;Quantidade;Anterior;Novo;Local;Lote;Responsável;Pedido;Motivo\r\n' +
  rows
    .map((r) =>
      [
        quote(dateTime(r.created_at)),
        quote(r.type),
        quote(r.label),
        quote(r.unit),
        number(r.quantity),
        number(r.previous_stock),
        number(r.new_stock),
        quote(r.location ?? ''),
        quote(r.lot_code ?? ''),
        quote(r.created_by_name),
        r.order_number ?? '',
        quote(r.reason),
      ].join(';'),
    )
    .join('\r\n');
export function StockExport({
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
        csv = bookCsv(
          await collect((page) => fetchBook(tenant, query, product, page)),
        );
      else {
        const rows = await collect(async (page) => {
          const data = await fetchStock(tenant, query, page);
          return { rows: data.products, count: data.count };
        });
        if (new Set(rows.map((r) => r.id + r.location_id)).size !== count)
          throw Error('Dados alterados');
        csv = stockCsv(rows);
      }
      if (!active.current) return;
      const a = document.createElement('a');
      a.href = URL.createObjectURL(
        new Blob([csv], { type: 'text/csv;charset=utf-8' }),
      );
      a.download =
        (product ? 'lancamentos-' : 'estoque-') +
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
