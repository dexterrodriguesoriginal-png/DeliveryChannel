import type { PdvDesign, PdvDesignResolved as Design } from '../design/types';
import { resolveDesign } from '../design/resolve';
import { validateDesign } from '../design/validate';
import type { getDesignAdmin } from '../design/pdvDesignApi';
export type Admin = Awaited<ReturnType<typeof getDesignAdmin>>;
export function initial(server: Admin) {
  const current = resolveDesign(server.draft ?? server.published);
  return { server, current, saved: current, past: [] as Design[], future: [] as Design[] };
}
export type State = ReturnType<typeof initial>;
export function edit(s: State, current: Design): State {
  return { ...s, current, past: [...s.past.slice(-49), s.current], future: [] };
}
export function move(s: State, undo: boolean): State {
  const from = undo ? 'past' : 'future',
    to = undo ? 'future' : 'past';
  const current = s[from].at(-1);
  return current ? { ...s, current, [from]: s[from].slice(0, -1), [to]: [...s[to], s.current] } : s;
}
export const dirty = (s: State) => JSON.stringify(s.current) !== JSON.stringify(s.saved);
export function documentFor(overrides: Design) {
  const doc: PdvDesign = { schema_version: 1, model_id: 'classico', overrides };
  return validateDesign(doc) ? doc : null;
}
