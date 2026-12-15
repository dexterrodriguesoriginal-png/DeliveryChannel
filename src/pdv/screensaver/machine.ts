import type { PdvDesignResolved } from '../design/types';
export type Config = PdvDesignResolved['screensaver'];
type Event =
  | { type: 'activity' | 'saleEnded' | 'tick' }
  | { type: 'cartChanged'; empty: boolean }
  | { type: 'configChanged'; config: Config };
export function initial(config: Config, empty: boolean, now: number) {
  return {
    mode: 'ACTIVE' as 'ACTIVE' | 'SAVER',
    config,
    pending: null as Config | null,
    empty,
    since: now,
    ended: false,
  };
}
export type State = ReturnType<typeof initial>;
export function step(state: State, event: Event, now: number): State {
  const s = { ...state };
  switch (event.type) {
    case 'configChanged':
      s.pending = event.config;
      break;
    case 'cartChanged':
      if (s.empty === event.empty) return state;
      s.empty = event.empty;
      s.mode = 'ACTIVE';
      s.since = now;
      if (!s.empty) s.ended = false;
      break;
    case 'saleEnded':
    case 'activity':
      s.mode = 'ACTIVE';
      s.ended = event.type === 'saleEnded';
      s.since = now;
      break;
    case 'tick': {
      const delay = s.ended ? 5 : s.config.timeout_seconds;
      if (
        !s.empty ||
        s.mode === 'SAVER' ||
        !delay ||
        s.config.content === 'OFF' ||
        now - s.since < delay * 1000
      )
        return state;
      s.mode = 'SAVER';
    }
  }
  if (s.pending && s.empty && s.mode === 'ACTIVE') {
    s.config = s.pending;
    s.pending = null;
  }
  return s;
}
