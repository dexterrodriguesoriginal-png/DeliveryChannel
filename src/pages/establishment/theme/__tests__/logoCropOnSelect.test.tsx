// @vitest-environment happy-dom
import React from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { act, cleanup, fireEvent, render, waitFor } from '@testing-library/react';

const storage = vi.hoisted(() => ({
  upload: vi.fn(async () => ({ error: null })),
  getPublicUrl: vi.fn((path: string) => ({ data: { publicUrl: `https://cdn.example.com/catalog/${path}` } })),
}));
vi.mock('../../../../lib/supabase', () => ({ supabase: { storage: { from: () => storage } } }));

import { ThemeImageUploader } from '../../../../components/establishment/theme/ThemeImageUploader';
import { LogoIconFramer } from '../../../../components/establishment/theme/LogoIconFramer';
import { panDelta } from '../../../../components/establishment/theme/useFramePanZoom';

const png = (name = 'logo.png', size = 1000, type = 'image/png') => {
  const file = new File(['x'], name, { type });
  Object.defineProperty(file, 'size', { value: size });
  return file;
};
const createURL = vi.fn(() => 'blob:local-logo');
const revokeURL = vi.fn();

beforeEach(() => {
  storage.upload.mockClear();
  storage.getPublicUrl.mockClear();
  createURL.mockClear();
  revokeURL.mockClear();
  Object.assign(URL, { createObjectURL: createURL, revokeObjectURL: revokeURL });
  vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockReturnValue({ drawImage: vi.fn() } as unknown as CanvasRenderingContext2D);
  vi.spyOn(HTMLCanvasElement.prototype, 'toBlob').mockImplementation(function (this: HTMLCanvasElement, cb) { cb(new Blob(['png'], { type: 'image/png' })); });
});
afterEach(() => { cleanup(); vi.restoreAllMocks(); });

function setup(imageType: 'logo' | 'banner' = 'logo', value = '') {
  const onChange = vi.fn();
  const ui = render(<ThemeImageUploader tenantId="loja" imageType={imageType} label="Logo" value={value} onChange={onChange} />);
  const input = ui.container.querySelector('input[type="file"]') as HTMLInputElement;
  return { ui, onChange, input };
}
const loadImage = (ui: ReturnType<typeof render>, w = 1024, h = 512) => {
  const image = ui.getAllByAltText('Prévia circular do ícone').at(-1) as HTMLImageElement;
  Object.defineProperties(image, { naturalWidth: { value: w }, naturalHeight: { value: h } });
  fireEvent.load(image);
  return image;
};

describe('recorte da logo abre ao escolher o arquivo', () => {
  it('abre o diálogo sem enviar nada e Cancelar não envia', () => {
    const { ui, onChange, input } = setup();
    fireEvent.change(input, { target: { files: [png()] } });
    expect(ui.getByRole('dialog', { name: 'Ajuste o ícone do app' })).toBeTruthy();
    expect(ui.getByTestId('logo-icon-framer')).toBeTruthy();
    expect((ui.getByAltText('Prévia circular do ícone') as HTMLImageElement).getAttribute('src')).toBe('blob:local-logo');
    expect(storage.upload).not.toHaveBeenCalled();
    expect(onChange).not.toHaveBeenCalled();
    fireEvent.click(ui.getByRole('button', { name: 'Cancelar' }));
    expect(ui.queryByRole('dialog')).toBeNull();
    expect(storage.upload).not.toHaveBeenCalled();
    expect(onChange).not.toHaveBeenCalled();
    expect(input.value).toBe('');
    expect(revokeURL).toHaveBeenCalledWith('blob:local-logo');
  });

  it('“Usar este recorte” envia só o PNG enquadrado e fecha', async () => {
    const { ui, onChange, input } = setup();
    fireEvent.change(input, { target: { files: [png('original.jpg', 1000, 'image/jpeg')] } });
    loadImage(ui);
    fireEvent.click(ui.getByRole('button', { name: 'Usar este recorte' }));
    await waitFor(() => expect(onChange).toHaveBeenCalledTimes(1));
    expect(storage.upload).toHaveBeenCalledTimes(1);
    const sent = (storage.upload.mock.calls[0] as unknown[])[1] as File;
    expect(sent.name).toBe('icone-enquadrado.png');
    expect(sent.type).toBe('image/png');
    expect(onChange.mock.calls[0][0]).toContain('https://cdn.example.com/catalog/');
    await waitFor(() => expect(ui.queryByRole('dialog')).toBeNull());
    expect(revokeURL).toHaveBeenCalledWith('blob:local-logo');
  });

  it('arquivo inválido mostra o erro e não abre o recorte', () => {
    const { ui, input } = setup();
    fireEvent.change(input, { target: { files: [png('logo.gif', 1000, 'image/gif')] } });
    expect(ui.queryByRole('dialog')).toBeNull();
    expect(ui.getByText(/Formato não suportado/)).toBeTruthy();
    fireEvent.change(input, { target: { files: [png('logo.png', 5 * 1024 * 1024)] } });
    expect(ui.queryByRole('dialog')).toBeNull();
    expect(storage.upload).not.toHaveBeenCalled();
  });

  it('banner continua enviando direto, sem diálogo', async () => {
    const { ui, onChange, input } = setup('banner');
    fireEvent.change(input, { target: { files: [png('capa.png')] } });
    expect(ui.queryByRole('dialog')).toBeNull();
    await waitFor(() => expect(onChange).toHaveBeenCalledTimes(1));
    expect(((storage.upload.mock.calls[0] as unknown[])[1] as File).name).toBe('capa.png');
  });

  it('reenquadrar a logo já enviada continua inline e envia direto', async () => {
    const { ui, onChange } = setup('logo', 'https://cdn.example.com/logo.png');
    fireEvent.click(ui.getByRole('button', { name: 'Recortar e enquadrar ícone' }));
    expect(ui.queryByRole('dialog')).toBeNull();
    loadImage(ui);
    fireEvent.click(ui.getByRole('button', { name: 'Aplicar recorte' }));
    await waitFor(() => expect(onChange).toHaveBeenCalledTimes(1));
    expect(ui.queryByRole('dialog')).toBeNull();
    expect(((storage.upload.mock.calls[0] as unknown[])[1] as File).name).toBe('icone-enquadrado.png');
  });
});

