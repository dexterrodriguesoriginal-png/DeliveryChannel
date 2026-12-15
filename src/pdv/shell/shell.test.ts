// @vitest-environment happy-dom
import { afterEach, expect, it, vi } from 'vitest';
import { reduce, type State, type Phase } from './state';
import { fullscreen, keepAwake } from './screen';
import { readIdle, watchIdle } from './lock';
import type { CashSession } from '../device/pdvDeviceApi';

afterEach(() => { vi.restoreAllMocks(); vi.useRealTimers(); vi.unstubAllGlobals(); });

it('preserva bloqueio com abertura tardia e queda de rede', () => {
  let state: State = { online: true, phase: { kind: 'loading' } };
  for (const kind of ['pair', 'login', 'disabled', 'denied', 'revoked', 'display', 'error', 'open']) {
    state = reduce(state, { type: 'resolved', phase: { kind } as Phase });
    expect(state.phase.kind).toBe(kind);
  }
  const opened = { type: 'opened', session: {} as CashSession } as const;
  expect(reduce(state, opened).phase.kind).toBe('ready');
  state = reduce(state, { type: 'lock' });
  state = reduce(state, { type: 'network', online: false });
  expect(state.online).toBe(false);
  expect(reduce(state, opened).phase.kind).toBe('locked');
  expect(reduce(state, { type: 'network', online: true }).online).toBe(true);
});

it('reinicia o prazo com atividade e respeita Nunca', () => {
  vi.useFakeTimers();
  expect(readIdle()).toBe(5);
  const lock = vi.fn();
  const stop = watchIdle(1, lock);
  vi.advanceTimersByTime(59000);
  window.dispatchEvent(new Event('keydown'));
  vi.advanceTimersByTime(59000);
  expect(lock).not.toHaveBeenCalled();
  vi.advanceTimersByTime(1000);
  stop?.();
  watchIdle(0, lock);
  vi.advanceTimersByTime(900000);
  expect(lock).toHaveBeenCalledTimes(1);
});

it('recupera Wake Lock e libera ao sair', async () => {
  const release = vi.fn().mockResolvedValue(undefined);
  const request = vi.fn().mockResolvedValue({ release });
  const requestFullscreen = vi.fn();
  const doc = Object.assign(new EventTarget(), { visibilityState: 'visible', documentElement: { requestFullscreen } });
  vi.stubGlobal('navigator', { wakeLock: { request } });
  vi.stubGlobal('document', doc);
  const stop = keepAwake();
  await fullscreen();
  expect(requestFullscreen).toHaveBeenCalledOnce();
  doc.visibilityState = 'hidden';
  doc.dispatchEvent(new Event('visibilitychange'));
  doc.visibilityState = 'visible';
  doc.dispatchEvent(new Event('visibilitychange'));
  await Promise.resolve();
  stop?.();
  expect(request).toHaveBeenCalledTimes(2);
  expect(release).toHaveBeenCalledTimes(2);
});

it('aceita navegador sem as duas APIs', async () => {
  vi.stubGlobal('navigator', {});
  vi.stubGlobal('document', Object.assign(new EventTarget(), { documentElement: {}, visibilityState: 'visible' }));
  await fullscreen();
  keepAwake()();
});
