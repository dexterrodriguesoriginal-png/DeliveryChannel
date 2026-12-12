// @vitest-environment happy-dom
import { it, expect, vi } from 'vitest';
import { classico } from '../design/models/classico';
import { initial, step } from './machine';
import { play } from './sound';
const c = classico.screensaver;
const tick = (s: ReturnType<typeof initial>, now: number) => step(s, { type: 'tick' }, now);
it.each([15, 30, 60] as const)('conta %i segundos a partir do esvaziamento', (timeout_seconds) => {
  const full = initial({ ...c, timeout_seconds }, false, 0);
  expect(tick(full, 90000).mode).toBe('ACTIVE');
  const empty = step(full, { type: 'cartChanged', empty: true }, 90000);
  const time = 90000 + timeout_seconds * 1000;
  expect(tick(empty, time - 1).mode).toBe('ACTIVE');
  const saver = tick(empty, time);
  expect(saver.mode).toBe('SAVER');
  const pending = step(saver, { type: 'configChanged', config: { ...c, content: 'OFF' } }, time);
  expect(pending.config.content).toBe('LOGO');
  expect(step(pending, { type: 'activity' }, time).config.content).toBe('OFF');
});
it('Nunca permite pós-venda, Desligado bloqueia tudo', () => {
  const s = initial({ ...c, timeout_seconds: 0 }, true, 0);
  expect(tick(s, 99999).mode).toBe('ACTIVE');
  const end = step(s, { type: 'saleEnded' }, 100);
  expect(tick(end, 5099).mode).toBe('ACTIVE');
  expect(tick(end, 5100).mode).toBe('SAVER');
  const full = step(end, { type: 'cartChanged', empty: false }, 200);
  const pending = step(full, { type: 'configChanged', config: { ...c, content: 'OFF' } }, 300);
  expect(pending.config.content).toBe('LOGO');
  const off = step(pending, { type: 'cartChanged', empty: true }, 400);
  expect(tick(step(off, { type: 'saleEnded' }, 500), 99999).mode).toBe('ACTIVE');
});
it.each(['ON', 'MUTED'] as const)('respeita %s e tenta mudo em caso de bloqueio', async (sound) => {
  const attempts: boolean[] = [];
  const video = document.createElement('video');
  video.play = vi.fn(async () => {
    attempts.push(video.muted);
    if (!video.muted && attempts.length === 1) throw new DOMException('', 'NotAllowedError');
  });
  await play(video, { sound, volume: 35 });
  await play(video, { sound, volume: 35 });
  expect(attempts).toEqual(sound === 'ON' ? [false, true, false] : [true, true]);
  if (sound === 'ON') expect(video.volume).toBe(0.35);
});
