import { useState } from 'react';
import { Reading } from '../sale/WeightPanel';
import { choices, valid } from './scaleConfig';
import { presets } from './protocols';
import { webSerial } from './serialScale';
import type { Scale } from './useScale';
const labels = {
  preset: 'Modelo · a homologar',
  baudRate: 'Baud',
  dataBits: 'Bits de dados',
  parity: 'Paridade',
  stopBits: 'Bits de parada',
  unit: 'Unidade',
  decimals: 'Casas decimais',
  delimiter: 'Delimitador',
};
export function ScalePanel({ scale }: { scale: Scale }) {
  const [draft, set] = useState(scale.config);
  const [testing, test] = useState(false);
  const [message, notify] = useState('');
  if (!webSerial())
    return (
      <p>Balança conectada só funciona no Chrome ou Edge do computador. Use a etiqueta ou digite o peso.</p>
    );
  const { log, config } = scale;
  const next = { ...draft, usbVendorId: config.usbVendorId, usbProductId: config.usbProductId };
  const dirty = Object.keys(next).some(
    (k) => next[k as keyof typeof next] !== config[k as keyof typeof config],
  );
  const summary = log.good + ' válidos · ' + log.bad + ' inválidos';
  const rows = log.frames.map(({ time, raw, flags, grams }) =>
    [
      new Date(time).toISOString().slice(11, 23) + ' UTC',
      flags.join(', ') || grams + ' g',
      JSON.stringify(raw),
      Array.from(raw, (c) => c.charCodeAt(0).toString(16).padStart(2, '0'))
        .join(' ')
        .toUpperCase(),
    ].join('  '),
  );
  async function copy() {
    try {
      await navigator.clipboard.writeText([summary, ...rows].join('\n'));
      notify('Diagnóstico copiado.');
    } catch {
      notify('Não foi possível copiar. Selecione o texto do diagnóstico.');
    }
  }
  return (
    <div className="scale-panel">
      <label>
        <input
          type="checkbox"
          checked={draft.enabled}
          onChange={(e) => set({ ...draft, enabled: e.target.checked })}
        />{' '}
        Usar balança neste aparelho
      </label>
      <div className="scale-fields">
        {(Object.keys(labels) as (keyof typeof labels)[]).map((k) => (
          <label key={k}>
            {labels[k]}
            <select
              value={draft[k]}
              onChange={(e) => {
                const value = e.target.value;
                if (k === 'preset') {
                  const preset = value as keyof typeof presets;
                  set({ ...draft, preset, ...presets[preset] });
                } else set({ ...draft, [k]: typeof draft[k] === 'number' ? Number(value) : value });
              }}
            >
              {choices[k].map((v) => (
                <option key={v} value={v}>
                  {({ none: 'Nenhuma', even: 'Par', odd: 'Ímpar' } as Record<string, string>)[v] ?? v}
                </option>
              ))}
            </select>
          </label>
        ))}
        <label>
          Comando HEX (vazio = contínuo)
          <input
            value={draft.command}
            maxLength={32}
            placeholder="Contínuo"
            onChange={(e) => set({ ...draft, command: e.target.value.replace(/\s/g, '') })}
          />
        </label>
        <label>
          Intervalo (100–5000 ms)
          <input
            type="number"
            value={draft.interval || ''}
            onChange={(e) => set({ ...draft, interval: Number(e.target.value) })}
          />
        </label>
      </div>
      {!valid(next) && <small>Confira os pares de dígitos HEX e o intervalo.</small>}
      <div className="flex flex-wrap gap-2">
        <button
          type="button"
          className="accent"
          disabled={!dirty || !valid(next)}
          onClick={() => notify(scale.save(next) ? 'Configuração salva.' : 'Não foi possível salvar.')}
        >
          Salvar
        </button>
        <button
          type="button"
          className="tile"
          disabled={!scale.enabled || dirty}
          onClick={() => void scale.connect()}
        >
          Conectar balança
        </button>
        <button
          type="button"
          className="tile"
          disabled={!scale.enabled}
          aria-pressed={testing}
          onClick={() => test(!testing)}
        >
          Testar
        </button>
      </div>
      <p role="status">
        {message} {scale.enabled ? scale.status : 'Balança desligada'}
      </p>
      {testing && scale.enabled && <Reading grams={scale.grams} stable={scale.stable} />}
      <details>
        <summary>Diagnóstico · {summary}</summary>
        <pre>{rows.join('\n') || 'Aguardando quadros…'}</pre>
        <button className="tile" type="button" onClick={copy}>
          Copiar diagnóstico
        </button>
      </details>
    </div>
  );
}
