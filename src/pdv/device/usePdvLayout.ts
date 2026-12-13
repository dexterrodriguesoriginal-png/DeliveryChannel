import { useEffect, useState } from 'react';

const queries = ['(max-width: 700px)', '(max-width: 1300px)', '(orientation: portrait)', '(pointer: coarse)'];

export function usePdvLayout() {
  const [media] = useState(() => typeof window !== 'undefined' && window.matchMedia
    ? queries.map(query => window.matchMedia(query)) : []);
  function read() {
    return {
      layout: media[0]?.matches ? 'phone' : media[1]?.matches ? 'tablet' : 'desktop',
      orientation: media[2]?.matches ? 'portrait' : 'landscape',
      touch: !!media[3]?.matches,
    } as const;
  }
  const [state, setState] = useState(read);
  useEffect(() => {
    const update = () => setState(read());
    media.forEach(m => m.addEventListener('change', update));
    update();
    return () => media.forEach(m => m.removeEventListener('change', update));
  }, [media]);
  return state;
}
