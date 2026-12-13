import React, { useState, useEffect } from 'react';
import { cashAdmin, type CashRules } from '../../../repositories/pdvCashAdminRepository';
import { formatBRL, parseBRL } from '../../../pdv/pdvErrors';
import { Failure, Loading } from './cashUi';
const flags = [
  [
    'pdv_blind_close',
    'Fechamento cego',
    'Oculta os valores esperados para que a contagem seja independente.',
  ],
  [
    'pdv_show_difference',
    'Mostrar ao operador que houve diferença',
    'No fechamento cego, avisa se a conta não bateu sem revelar o valor.',
  ],
] as const;
const limits = [
  ['pdv_withdrawal_limit', 'Sangria acima de', 'Retiradas maiores precisam da autorização de um gerente.'],
  [
    'pdv_close_diff_limit',
    'Diferença acima de',
    'Exige autorização se faltar ou sobrar mais que este valor em dinheiro.',
  ],
] as const;
export function CashRulesPanel({ tenant }: { tenant: string }) {
  const [rules, set] = useState<CashRules>(),
    [error, fail] = useState<unknown>(),
    [busy, saving] = useState(false),
    [saved, success] = useState(false);
  const [inputs, type] = useState<Record<string, string>>({});
  function fill(r: CashRules) {
    set(r);
    type(Object.fromEntries(limits.map(([k]) => [k, formatBRL(r[k])])));
  }
  useEffect(() => {
    cashAdmin.settings(tenant).then(fill, fail);
  }, [tenant]);
  if (!rules) return error ? <Failure error={error} /> : <Loading />;
  const invalid = (key: string) => {
    const n = parseBRL(inputs[key]);
    return n === null || n > 100000;
  };
  async function save() {
    const pdv_close_diff_limit = parseBRL(inputs.pdv_close_diff_limit),
      pdv_withdrawal_limit = parseBRL(inputs.pdv_withdrawal_limit);
    if (
      !rules ||
      pdv_close_diff_limit === null ||
      pdv_withdrawal_limit === null ||
      limits.some(([k]) => invalid(k))
    )
      return;
    saving(true);
    success(false);
    fail(undefined);
    try {
      fill(
        await cashAdmin.save(tenant, {
          ...rules,
          pdv_close_diff_limit,
          pdv_withdrawal_limit,
        }),
      );
      success(true);
    } catch (e) {
      fail(e);
    } finally {
      saving(false);
    }
  }
  return (
    <div className="ca-rules">
      <h3>Regras do caixa</h3>
      {flags.map(([k, title, info]) => (
        <div className="ca-row" key={k}>
          <div>
            <strong>{title}</strong>
            <small>{info}</small>
          </div>
          <button
            role="switch"
            aria-label={title}
            aria-checked={rules[k]}
            disabled={busy}
            onClick={() => {
              success(false);
              set({ ...rules, [k]: !rules[k] });
            }}
          />
        </div>
      ))}
      <div className="ca-grid">
        {limits.map(([k, title, info]) => (
          <label key={k}>
            {title}
            <input
              aria-label={title}
              inputMode="numeric"
              disabled={busy}
              value={inputs[k]}
              aria-invalid={invalid(k)}
              onChange={(e) => {
                const digits = e.target.value.replace(/\D/g, '').replace(/^0+/, '') || '0';
                type({
                  ...inputs,
                  [k]: e.target.value === '' ? '' : formatBRL(Number(digits.slice(0, 10)) / 100),
                });
                success(false);
              }}
            />
            {invalid(k) ? (
              <small role="alert">Informe de R$ 0,00 a R$ 100.000,00.</small>
            ) : (
              <small>{info}</small>
            )}
          </label>
        ))}
      </div>
      <div className="ca-actions">
        <button className="primary" onClick={save} disabled={busy || limits.some(([k]) => invalid(k))}>
          {busy ? 'Salvando…' : 'Salvar regras'}
        </button>
        {saved && <span role="status">Regras salvas.</span>}
        {!!error && <Failure error={error} />}
      </div>
    </div>
  );
}
