import React, { useState, useRef, useEffect } from 'react';
import { Download, Printer } from 'lucide-react';
import {
  channels,
  dateTime,
  fetchSales,
  paymentNames,
  type Query,
  type SalesReport,
  type Sale,
} from '../../repositories/salesReport';
import './print.css';

export function quote(value: string) {
  const safe = /^\s*[=+@-]/.test(value) ? "'" + value : value;
  return '"' + safe.replaceAll('"', '""') + '"';
}
export function csv(rows: Sale[]) {
  return (
    '\uFEFFPedido;Data e hora (São Paulo);Canal;Operador;Forma de pagamento;Total (R$)\r\n' +
    rows
      .map((s) =>
        [
          s.order_number,
          quote(dateTime(s.created_at)),
          quote(channels[s.channel]),
          quote(s.operator || ''),
          quote(paymentNames(s)),
          s.total_amount.toFixed(2).replace('.', ','),
        ].join(';'),
      )
      .join('\r\n')
  );
}
export function Export({
  tenant,
  query,
  data,
}: {
  tenant: string;
  query: Query;
  data: SalesReport;
}) {
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);
  const current = useRef<Query | null>(query);
  useEffect(() => {
    current.current = query;
    return () => {
      current.current = null;
    };
  }, [query]);
  async function download() {
    setBusy(true);
    setFailed(false);
    try {
      const rows = [...data.detail];
      for (let page = 2; rows.length < data.kpis.orders; page++) {
        const next = await fetchSales(tenant, query, page);
        if (current.current !== query) return;
        if (
          !next.detail.length ||
          next.kpis.orders !== data.kpis.orders ||
          next.kpis.revenue !== data.kpis.revenue
        )
          throw new Error('Dados alterados');
        rows.push(...next.detail);
      }
      const a = document.createElement('a');
      a.href = URL.createObjectURL(
        new Blob([csv(rows)], { type: 'text/csv;charset=utf-8' }),
      );
      a.download = 'vendas-' + query.from.slice(0, 10) + '.csv';
      a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 1000);
    } catch {
      setFailed(true);
    } finally {
      setBusy(false);
    }
  }
  return (
    <div className="flex flex-wrap items-center gap-2 text-sm print:hidden">
      <button
        disabled={busy}
        onClick={download}
        className="flex min-h-11 items-center gap-2 rounded-xl border px-3"
      >
        <Download size={16} />
        {busy ? 'Preparando…' : 'Exportar CSV'}
      </button>
      <button
        onClick={() => window.print()}
        className="flex min-h-11 items-center gap-2 rounded-xl border px-3"
      >
        <Printer size={16} />
        Imprimir / Salvar como PDF
      </button>
      {failed && (
        <p role="alert">
          Falha na exportação. Atualize os dados e tente novamente.
        </p>
      )}
    </div>
  );
}
