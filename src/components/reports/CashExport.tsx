import React, { useState, useEffect, useRef } from 'react';
import { quote } from './Export';
import {
  fetchCash,
  statuses,
  sumAmounts,
  type Session,
  type CashReport,
} from '../../repositories/cashReport';
import { dateTime, type Query } from '../../repositories/salesReport';
export function cashCsv(rows: Session[]) {
  const amount = (n: number | null) =>
    n == null ? '' : n.toFixed(2).replace('.', ',');
  return (
    '\uFEFFCaixa;Operador;Abertura (São Paulo);Fechamento (São Paulo);Situação;Fundo;Vendas;Suprimentos;Sangrias;Devoluções;Esperado;Contado;Diferença\r\n' +
    rows
      .map((s) =>
        [
          quote(s.register),
          quote(s.operator_name),
          quote(dateTime(s.opened_at)),
          s.closed_at ? quote(dateTime(s.closed_at)) : '',
          statuses[s.status],
          ...[
            s.opening_float,
            s.total,
            s.supply,
            s.withdrawal,
            s.return_total,
            sumAmounts(s.expected),
            sumAmounts(s.counted),
            sumAmounts(s.difference),
          ].map(amount),
        ].join(';'),
      )
      .join('\r\n')
  );
}
export function CashExport({
  tenant,
  query,
  data,
  page,
}: {
  tenant: string;
  query: Query;
  data: CashReport;
  page: number;
}) {
  const [progress, show] = useState<number>();
  const [failed, fail] = useState(false);
  const active = useRef(true);
  useEffect(() => {
    active.current = true;
    return () => {
      active.current = false;
    };
  }, []);
  async function download() {
    show(0);
    fail(false);
    try {
      const rows: Session[] = [];
      const pages = Math.ceil(data.count / 50);
      for (let start = 1; start <= pages; start += 3) {
        const batch = await Promise.all(
          Array.from({ length: Math.min(3, pages - start + 1) }, (_, i) =>
            start + i === page ? data : fetchCash(tenant, query, start + i),
          ),
        );
        if (!active.current) return;
        for (const result of batch) {
          if (
            result.count !== data.count ||
            result.kpis.balance !== data.kpis.balance
          )
            throw Error('Dados alterados');
          rows.push(...result.sessions);
        }
        show(rows.length);
      }
      if (
        rows.length !== data.count ||
        new Set(rows.map((s) => s.id)).size !== data.count
      )
        throw Error('Sessões alteradas');
      const a = document.createElement('a');
      a.href = URL.createObjectURL(
        new Blob([cashCsv(rows)], { type: 'text/csv;charset=utf-8' }),
      );
      a.download = 'caixa-' + query.from.slice(0, 10) + '.csv';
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
        disabled={progress != null || !data.count}
        onClick={download}
      >
        {progress == null
          ? 'Exportar CSV'
          : `Preparando ${progress} / ${data.count}`}
      </button>
      <button
        className="min-h-11 rounded-xl border px-3"
        onClick={() => window.print()}
      >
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
