import { useEffect, useState } from 'react';
import { scaleApi } from '../../../repositories/pdvScaleRepository';
import { formatBRL } from '../../../pdv/pdvErrors';
import { displayQty } from '../../../pdv/sale/quantity';
import { scaleItem } from '../../../pdv/sale/scaleItem';
import { parseScaleLabel, validLayout, type ScaleFormat } from '../../../pdv/sale/scaleLabel';

async function testLabel(tenant: string, code: string, format: ScaleFormat) {
  const label = parseScaleLabel(code, { ...format, enabled: true });
  if (!label) return 'Confira os 13 dígitos e o prefixo da etiqueta.';
  const products = await scaleApi.products(tenant, label.plu);
  const { product, qty, subtotal } = scaleItem(label, products);
  return [
    `PLU ${label.plu} · ${product.name}`,
    label.cents ? `Etiqueta ${formatBRL(label.cents / 100)}` : null,
    `${displayQty(qty, true)} kg × ${formatBRL(product.priceCents / 100)}/kg = ${formatBRL(subtotal / 100)}`,
  ]
    .filter(Boolean)
    .join(' · ');
}

export function ScalePanel({ tenant }: { tenant: string }) {
  const [format, set] = useState<ScaleFormat>();
  const [code, scan] = useState('');
  const [result, show] = useState('');
  const [status, notify] = useState('');
  const [busy, saving] = useState(false);
  useEffect(() => {
    let live = true;
    scaleApi.get(tenant).then(
      (f) => {
        if (live) set(f);
      },
      () => {
        if (live) notify('Não foi possível carregar o formato.');
      },
    );
    return () => {
      live = false;
    };
  }, [tenant]);
  useEffect(() => {
    let live = true;
    show('');
    if (!format || !validLayout(format) || !code.trim()) return;
    testLabel(tenant, code.trim(), format).then(
      (text) => {
        if (live) show(text);
      },
      (e) => {
        if (live) show(e.message);
      },
    );
    return () => {
      live = false;
    };
  }, [tenant, format, code]);
  if (!format) return <p role="status">{status || 'Carregando formato…'}</p>;
  const f = format;
  function change(patch: Partial<ScaleFormat>) {
    notify('');
    set({ ...f, ...patch });
  }
  async function save() {
    saving(true);
    try {
      set(await scaleApi.save(tenant, f));
      notify('Formato salvo. Reabra a tela de venda para atualizar.');
    } catch {
      notify('Não foi possível salvar. Confira o formato e tente novamente.');
    } finally {
      saving(false);
    }
  }
  const fields = [
    ['prefix', 'Prefixo', ['2', ...Array.from({ length: 10 }, (_, i) => String(20 + i))]],
    ['pluDigits', 'Dígitos do PLU', [4, 5, 6]],
    ['valueKind', 'Valor', ['WEIGHT', 'PRICE']],
    ['valueDigits', 'Dígitos do valor', [5, 6, 7]],
  ] as const;
  const valid = validLayout(f);
  return (
    <section className="ca-rules ca-scale">
      <div className="ca-row">
        <div>
          <h3>Balança e etiquetas</h3>
          <small>Interpretar etiquetas EAN-13 nesta loja</small>
        </div>
        <button
          role="switch"
          aria-label="Ler etiquetas"
          aria-checked={f.enabled}
          disabled={busy}
          onClick={() => change({ enabled: !f.enabled })}
        />
      </div>
      <div className="scale-pattern">
        <b>{f.prefix}</b> <b>{'C'.repeat(f.pluDigits)}</b> <b>{'V'.repeat(f.valueDigits)}</b> <b>D</b>
      </div>
      <small>Prefixo · Código do produto · Valor · Dígito verificador</small>
      <div className="scale-fields">
        {fields.map(([key, title, options]) => (
          <label key={key}>
            {title}
            <select
              disabled={busy}
              value={f[key]}
              onChange={(e) => change({ [key]: options[e.target.selectedIndex] })}
            >
              {options.map((n) => (
                <option key={n} value={n}>
                  {n === 'WEIGHT' ? 'Peso (g)' : n === 'PRICE' ? 'Preço (centavos)' : n}
                </option>
              ))}
            </select>
          </label>
        ))}
      </div>
      {!valid && <p role="alert">O formato deve somar 13 dígitos, incluindo o verificador.</p>}
      <label>
        Testar etiqueta
        <input
          inputMode="numeric"
          placeholder="Cole ou bipe o código de 13 dígitos"
          value={code}
          onChange={(e) => scan(e.target.value)}
        />
      </label>
      <output aria-live="polite">{result || 'Teste antes de salvar, mesmo com a leitura desligada.'}</output>
      <div className="ca-actions">
        <button className="primary" disabled={!valid || busy} onClick={save}>
          Salvar formato
        </button>
        <span role="status">{status}</span>
      </div>
    </section>
  );
}
