import { useState, useRef, useEffect, useMemo } from 'react';
import type { PdvDesignResolved } from '../design/types';
import type { Item } from './pdvScreensaverApi';
import { play } from './sound';
import './screensaver.css';

type Props = { design: PdvDesignResolved; items: Item[]; name: string; logo: string | null };
export function Screensaver({ design, items, name, logo }: Props) {
  const { brand, screensaver: c } = design;
  const slides = useMemo(() => {
    const list = items.filter(
      (i) =>
        (!i.ends_at || Date.parse(i.ends_at) > Date.now()) &&
        (c.content === 'IMAGES' ||
          (c.content === 'VIDEO' && i.media_type === 'VIDEO' && i.id === c.video.slide_id)),
    );
    if (c.content === 'IMAGES' && c.images.shuffle) {
      for (let i = list.length - 1; i > 0; i--) {
        const j = Math.floor(Math.random() * (i + 1));
        [list[i], list[j]] = [list[j], list[i]];
      }
    }
    return list;
  }, [items, c]);
  const [index, setIndex] = useState(0);
  const [broken, setBroken] = useState('');
  const [failed, setFailed] = useState('');
  const [ready, setReady] = useState('');
  const video = useRef<HTMLVideoElement>(null);
  const item = slides.length ? slides[index % slides.length] : undefined;
  const src = item?.url;
  const loaded = !!src && ready === src && failed !== src;
  const next = () => {
    setReady('');
    setIndex((i) => i + 1);
  };
  useEffect(() => {
    if (!src || failed === src) return;
    let live = true;
    const player = video.current;
    if (player)
      void play(player, c).catch(() => {
        if (live) setFailed(src);
      });
    return () => {
      live = false;
    };
  }, [src, item?.id, c, failed, index]);
  useEffect(() => {
    if (!loaded || !item || item.media_type !== 'IMAGE' || slides.length < 2) return;
    const timer = setTimeout(next, (item.duration_seconds ?? c.images.image_seconds) * 1000);
    return () => clearTimeout(timer);
  }, [loaded, item, slides, c, index]);
  if (c.content === 'OFF') return null;
  const mark = (design.colors.mode === 'DARK' && brand.logo_dark) || brand.logo || logo;
  const hasLogo = mark && broken !== mark;
  const title = brand.name.trim() || name || 'Boas-vindas';
  return (
    <section className="pdv-saver" aria-label="Protetor de tela">
      {!loaded && (
        <div className="pdv-signature" data-motion={c.logo.motion}>
          {hasLogo && <img src={mark} alt={title} onError={() => setBroken(mark)} />}
          {(c.logo.show_name || !hasLogo) && <strong>{title}</strong>}
          {c.logo.show_tagline && brand.tagline && <span>{brand.tagline}</span>}
        </div>
      )}
      {item && src && failed !== src && (
        <div key={item.id} className="pdv-reel" data-loaded={loaded}>
          {item.media_type === 'IMAGE' ? (
            <img
              crossOrigin="anonymous"
              alt=""
              src={src}
              onLoad={() => setReady(src)}
              onError={() => setFailed(src)}
            />
          ) : (
            <video
              ref={video}
              crossOrigin="anonymous"
              playsInline
              loop={slides.length === 1}
              src={src}
              onPlaying={() => setReady(src)}
              onEnded={next}
              onError={() => setFailed(src)}
            />
          )}
          {c.content === 'IMAGES' && c.images.show_logo_corner && hasLogo && (
            <img className="pdv-seal" alt={title} src={mark} onError={() => setBroken(mark)} />
          )}
        </div>
      )}
    </section>
  );
}
