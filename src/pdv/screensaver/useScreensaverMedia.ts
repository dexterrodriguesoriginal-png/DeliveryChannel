import { useState, useEffect } from 'react';
import { supabaseUrl } from '../../lib/supabase';
import { getScreensaver, type Item } from './pdvScreensaverApi';
export function valid(items: Item[], tenant: string) {
  const prefix = new URL('/storage/v1/object/public/marketing-public/' + tenant + '/published/', supabaseUrl)
    .href;
  return (
    Array.isArray(items) &&
    items.length <= 10 &&
    items.every(
      (i, n) =>
        i &&
        typeof i.id === 'string' &&
        !!i.id &&
        typeof i.url === 'string' &&
        i.url.startsWith(prefix) &&
        /^[\w-]+\.(jpg|jpeg|webp|png|mp4|webm)$/.test(i.url.slice(prefix.length)) &&
        Number.isInteger(i.position) &&
        i.position >= 0 &&
        i.position <= 9 &&
        (!n || i.position > items[n - 1].position) &&
        (i.ends_at === null || (typeof i.ends_at === 'string' && Number.isFinite(Date.parse(i.ends_at)))) &&
        (i.media_type === 'IMAGE'
          ? typeof i.duration_seconds === 'number' &&
            Number.isInteger(i.duration_seconds) &&
            i.duration_seconds >= 3 &&
            i.duration_seconds <= 30
          : i.media_type === 'VIDEO' &&
            i.duration_seconds === null &&
            typeof i.video_seconds === 'number' &&
            i.video_seconds > 0 &&
            i.video_seconds <= 60),
    )
  );
}
export function useScreensaverMedia(tenant: string) {
  const [media, set] = useState<{ tenant: string; items: Item[] }>({ tenant: '', items: [] });
  useEffect(() => {
    if (!tenant) return;
    const key = 'pdv:media:' + tenant;
    let request = 0,
      expiry: ReturnType<typeof setTimeout>,
      revision = 0;
    function apply(items: Item[]) {
      clearTimeout(expiry);
      const now = Date.now();
      const current = items.filter((i) => !i.ends_at || Date.parse(i.ends_at) > now);
      const earliest = Math.min(...current.filter((i) => i.ends_at).map((i) => Date.parse(i.ends_at!)));
      if (isFinite(earliest)) expiry = setTimeout(() => apply(current), Math.min(earliest - now, 2147483647));
      set((prev) =>
        prev.tenant === tenant && JSON.stringify(prev.items) === JSON.stringify(current)
          ? prev
          : { tenant, items: current },
      );
      const id = ++revision;
      navigator.serviceWorker?.ready
        .then((reg) => {
          if (id === revision)
            reg.active?.postMessage({ type: 'PDV_MEDIA', urls: current.map((i) => i.url) });
        })
        .catch(() => {});
    }
    try {
      const items = JSON.parse(localStorage.getItem(key) ?? 'null');
      if (valid(items, tenant)) apply(items);
    } catch {
      /* Cache indisponível */
    }
    async function refresh() {
      const id = ++request;
      try {
        const { items } = await getScreensaver(tenant);
        if (id !== request || !valid(items, tenant)) return;
        apply(items);
        localStorage.setItem(key, JSON.stringify(items));
      } catch {
        /* Preserva a última lista válida. */
      }
    }
    void refresh();
    const poll = setInterval(refresh, 60000);
    window.addEventListener('online', refresh);
    return () => {
      request++;
      revision++;
      clearTimeout(expiry);
      clearInterval(poll);
      window.removeEventListener('online', refresh);
    };
  }, [tenant]);
  return media.tenant === tenant ? media.items : [];
}
