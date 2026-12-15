// @vitest-environment happy-dom
import { afterEach, expect, it, vi } from 'vitest';
import { act, cleanup, fireEvent, render, renderHook, screen } from '@testing-library/react';
import { classico } from '../design/models/classico';
import { Screensaver } from './Screensaver';
import { useScreensaverMedia } from './useScreensaverMedia';
import { getScreensaver, listAdmin, upsertItem, reorder, deleteItem, type Item } from './pdvScreensaverApi';
const { operator, panel } = vi.hoisted(() => ({ operator: { rpc: vi.fn() }, panel: { rpc: vi.fn() } }));
vi.mock('../device/pdvDeviceApi', () => ({ pdvClient: () => operator }));
vi.mock('../../lib/supabase', () => ({ supabase: panel, supabaseUrl: location.origin }));
const item: Item = {
  id: 'a',
  media_type: 'VIDEO',
  position: 0,
  url: location.origin + '/storage/v1/object/public/marketing-public/t/published/v.mp4',
  width_px: null,
  height_px: null,
  video_seconds: 10,
  duration_seconds: null,
  ends_at: null,
};
afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
  vi.clearAllMocks();
  localStorage.clear();
  vi.useRealTimers();
});
it('separa sessões, monta URL e traduz erros', async () => {
  operator.rpc.mockResolvedValue({ data: { items: [{ ...item, url: new URL(item.url).pathname }] } });
  expect(await getScreensaver('t')).toEqual({ items: [item] });
  panel.rpc.mockResolvedValue({ data: { items: [] } });
  await listAdmin('t');
  await reorder('t', ['a']);
  await deleteItem('t', 'a');
  panel.rpc.mockResolvedValueOnce({ error: { message: 'LIMIT_REACHED: Limite atingido.' } });
  await expect(
    upsertItem('t', {
      p_id: null,
      p_asset: 'a',
      p_active: true,
      p_duration_seconds: null,
      p_starts_at: null,
      p_ends_at: null,
      p_title: null,
    }),
  ).rejects.toMatchObject({ code: 'LIMIT_REACHED' });
  expect(panel.rpc.mock.calls.map((c) => c[0])).toEqual([
    'list_pdv_screensaver_media_admin',
    'reorder_pdv_screensaver_media',
    'delete_pdv_screensaver_media',
    'upsert_pdv_screensaver_media',
  ]);
  expect(operator.rpc).toHaveBeenCalledOnce();
});
it('mantém cache sem rede e com resposta inválida, reconecta e expira', async () => {
  vi.useFakeTimers();
  localStorage.setItem('pdv:media:t', JSON.stringify([item]));
  operator.rpc
    .mockRejectedValueOnce(new Error())
    .mockResolvedValueOnce({ data: { items: [{}] } })
    .mockResolvedValueOnce({
      data: { items: [{ ...item, id: 'b', ends_at: new Date(Date.now() + 61000).toISOString() }] },
    });
  const { result } = renderHook(() => useScreensaverMedia('t'));
  expect(result.current).toEqual([item]);
  await act(async () => vi.advanceTimersByTimeAsync(60000));
  expect(operator.rpc).toHaveBeenCalledTimes(2);
  expect(result.current).toEqual([item]);
  await act(async () => {
    window.dispatchEvent(new Event('online'));
  });
  expect(result.current[0].id).toBe('b');
  await act(async () => vi.advanceTimersByTimeAsync(1000));
  expect(result.current).toEqual([]);
});
it('mantém marca sem conteúdo, com vídeo ausente, expirado ou com erro', () => {
  vi.spyOn(HTMLMediaElement.prototype, 'play').mockResolvedValue();
  const design = {
    ...classico,
    screensaver: { ...classico.screensaver, content: 'VIDEO' as const, video: { slide_id: 'a' } },
  };
  const view = (items: Item[]) => <Screensaver design={design} name="Loja" logo={null} items={items} />;
  const { container, rerender } = render(view([]));
  for (const list of [[], [{ ...item, id: 'x' }], [{ ...item, ends_at: '2000-01-01' }]]) {
    rerender(view(list));
    expect(screen.getByText('Loja')).toBeTruthy();
    expect(container.querySelector('video')).toBeNull();
  }
  rerender(view([item]));
  const video = container.querySelector('video')!;
  fireEvent.playing(video);
  expect(screen.queryByText('Loja')).toBeNull();
  fireEvent.error(video);
  expect(screen.getByText('Loja')).toBeTruthy();
});
it('avança a imagem pela duração do item e volta ao início', () => {
  vi.useFakeTimers();
  const design = { ...classico, screensaver: { ...classico.screensaver, content: 'IMAGES' as const } };
  const image = { ...item, media_type: 'IMAGE' as const, url: 'a.jpg', duration_seconds: 3 };
  const { container } = render(
    <Screensaver
      design={design}
      name="Loja"
      logo={null}
      items={[image, { ...image, id: 'b', url: 'b.jpg' }]}
    />,
  );
  const slide = () => container.querySelector('.pdv-reel img')!;
  for (const url of ['a.jpg', 'b.jpg', 'a.jpg']) {
    expect(slide().getAttribute('src')).toBe(url);
    fireEvent.load(slide());
    act(() => {
      vi.advanceTimersByTime(3000);
    });
  }
});
