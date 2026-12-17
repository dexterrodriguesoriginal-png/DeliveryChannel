// @vitest-environment happy-dom
import { expect, it, vi, afterEach } from 'vitest';
import { act, cleanup, fireEvent, render, renderHook, screen } from '@testing-library/react';
import type { Tenant } from '../../types';
import { Editor } from './Editor';
import { useAppearanceAccess } from './access';
import { initial, move, edit, dirty, documentFor, type Admin } from './state';
import { validateFile, slides, local } from './MediaPanel';
import { saveDraft, discard, publish, getDesignAdmin } from '../design/pdvDesignApi';
import { upsertItem, deleteItem, reorder } from '../screensaver/pdvScreensaverApi';
import { readMediaDimensions, mediaRepository } from '../../repositories/mediaRepository';
import type { Media } from './Saver';
const h = vi.hoisted(() => ({ rpc: vi.fn(), flag: vi.fn(), operator: vi.fn(), toast: vi.fn() }));
vi.mock('../../lib/supabase', () => ({
  isSupabaseConfigured: false,
  supabase: {
    rpc: h.rpc,
    storage: { from: () => ({ getPublicUrl: () => ({ data: { publicUrl: 'foto.jpg' } }) }) },
  },
}));
vi.mock('../device/pdvDeviceApi', () => ({ pdvClient: h.operator }));
vi.mock('../usePdvSetup', () => ({ usePdvSetup: h.flag }));
vi.mock('../../context/ToastContext', () => ({ useToast: () => ({ showToast: h.toast }) }));
vi.mock('../design/pdvDesignApi', () => ({
  saveDraft: vi.fn(),
  publish: vi.fn(),
  discard: vi.fn(),
  getDesignAdmin: vi.fn(),
}));
vi.mock('../screensaver/pdvScreensaverApi', () => ({
  upsertItem: vi.fn(),
  reorder: vi.fn(),
  deleteItem: vi.fn(),
}));
vi.mock('../../repositories/mediaRepository', async (imp) => ({
  ...(await imp<typeof import('../../repositories/mediaRepository')>()),
  mediaRepository: { uploadAndPublishCreative: vi.fn() },
  readMediaDimensions: vi.fn(),
}));
const tenant = { id: 't', name: 'Café', theme: { primaryColor: '#334455' } } as Tenant;
const server: Admin = {
  version: 0,
  published: { schema_version: 1, model_id: 'classico', overrides: {} },
  draft: null,
};
const row: Media[number] = {
  id: 'a',
  asset_id: 'asset',
  asset_status: 'PUBLISHED',
  title: 'Foto',
  active: true,
  media_type: 'IMAGE',
  position: 1,
  public_path: 'foto.jpg',
  duration_seconds: 5,
  starts_at: null,
  ends_at: null,
};
const click = (name: string) => fireEvent.click(screen.getByRole('button', { name }));
const name = () => screen.getByLabelText('Nome exibido') as HTMLInputElement;
const type = (value: string) => fireEvent.change(name(), { target: { value } });
const advance = (ms = 0) =>
  act(async () => {
    await vi.advanceTimersByTimeAsync(ms);
  });
