// @vitest-environment happy-dom
import { act, renderHook } from '@testing-library/react';
import { afterEach, expect, it, vi } from 'vitest';
import { usePdvLayout } from './usePdvLayout';

afterEach(() => vi.unstubAllGlobals());
it('defaults to desktop without media queries', () => {
  vi.stubGlobal('matchMedia', undefined);
  expect(renderHook(usePdvLayout).result.current.layout).toBe('desktop');
});
it('tracks resizing, rotation and touch', () => {
  const media = Array.from({ length: 4 }, () => Object.assign(new EventTarget(), { matches: false }));
  let i = 0;
  vi.stubGlobal('matchMedia', () => media[i++]);
  const { result, unmount } = renderHook(usePdvLayout);
  expect(result.current.layout).toBe('desktop');
  act(() => media.slice(1).forEach(m => { m.matches = true; m.dispatchEvent(new Event('change')); }));
  expect(result.current).toEqual({ layout: 'tablet', orientation: 'portrait', touch: true });
  act(() => { media[0].matches = true; media[0].dispatchEvent(new Event('change')); });
  expect(result.current.layout).toBe('phone');
  unmount();
});
