import { choices, type PdvDesign, type PdvDesignResolved } from './types';
import { models } from './models';
import { checkContrast } from './contrast';
const ranges = {
  grid_columns: [3, 6],
  radius: [0, 32],
  elevation: [0, 3],
  scale: [0.875, 1.5],
  total_size: [2, 8],
  volume: [0, 100],
  image_seconds: [1, 60],
};
function validField(path: string, key: string, v: unknown) {
  if (path === 'colors' && key !== 'mode') return typeof v === 'string' && /^#[\da-f]{6}$/i.test(v);
  if (path === 'brand') {
    if (key === 'name' || key === 'tagline')
      return typeof v === 'string' && [...v].length <= (key === 'name' ? 60 : 80);
    return (
      v === null || (typeof v === 'string' && [...v].length <= 500 && /^https:\/\/[^\s/]+(?:\/\S*)?$/.test(v))
    );
  }
  if (key === 'slide_id')
    return v === null || (typeof v === 'string' && /^[\da-f]{8}(-[\da-f]{4}){3}-[\da-f]{12}$/i.test(v));
  const range = ranges[key as keyof typeof ranges];
  if (range)
    return (
      typeof v === 'number' &&
      (key === 'scale' || key === 'total_size' || Number.isInteger(v)) &&
      v >= range[0] &&
      v <= range[1]
    );
  const list: readonly unknown[] =
    choices[(path === 'logo' && key === 'motion' ? 'logoMotion' : key) as keyof typeof choices];
  return list ? list.includes(v) : typeof v === 'boolean';
}
function object(v: unknown): v is Record<string, unknown> {
  return !!v && typeof v === 'object' && !Array.isArray(v);
}
function merge(
  base: Record<string, unknown>,
  patch: unknown,
  strict: boolean,
  path = '',
): Record<string, unknown> {
  if (!object(patch)) throw Error();
  const result = { ...base };
  for (const [key, v] of Object.entries(patch)) {
    if (!Object.hasOwn(base, key)) {
      if (strict) throw Error();
      continue;
    }
    const original = base[key];
    if (object(original)) result[key] = merge(original, v, strict, key);
    else if (validField(path, key, v)) result[key] = v;
    else throw Error();
  }
  return result;
}
export function parseDesign(doc: unknown, strict: boolean): PdvDesignResolved | null {
  try {
    if (
      !object(doc) ||
      doc.schema_version !== 1 ||
      typeof doc.model_id !== 'string' || !Object.hasOwn(models, doc.model_id) ||
      !Object.hasOwn(doc, 'overrides') ||
      (strict && Object.keys(doc).length !== 3)
    )
      return null;
    const json = JSON.stringify(doc);
    if (new TextEncoder().encode(json).length > 16384 || json.includes('\\u0000')) return null;
    const result = merge(structuredClone(models[doc.model_id as keyof typeof models]), doc.overrides, strict) as PdvDesignResolved;
    return checkContrast(result).length ? null : result;
  } catch {
    return null;
  }
}
export function validateDesign(doc: unknown): doc is PdvDesign {
  return !!parseDesign(doc, true);
}
