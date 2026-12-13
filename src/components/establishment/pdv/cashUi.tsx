import React from 'react';
import { toPdvError } from '../../../pdv/pdvErrors';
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