function open(media: Media = []) {
  vi.useFakeTimers();
  vi.stubGlobal('confirm', () => true);
  vi.mocked(saveDraft).mockImplementation(async (_, draft) => ({ ...server, version: 1, draft }));
  render(<Editor tenant={tenant} server={server} media={media} />);
}
afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  vi.clearAllMocks();
  vi.useRealTimers();
});
it('desfaz e refaz sem alterar a base e bloqueia contraste insuficiente', () => {
  const s = initial(server);
  const next = edit(s, { ...s.current, colors: { ...s.current.colors, text: '#030916' } });
  expect(dirty(next)).toBe(true);
  expect(documentFor(next.current)).toBeNull();
  expect(dirty(move(next, true))).toBe(false);
  expect(move(move(next, true), false).current).toEqual(next.current);
});
it('exige liberação e permissão', async () => {
  h.flag.mockReturnValue('hidden');
  const hook = renderHook(() => useAppearanceAccess('t', 'MANAGER'));
  expect(hook.result.current).toBe(false);
  expect(h.rpc).not.toHaveBeenCalled();
  h.flag.mockReturnValue('preparing');
  h.rpc.mockResolvedValue({ data: false });
  await act(async () => hook.rerender());
  expect(hook.result.current).toBe(false);
  expect(h.rpc).toHaveBeenCalledWith('has_store_permission', { p_tenant: 't', p_perm: 'pdv_manage_design' });
});
it('agrupa alterações, tenta de novo, publica a primeira versão e descarta', async () => {
  open();
  vi.mocked(saveDraft).mockRejectedValueOnce({ message: 'RATE_LIMITED: Aguarde um pouco.' });
  type('A');
  await advance(1000);
  type('B');
  await advance(1499);
  expect(saveDraft).not.toHaveBeenCalled();
  await advance(1);
  expect(screen.getByRole('alert').textContent).toContain('Aguarde');
  click('Tentar de novo');
  await advance();
  expect(screen.getByText('Rascunho salvo')).toBeTruthy();
  vi.mocked(publish).mockResolvedValue({ ...server, version: 2 });
  click('Publicar');
  await advance();
  expect(publish).toHaveBeenCalledWith('t', 1);
  expect(h.toast).toHaveBeenCalledWith(expect.objectContaining({ title: 'Versão 2 publicada' }));
  type('C');
  vi.mocked(discard).mockResolvedValue(server);
  click('Descartar');
  await advance();
  expect(name().value).toBe('');
});
it('preserva edição em conflito de publicação', async () => {
  open();
  type('Minha loja');
  vi.mocked(publish).mockRejectedValue({ message: 'VERSION_CONFLICT: Versão mudou.' });
  vi.mocked(getDesignAdmin).mockResolvedValue({ ...server, version: 3 });
  click('Publicar');
  await advance();
  expect(name().value).toBe('Minha loja');
  expect(getDesignAdmin).toHaveBeenCalled();
});
it('simula o caixa sem carregar catálogo ou capturar F9 e atualiza cores', () => {
  open();
  const doc = (screen.getByTitle('Prévia do caixa') as HTMLIFrameElement).contentDocument!;
  click('Venda');
  expect(doc.body.textContent).toContain('Café coado');
  click('Item atual');
  expect(doc.querySelector('.sale-current')?.textContent).toContain('Croissant');
  expect(doc.querySelector('.sale-saving')?.textContent).toContain('−17%');
  click('Ver produtos');
  expect(doc.querySelector('.sale-grid')).toBeTruthy();
  expect(doc.querySelectorAll('[role=tab]')).toHaveLength(4);
  expect(doc.querySelector('.sale-photo img')).toBeTruthy();
  const dots = [...doc.querySelectorAll<HTMLElement>('.sale-dot')].map(d => d.style.backgroundColor);
  expect(dots).toHaveLength(3);
  expect(new Set(dots).size).toBe(3);
  expect(doc.querySelector<HTMLElement>('.sale-photo')?.style.backgroundColor).not.toBe('var(--pdv-accent)');
  click('Parado');
  fireEvent.keyDown(window, { key: 'F9' });
  expect(doc.querySelector('.sale-grid')).toBeNull();
  click('Cores');
  click('Grafite');
  expect(doc.querySelector('main')?.style.getPropertyValue('--pdv-panel')).toBe('#292931');
  expect(h.operator).not.toHaveBeenCalled();
});
it('abre e fecha o protetor, acelera em 3 s e salva a configuração válida', async () => {
  open();
  click('Tela parada');
  click('15 s');
  click('Ligado');
  click('Ver protetor agora');
  expect(screen.getByRole('dialog')).toBeTruthy();
  fireEvent.keyDown(window, { key: 'Escape' });
  expect(screen.queryByRole('dialog')).toBeNull();
  await advance(3000);
  const doc = (screen.getByTitle('Prévia do caixa') as HTMLIFrameElement).contentDocument!;
  expect(doc.querySelector('.pdv-saver')).toBeTruthy();
  const saved = vi.mocked(saveDraft).mock.calls[0][1];
  expect(saved.overrides.screensaver).toMatchObject({ sound: 'ON', timeout_seconds: 15 });
  expect(documentFor(initial({ ...server, draft: saved }).current)).toBeTruthy();
});
it('valida formato, tamanho e duração antes do envio', async () => {
  expect(await validateFile(new File(['x'], 'a.gif', { type: 'image/gif' }))).toBeTruthy();
  expect(await validateFile({ name: 'a.png', type: 'image/png', size: 5242881 } as File)).toContain('5 MB');
  const video = new File(['x'], 'a.mp4', { type: 'video/mp4' });
  vi.mocked(readMediaDimensions)
    .mockResolvedValueOnce({ durationSeconds: 61 })
    .mockResolvedValueOnce({ durationSeconds: 60 });
  expect(await validateFile(video)).toContain('60 segundos');
  expect(await validateFile(video)).toBeNull();
});
it('respeita o fuso e o intervalo de exibição', () => {
  const now = Date.now();
  const start = new Date(now + 60000).toISOString();
  expect(new Date(local(start)).getTime()).toBeGreaterThan(now);
  expect(
    slides([{ ...row, starts_at: start }, { ...row, ends_at: new Date(now).toISOString() }, row], now),
  ).toHaveLength(1);
});
it('usa as listas devolvidas ao incluir, ordenar e excluir', async () => {
  open([row]);
  click('Tela parada');
  const b = { ...row, id: 'b', title: 'Outra' };
  vi.mocked(mediaRepository.uploadAndPublishCreative).mockResolvedValue({
    assetId: 'asset',
    mediaType: 'IMAGE',
    publicPath: 'foto',
    publicUrl: 'foto',
  });
  vi.mocked(upsertItem).mockResolvedValue({ items: [row, b] });
  fireEvent.change(screen.getByLabelText('Enviar imagem ou vídeo'), {
    target: { files: [new File(['a'], 'foto.jpg', { type: 'image/jpeg' })] },
  });
  await advance();
  vi.mocked(reorder).mockResolvedValue({ items: [b, row] });
  fireEvent.click(screen.getAllByLabelText('Descer')[0]);
  await advance();
  expect(reorder).toHaveBeenCalledWith('t', ['b', 'a']);
  vi.mocked(deleteItem).mockResolvedValue({ items: [row] });
  fireEvent.click(screen.getAllByLabelText('Excluir mídia')[0]);
  await advance();
  expect(deleteItem).toHaveBeenCalledWith('t', 'b');
  expect(screen.queryByText('Outra')).toBeNull();
});
it('limita a lista a dez mídias', () => {
  open(Array.from({ length: 10 }, (_, i) => ({ ...row, id: String(i) })));
  click('Tela parada');
  expect(screen.getByText(/10 de 10/)).toBeTruthy();
  expect(screen.queryByLabelText('Enviar imagem ou vídeo')).toBeNull();
});
it('preserva alterações feitas durante um salvamento lento', async () => {
  open();
  let finish: (s: Admin) => void;
  vi.mocked(saveDraft).mockImplementationOnce(
    () =>
      new Promise((resolve) => {
        finish = resolve;
      }),
  );
  type('Primeiro');
  await advance(1500);
  type('Segundo');
  await act(async () => finish({ ...server, version: 1, draft: vi.mocked(saveDraft).mock.calls[0][1] }));
  expect(name().value).toBe('Segundo');
  await advance(1500);
  expect(vi.mocked(saveDraft).mock.calls[1][1].overrides.brand?.name).toBe('Segundo');
});
it('bloqueia validade invertida e salva horários locais em ISO', async () => {
  open([row]);
  click('Tela parada');
  click('Editar');
  const start = screen.getByLabelText(/Início/);
  const end = screen.getByLabelText(/Fim/);
  fireEvent.change(start, { target: { value: '2027-03-02T12:00' } });
  fireEvent.change(end, { target: { value: '2027-03-02T11:00' } });
  click('Salvar mídia');
  expect(upsertItem).not.toHaveBeenCalled();
  vi.mocked(upsertItem).mockResolvedValue({ items: [row] });
  fireEvent.change(end, { target: { value: '2027-03-02T13:00' } });
  click('Salvar mídia');
  await advance();
  expect(upsertItem).toHaveBeenCalledWith(
    't',
    expect.objectContaining({
      p_starts_at: new Date('2027-03-02T12:00').toISOString(),
      p_ends_at: new Date('2027-03-02T13:00').toISOString(),
    }),
  );
});

