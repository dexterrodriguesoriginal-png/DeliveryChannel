import { useEffect, useState } from 'react';
import { createPortal } from 'react-dom';
import { Store, Images, Play, Power, Maximize } from 'lucide-react';
import { Choice, type Fields } from './Controls';
import { Screensaver } from '../screensaver/Screensaver';
import { designToCssVars } from '../design/cssVars';
import type { Item, listAdmin } from '../screensaver/pdvScreensaverApi';
export type Media = Awaited<ReturnType<typeof listAdmin>>['items'];
export type Display = Pick<Fields, 'tenant' | 'd'> & { items: Item[] };
export function SaverView({ tenant, d, items }: Display) {
  return <Screensaver design={d} items={items} name={tenant.name} logo={tenant.theme.logoUrl ?? null} />;
}
export function Saver(props: Fields & Display & { media: Media }) {
  const { change, d, items, media } = props;
  const c = d.screensaver;
  const update = (v: Partial<typeof c>) => change({ ...d, screensaver: { ...c, ...v } });
  const [full, show] = useState(false);
  const { style, attributes } = designToCssVars(d);
  useEffect(() => {
    if (!full) return;
    const close = (e: KeyboardEvent) => {
      e.preventDefault();
      e.stopImmediatePropagation();
      show(false);
    };
    window.addEventListener('keydown', close, true);
    return () => window.removeEventListener('keydown', close, true);
  }, [full]);
  return (
    <>
      {(
        [
          ['LOGO', 'Logo da loja', Store],
          ['IMAGES', 'Imagens e promoções', Images],
          ['VIDEO', 'Vídeo', Play],
          ['OFF', 'Desligado', Power],
        ] as const
      ).map(([content, title, Icon]) => (
        <button
          className="ap-card"
          key={content}
          aria-pressed={c.content === content}
          onClick={() => update({ content })}
        >
          <span data-kind={content}>
            <Icon size={20} />
          </span>
          {title}
        </button>
      ))}
      {c.content !== 'OFF' && (
        <>
          <button className="ap-main" onClick={() => show(true)}>
            <Maximize size={17} /> Ver protetor agora
          </button>
          {full &&
            createPortal(
              <div
                role="dialog"
                aria-modal="true"
                aria-label="Prévia em tela cheia"
                data-testid="pdv-device"
                {...attributes}
                style={{ ...style, position: 'fixed', inset: 0, zIndex: 2147483647 }}
                onClick={() => show(false)}
              >
                <SaverView {...props} />
              </div>,
              document.body,
            )}
          <Choice
            label="Mostrar após"
            value={c.timeout_seconds}
            options={[
              [15, '15 s'],
              [30, '30 s'],
              [60, '60 s'],
              [0, 'Nunca'],
            ]}
            onChange={(timeout_seconds) => update({ timeout_seconds })}
          />
          <p>Após a venda, o protetor aparece em 5 s. Com itens no carrinho, ele nunca aparece.</p>
          {c.content === 'LOGO' && (
            <>
              {(
                [
                  ['show_name', 'Mostrar nome'],
                  ['show_tagline', 'Mostrar frase'],
                ] as const
              ).map(([key, title]) => (
                <label className="ap-inline" key={key}>
                  <input
                    type="checkbox"
                    checked={c.logo[key]}
                    onChange={(e) => update({ logo: { ...c.logo, [key]: e.target.checked } })}
                  />
                  {title}
                </label>
              ))}
              <Choice
                label="Movimento"
                value={c.logo.motion}
                options={[
                  ['FLOAT', 'Flutuar'],
                  ['NONE', 'Parado'],
                ]}
                onChange={(motion) => update({ logo: { ...c.logo, motion } })}
              />
            </>
          )}
          {c.content === 'IMAGES' && (
            <>
              <label>
                Duração padrão · {c.images.image_seconds} s
                <input
                  type="range"
                  min={3}
                  max={30}
                  value={c.images.image_seconds}
                  onChange={(e) => update({ images: { ...c.images, image_seconds: +e.target.value } })}
                />
              </label>
              {(
                [
                  ['shuffle', 'Embaralhar'],
                  ['show_logo_corner', 'Logo no canto'],
                ] as const
              ).map(([key, title]) => (
                <label className="ap-inline" key={key}>
                  <input
                    type="checkbox"
                    checked={c.images[key]}
                    onChange={(e) => update({ images: { ...c.images, [key]: e.target.checked } })}
                  />
                  {title}
                </label>
              ))}
            </>
          )}
          {c.content === 'VIDEO' && (
            <label>
              Vídeo do protetor
              <select
                value={c.video.slide_id ?? ''}
                onChange={(e) => update({ video: { slide_id: e.target.value || null } })}
              >
                <option value="">Escolha um vídeo</option>
                {media
                  .filter((m) => m.media_type === 'VIDEO')
                  .map((m) => (
                    <option key={m.id} value={m.id}>
                      {m.title || 'Vídeo ' + m.position}
                    </option>
                  ))}
              </select>
            </label>
          )}
          <Choice
            label="Som dos vídeos"
            value={c.sound}
            options={[
              ['MUTED', 'Mudo'],
              ['ON', 'Ligado'],
            ]}
            onChange={(sound) => update({ sound })}
          />
          <label>
            Volume · {c.volume}%
            <input
              type="range"
              min={0}
              max={100}
              disabled={c.sound === 'MUTED'}
              value={c.volume}
              onChange={(e) => update({ volume: +e.target.value })}
            />
          </label>
          <p>Teste o som em tela cheia. No iPhone, o vídeo pode começar sem som.</p>
        </>
      )}
      {(c.video.slide_id || c.content === 'VIDEO') && !items.some((m) => m.id === c.video.slide_id) && (
        <p role="alert">Vídeo indisponível. No modo Vídeo, o PDV vai mostrar a logo.</p>
      )}
    </>
  );
}
