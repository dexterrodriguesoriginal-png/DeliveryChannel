// @vitest-environment happy-dom
import { expect, it } from 'vitest';
import { defaults, loadConfig, saveConfig } from './scaleConfig';
it('isola aparelhos e desliga ao encontrar dados inválidos', () => {
  saveConfig('a', { ...defaults, enabled: true });
  expect(loadConfig('a').enabled).toBe(true);
  expect(loadConfig('b').enabled).toBe(false);
  for (const data of ['{', JSON.stringify({ ...defaults, enabled: true, baudRate: -1 })]) {
    localStorage.setItem('dc:pdv:scale:a', data);
    expect(loadConfig('a')).toEqual(defaults);
  }
});