it('troca de modelo preserva a marca e as cores, avisa sobre contraste e permite publicar após erro', async () => {
  vi.useFakeTimers();
  vi.stubGlobal('confirm', () => true);
  const brand = { name: 'Café', logo: 'https://example.invalid/logo.svg' };
  const draft = { ...server.published, overrides: { brand, colors: { text: '#ffffff' } } };
  render(<Editor server={{ ...server, draft }} media={[]} tenant={tenant} />);
  expect(screen.getAllByTitle(/^Miniatura/)).toHaveLength(10);
  vi.mocked(saveDraft).mockImplementation(async (_, doc) => ({ ...server, version: 1, draft: doc }));
  click('Neon');
  await advance(1600);
  expect(saveDraft).toHaveBeenCalledWith('t', { ...draft, model_id: 'neon' });
  click('Claro Minimal');
  expect(screen.getByRole('alert').textContent).toContain('contraste');
  click('Usar as cores do modelo');
  vi.mocked(publish).mockRejectedValueOnce(new Error('Falha'));
  click('Publicar');
  await advance();
  const published = { ...server.published, model_id: 'claro' as const, overrides: { brand } };
  expect(saveDraft).toHaveBeenLastCalledWith('t', published);
  vi.mocked(publish).mockResolvedValueOnce({ ...server, published, version: 2 });
  click('Tentar de novo');
  await advance();
  expect(publish).toHaveBeenLastCalledWith('t', 1);
  expect(screen.getByRole('button', { name: 'Claro Minimal' }).getAttribute('aria-pressed')).toBe('true');
});
