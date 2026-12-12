import { useState } from 'react';
import { ImagePlus } from 'lucide-react';
import type { Tenant } from '../../types';
import { mediaRepository, classifyMediaFile } from '../../repositories/mediaRepository';
import { choices, type PdvDesignResolved as Design } from '../design/types';
import { models } from '../design/models';
import { contrast, checkContrast } from '../design/contrast';
export function Choice<T extends string | number>({
  label,
  value,
  options,
  onChange,
}: {
  label: string;
  value: T;
  options: readonly (readonly [T, string])[];
  onChange: (v: T) => void;
}) {
  return (
    <div role="group" aria-label={label}>
      <strong>{label}</strong>
      <div className="ap-row">
        {options.map(([v, title]) => (
          <button key={v} aria-pressed={value === v} onClick={() => onChange(v)}>
            {title}
          </button>
        ))}
      </div>
    </div>
  );
}
const names = {
  background: 'Fundo',
  panel: 'Painel',
  text: 'Texto',
  muted: 'Texto auxiliar',
  primary: 'Botão principal',
  primaryText: 'Texto do botão',
  danger: 'Alerta',
  dangerText: 'Texto do alerta',
  accent: 'Destaque',
  accentText: 'Texto em destaque',
  card: 'Cartão',
  cardText: 'Texto do cartão',
  price: 'Preço',
  status: 'Estado',
  success: 'Sucesso',
};
export const warnings = (d: Design) =>
  checkContrast(d)
    .map(([a, b]) => names[a] + ' e ' + names[b].toLowerCase())
    .join(', ');
