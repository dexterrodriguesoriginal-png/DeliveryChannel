import { expect, it } from 'vitest';
import cases from './__fixtures__/cases.json';
import { classico } from './models/classico';
import { resolveDesign } from './resolve';
import { validateDesign } from './validate';
import { contrast, checkContrast } from './contrast';
import { designToCssVars } from './cssVars';
const doc = (overrides: unknown) => ({ schema_version: 1, model_id: 'classico', overrides });
for (const [expected, patch] of cases)
  it('valida ' + JSON.stringify(patch), () => expect(validateDesign(doc(patch))).toBe(expected));
it('rejeita documentos inválidos e usa o modelo de reserva', () => {
  for (const bad of [
    null,
    {},
    doc({ colors: { text: 0 } }),
    { ...doc({}), extra: true },
    { ...doc({}), model_id: 'novo' },
    doc({ brand: { name: 'x'.repeat(16385) } }),
  ]) {
    expect(validateDesign(bad)).toBe(false);
    expect(resolveDesign(bad)).toEqual(classico);
  }
});
it('mescla só campos conhecidos sem compartilhar referências', () => {
  const value = resolveDesign(doc({ screensaver: { logo: { motion: 'NONE', extra: true } } }));
  expect(value.screensaver.logo).toEqual({ ...classico.screensaver.logo, motion: 'NONE' });
  value.brand.name = 'Loja';
  expect(classico.brand.name).toBe('');
});
it('calcula contraste sem arredondar o limite', () => {
  expect(contrast('#ffffff', '#000000')).toBe(21);
  expect(checkContrast(classico)).toEqual([]);
  expect(
    checkContrast({ ...classico, colors: { ...classico.colors, danger: classico.colors.dangerText } }),
  ).toEqual([['danger', 'dangerText']]);
});
it('preserva os tokens e slots do Clássico', () => {
  expect(designToCssVars(classico)).toMatchSnapshot();
  expect(designToCssVars(resolveDesign(doc({ layout: { shell: 'STAGE' } }))).attributes).toMatchObject({ 'data-pdv-shell': 'STAGE' });
});
