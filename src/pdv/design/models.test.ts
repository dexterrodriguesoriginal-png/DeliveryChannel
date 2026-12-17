import { execFileSync } from 'node:child_process';
import { it, expect } from 'vitest';
import { models } from './models';
import { resolveDesign } from './resolve';
import { validateDesign } from './validate';
import { checkContrast } from './contrast';

it('mantém dez presets sincronizados com a migração', () => {
  expect(Object.keys(models)).toHaveLength(10);
  execFileSync(process.execPath, ['scripts/pdv-models.mjs', '--check']);
});
it.each(Object.entries(models))('valida e resolve %s com ajustes parciais', (model_id, base) => {
  const doc = { schema_version: 1, model_id, overrides: base };
  expect(validateDesign(doc)).toBe(true);
  expect(checkContrast(base)).toEqual([]);
  expect(resolveDesign({ ...doc, overrides: { brand: { name: 'Loja' } } })).toEqual({
    ...base, brand: { ...base.brand, name: 'Loja' },
  });
});
