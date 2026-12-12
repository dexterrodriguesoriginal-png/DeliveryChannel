import { useLayoutEffect, useRef } from 'react';
import { initial, step, type Config } from './machine';
import { keyBuffer, type Delivery } from './keyBuffer';

export function useSaver(owner: string, config: Config, empty: boolean, online: boolean, show: (visible: boolean) => void) {
  const delivery = useRef<Delivery>(null);
  const state = useRef(initial(config, empty, Date.now()));
  const connected = useRef(online);
  useLayoutEffect(() => {
    connected.current = online;
  }, [online]);
  function send(event: Parameters<typeof step>[1]) {
    const prev = state.current;
    state.current = step(prev, event, Date.now());
    if (state.current.mode !== prev.mode) show(state.current.mode === 'SAVER');
  }
  useLayoutEffect(() => {
    state.current = initial(config, empty, Date.now());
    show(false);
    if (!owner) return;
    const buffer = keyBuffer((text, key) => {
      if (connected.current) delivery.current?.(text, key);
    });
    let swallow = false;
    let anchor: MouseEvent;
    function key(e: KeyboardEvent) {
      const capture = state.current.mode === 'SAVER' || buffer.pending;
      send({ type: 'activity' });
      if (capture) buffer.push(e);
    }
    function down(e: PointerEvent) {
      swallow = state.current.mode === 'SAVER';
      if (swallow) {
        e.preventDefault();
        e.stopImmediatePropagation();
      }
      send({ type: 'activity' });
    }
    function click(e: MouseEvent) {
      if (swallow || state.current.mode === 'SAVER') {
        swallow = false;
        e.preventDefault();
        e.stopImmediatePropagation();
        send({ type: 'activity' });
      }
    }
    function move(e: MouseEvent) {
      if (anchor && Math.hypot(e.clientX - anchor.clientX, e.clientY - anchor.clientY) < 8) return;
      anchor = e;
      if (state.current.mode === 'ACTIVE' || e.movementX ** 2 + e.movementY ** 2 >= 64 || hasAnchor)
        send({ type: 'activity' });
      hasAnchor = true;
    }
    let hasAnchor = false;
    const timer = setInterval(() => send({ type: 'tick' }), 100);
    window.addEventListener('keydown', key, true);
    window.addEventListener('pointerdown', down, true);
    window.addEventListener('click', click, true);
    window.addEventListener('mousemove', move, true);
    return () => {
      clearInterval(timer);
      buffer.dispose();
      window.removeEventListener('keydown', key, true);
      window.removeEventListener('pointerdown', down, true);
      window.removeEventListener('click', click, true);
      window.removeEventListener('mousemove', move, true);
    };
  }, [owner]);
  useLayoutEffect(() => send({ type: 'cartChanged', empty }), [empty]);
  useLayoutEffect(() => send({ type: 'configChanged', config }), [config]);
  return { delivery, onSaleEnded: () => send({ type: 'saleEnded' }) };
}