describe('arrastar e zoom na prévia do recorte', () => {
  it('arrasta proporcionalmente, respeita ±100, roda do mouse dá zoom e eixo sem folga não se move', () => {
    const ui = render(<LogoIconFramer source="blob:x" onApply={vi.fn()} />);
    const image = loadImage(ui, 1024, 512);
    const preview = ui.getByTestId('logo-maskable-preview');
    vi.spyOn(preview, 'getBoundingClientRect').mockReturnValue({ width: 240, height: 240, left: 0, top: 0, right: 240, bottom: 240, x: 0, y: 0, toJSON: () => ({}) });
    // zoom 1: largura 512 (sem folga no eixo X) → não move; altura 256 (folga 128) → move.
    fireEvent.pointerDown(preview, { pointerId: 1, clientX: 100, clientY: 100 });
    fireEvent.pointerMove(preview, { pointerId: 1, clientX: 160, clientY: 130 });
    fireEvent.pointerUp(preview, { pointerId: 1 });
    expect(image.style.left).toBe('0%');
    // Entrega 7: o quadro ocupa o círculo inteiro (240 px). dy 30px → 30 * 512/240 = 64 canvas → 64/128*100 = 50%
    const expectedTop = (512 - 256) / 2 + 128 * 0.5;
    expect(image.style.top).toBe(`${expectedTop / 512 * 100}%`);
    fireEvent.pointerDown(preview, { pointerId: 2, clientX: 0, clientY: 0 });
    fireEvent.pointerMove(preview, { pointerId: 2, clientX: 0, clientY: 9000 });
    fireEvent.pointerUp(preview, { pointerId: 2 });
    expect(image.style.top).toBe(`${256 / 512 * 100}%`);
    act(() => { preview.dispatchEvent(new WheelEvent('wheel', { deltaY: -400, cancelable: true })); });
    expect((ui.getByLabelText('Zoom do ícone') as HTMLInputElement).value).not.toBe('1');
    for (let i = 0; i < 20; i++) act(() => { preview.dispatchEvent(new WheelEvent('wheel', { deltaY: -400, cancelable: true })); });
    expect((ui.getByLabelText('Zoom do ícone') as HTMLInputElement).value).toBe('3');
    for (let i = 0; i < 40; i++) act(() => { preview.dispatchEvent(new WheelEvent('wheel', { deltaY: 400, cancelable: true })); });
    expect((ui.getByLabelText('Zoom do ícone') as HTMLInputElement).value).toBe('0.5');
    expect(ui.getByTestId('logo-framer-help').textContent).toContain('Arraste a imagem e use o zoom');
  });
  it('panDelta: sem folga devolve 0', () => {
    expect(panDelta(50, 2, 512, 512)).toBe(0);
    expect(panDelta(32, 2, 768, 512)).toBe(50);
  });
});
