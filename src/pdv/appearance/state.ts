import type { PdvDesign, PdvDesignResolved as Design } from '../design/types';
import { models } from '../design/models';
import { resolveDesign } from '../design/resolve';
import { validateDesign } from '../design/validate';
import type { getDesignAdmin } from '../design/pdvDesignApi';
export type Admin = Awaited<ReturnType<typeof getDesignAdmin>>;
type Model = PdvDesign['model_id'];
type Draft = Design & { model_id: Model; colorKeys: string[] };
export function initial(server: Admin) {
  const doc = server.draft ?? server.published;
  const current: Draft = {
    ...resolveDesign(doc),
    model_id: doc.model_id,
    colorKeys: Object.keys(doc.overrides.colors ?? {}),
  };
  return { server, current, saved: current, past: [] as Draft[], future: [] as Draft[] };
}
export type State = ReturnType<typeof initial>;
export function edit(s: State, next: Design, model_id = s.current.model_id, reset = false): State {
  const colorKeys = reset
    ? []
    : [...new Set([...s.current.colorKeys, ...Object.keys(changes(models[model_id].colors, next.colors))])];
  const current = { ...next, model_id, colorKeys };
  return { ...s, current, past: [...s.past.slice(-49), s.current], future: [] };
}
export function move(s: State, undo: boolean): State {
  const from = undo ? 'past' : 'future',
    to = undo ? 'future' : 'past';
  const current = s[from].at(-1);
  return current ? { ...s, current, [from]: s[from].slice(0, -1), [to]: [...s[to], s.current] } : s;
}
export const dirty = (s: State) => JSON.stringify(s.current) !== JSON.stringify(s.saved);

// Percorrer apenas as chaves do preset impede que metadados do editor cheguem à RPC.
function changes(base: object, value: object) {
  const patch: Record<string, unknown> = {};
  for (const [key, original] of Object.entries(base)) {
    const v = Reflect.get(value, key);
    if (original && typeof original === 'object') {
      const nested = changes(original, v);
      if (Object.keys(nested).length) patch[key] = nested;
    } else if (original !== v) patch[key] = v;
  }
  return patch;
}
function colorsFor(d: Draft) {
  return Object.fromEntries(Object.entries(d.colors).filter(([key]) => d.colorKeys.includes(key)));
}
export function switchModel(d: Draft, id: Model, reset = false): Design {
  const base = models[id];
  return {
    ...base,
    colors: { ...base.colors, ...(!reset && colorsFor(d)) },
    brand: d.brand,
    screensaver: d.screensaver,
  };
}
export function documentFor(d: Draft) {
  const overrides = changes(models[d.model_id], d);
  if (d.colorKeys.length) overrides.colors = colorsFor(d);
  const doc = { schema_version: 1, model_id: d.model_id, overrides };
  return validateDesign(doc) ? doc : null;
}
