import { it, expect } from 'vitest';
import { Stability } from './stability';
it('exige amostras recentes e descarta erros', () => {
  const s = new Stability();
  function add(time: number, grams: number | null, stable: boolean | null = null) {
    s.push({ grams, stable, flags: [], raw: '' }, time);
    return s.current(time);
  }
  expect(add(0, 350)).toBeNull();
  add(500, 351);
  expect(add(1600, 350)).toBeNull();
  expect(add(1700, 352)).toBe(352);
  expect(s.current(3701)).toBeNull();
  expect(add(4000, 350, true)).toBe(350);
  for (const n of [0, -1, null]) expect(add(4100, n, true)).toBeNull();
  expect(add(4200, 350, false)).toBeNull();
  add(4300, 340);
  add(4400, 350);
  expect(add(4500, 351)).toBeNull();
});