const dark = models.classico.colors;
const light: Design['colors'] = {
  ...dark,
  mode: 'LIGHT',
  background: '#eef2fa',
  panel: '#ffffff',
  text: '#12213a',
  muted: '#475569',
  status: '#334155',
  success: '#047857',
  primary: '#1742ad',
  primaryText: '#ffffff',
};
export type Fields = { tenant: Tenant; d: Design; change: (d: Design) => void };
export function Controls({
  tenant,
  d,
  change,
  tab,
  lock,
}: Fields & { tab: string; lock: (v: boolean) => void }) {
  const { brand, colors, layout, type } = d;
  const [message, set] = useState('');
  const patch = (values: Partial<Design>) => change({ ...d, ...values });
  const arrange = (v: Partial<Design['layout']>) => patch({ layout: { ...layout, ...v } });
  async function logo(file: File, key: 'logo' | 'logo_dark') {
    lock(true);
    set('Enviando logo…');
    try {
      if (
        !/^image\/(jpeg|png|webp)$/.test(file.type) ||
        file.size > 5242880 ||
        classifyMediaFile(file).mediaType !== 'IMAGE'
      ) {
        set('Escolha uma imagem JPG, PNG ou WebP de até 5 MB.');
        return;
      }
      const asset = await mediaRepository.uploadAndPublishCreative(tenant.id, file);
      patch({ brand: { ...brand, [key]: asset.publicUrl } });
      set('');
    } catch {
      set('Não foi possível enviar a logo. Confira a imagem e tente novamente.');
    } finally {
      lock(false);
    }
  }
  const app = tenant.theme.primaryColor;
  const store = (
    <button
      disabled={!/^#[\da-f]{6}$/i.test(app)}
      onClick={() => {
        const ink = contrast(app, '#ffffff') >= 4.5 ? '#ffffff' : '#000000';
        patch({ colors: { ...colors, primary: app, primaryText: ink, accent: app, accentText: ink } });
      }}
    >
      {tab === 'Marca' ? 'Usar cores do app' : 'Cores da loja'}
    </button>
  );
  if (tab === 'Marca')
    return (
      <>
        <strong>Modelo · Clássico ✓</strong>
        <label>
          Nome exibido
          <input
            value={brand.name}
            placeholder={tenant.name}
            maxLength={60}
            onChange={(e) => patch({ brand: { ...brand, name: e.target.value } })}
          />
        </label>
        <label>
          Frase curta
          <input
            value={brand.tagline}
            placeholder="Que bom ter você aqui!"
            maxLength={80}
            onChange={(e) => patch({ brand: { ...brand, tagline: e.target.value } })}
          />
        </label>
        <div className="ap-pair">
          {(['logo', 'logo_dark'] as const).map((k) => (
            <div key={k}>
              <label
                className="ap-upload"
                style={k === 'logo_dark' ? { background: '#13213b', color: 'white' } : {}}
              >
                {brand[k] ? <img src={brand[k]} alt="" /> : <ImagePlus />}Logo ·{' '}
                {k === 'logo' ? 'fundo claro' : 'fundo escuro'}
                <input
                  type="file"
                  accept="image/jpeg,image/png,image/webp"
                  onChange={(e) => {
                    const f = e.target.files?.[0];
                    if (f) void logo(f, k);
                    e.target.value = '';
                  }}
                />
              </label>
              {brand[k] && <button onClick={() => patch({ brand: { ...brand, [k]: null } })}>Remover</button>}
            </div>
          ))}
        </div>
        {message && <p role="status">{message}</p>}
        {store}
      </>
    );
  if (tab === 'Cores')
    return (
      <>
        <Choice
          label="Modo"
          value={colors.mode}
          options={[
            ['LIGHT', 'Claro'],
            ['DARK', 'Escuro'],
          ]}
          onChange={(mode) => patch({ colors: { ...colors, mode } })}
        />
        <div className="ap-pair">
          <button onClick={() => patch({ colors: dark })}>Azul clássico</button>
          <button
            onClick={() =>
              patch({ colors: { ...dark, background: '#161619', panel: '#292931', accent: '#fbbf24' } })
            }
          >
            Grafite
          </button>
          <button onClick={() => patch({ colors: light })}>Claro</button>
          {store}
        </div>
        <div className="ap-pair">
          {(Object.keys(names) as (keyof typeof names)[]).map((k) => (
            <label className="ap-inline" key={k}>
              <input
                type="color"
                value={colors[k]}
                onChange={(e) => patch({ colors: { ...colors, [k]: e.target.value } })}
              />
              {names[k]}
            </label>
          ))}
        </div>
      </>
    );
  return (
    <>
      <Choice
        label="Posição do pedido"
        value={layout.order_side}
        options={[
          ['LEFT', 'Esquerda'],
          ['RIGHT', 'Direita'],
        ]}
        onChange={(order_side) => arrange({ order_side })}
      />
      <Choice
        label="Densidade"
        value={layout.density}
        options={[
          ['COMPACT', 'Compacta'],
          ['COMFORT', 'Confortável'],
        ]}
        onChange={(density) => arrange({ density })}
      />
      <label>
        Cantos arredondados · {d.shape.radius} px
        <input
          type="range"
          min={0}
          max={32}
          value={d.shape.radius}
          onChange={(e) => patch({ shape: { ...d.shape, radius: +e.target.value } })}
        />
      </label>
      <label>
        Fonte
        <select
          value={type.family}
          onChange={(e) => patch({ type: { ...type, family: e.target.value as typeof type.family } })}
        >
          {choices.family.map((v) => (
            <option key={v} value={v}>
              {v === 'inherit' ? 'Padrão' : v === 'system-ui' ? 'Sistema' : v}
            </option>
          ))}
        </select>
      </label>
      <Choice
        label="Painel em repouso"
        value={layout.rest_panel}
        options={[
          ['LOGO', 'Logo'],
          ['PRODUCTS', 'Produtos'],
        ]}
        onChange={(rest_panel) => arrange({ rest_panel })}
      />
      <Choice
        label="Colunas da grade"
        value={layout.grid_columns}
        options={[3, 4, 5, 6].map((v) => [v, String(v)] as const)}
        onChange={(grid_columns) => arrange({ grid_columns })}
      />
      <Choice
        label="Tamanho do total"
        value={type.total_size}
        options={[
          [3, 'G'],
          [4.6, 'GG'],
          [6, 'XG'],
        ]}
        onChange={(total_size) => patch({ type: { ...type, total_size } })}
      />
    </>
  );
}
