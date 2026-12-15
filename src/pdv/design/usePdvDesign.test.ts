// @vitest-environment happy-dom
import { afterEach, it, vi, expect } from 'vitest';
import { act, renderHook, cleanup } from '@testing-library/react';
import { getPublishedDesign } from './pdvDesignApi';
import { usePdvDesign } from './usePdvDesign';
vi.mock('./pdvDesignApi', () => ({ getPublishedDesign: vi.fn() }));
const get = vi.mocked(getPublishedDesign);
const publication = (version: number) =>
  ({
    version,
    design: { schema_version: 1, model_id: 'classico', overrides: { shape: { radius: version } } },
  }) as const;
afterEach(() => {
  cleanup();
  localStorage.clear();
  vi.useRealTimers();
  get.mockReset();
});
it('consulta a cada minuto e ao reconectar, aplicando a última versão entre vendas', async () => {
  vi.useFakeTimers();
  get
    .mockResolvedValueOnce(publication(2))
    .mockResolvedValueOnce(publication(3))
    .mockResolvedValueOnce(publication(4));
  const { result, rerender } = renderHook((empty) => usePdvDesign('a', empty), { initialProps: true });
  await act(async () => {
    await vi.advanceTimersByTimeAsync(59999);
  });
  expect(result.current.shape.radius).toBe(2);
  expect(get).toHaveBeenCalledTimes(1);
  rerender(false);
  await act(async () => {
    await vi.advanceTimersByTimeAsync(1);
  });
  expect(get).toHaveBeenCalledTimes(2);
  await act(async () => {
    window.dispatchEvent(new Event('online'));
  });
  expect(get).toHaveBeenCalledTimes(3);
  expect(result.current.shape.radius).toBe(2);
  rerender(true);
  expect(result.current.shape.radius).toBe(4);
});
it('mantém cache por loja e volta ao Clássico sem cache válido', async () => {
  get.mockResolvedValueOnce(publication(7)).mockRejectedValue(new TypeError());
  const first = renderHook(() => usePdvDesign('a', true));
  await act(async () => {});
  first.unmount();
  expect(localStorage.getItem('pdv:design:a:7')).toBeTruthy();
  const { result, rerender } = renderHook((t) => usePdvDesign(t, true), { initialProps: 'a' });
  await act(async () => {});
  expect(result.current.shape.radius).toBe(7);
  rerender('b');
  await act(async () => {});
  expect(result.current.shape.radius).toBe(24);
});
