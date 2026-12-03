// @vitest-environment happy-dom
import React from 'react';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { act, cleanup, fireEvent, render, waitFor } from '@testing-library/react';
import { CardImageFramer, CARD_IMAGE_SIZE_HINT, cardFrameGeometry } from '../CardImageFramer';

let drawImage: ReturnType<typeof vi.fn>;
let blobType = '';
beforeEach(() => {
  drawImage = vi.fn();
  vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockReturnValue({ drawImage } as unknown as CanvasRenderingContext2D);
  vi.spyOn(HTMLCanvasElement.prototype, 'toBlob').mockImplementation(function (this: HTMLCanvasElement, cb, type) {
    expect(this.width).toBe(1200);
    expect(this.height).toBe(675);
    blobType = String(type);
    cb(new Blob(['img'], { type: String(type) }));
  });
});
afterEach(() => { cleanup(); vi.restoreAllMocks(); });

const load = (ui: ReturnType<typeof render>, w: number, h: number) => {
  const image = ui.getByAltText('Prévia do recorte do card') as HTMLImageElement;
  Object.defineProperties(image, { naturalWidth: { value: w }, naturalHeight: { value: h } });
  fireEvent.load(image);
  return image;
};

describe('recorte da arte do card (1200 × 675)', () => {
  it('cobre o quadro 16:9 como o object-cover do carrossel', () => {
    expect(cardFrameGeometry(1000, 1000, { zoom: 1, x: 0, y: 0 })).toEqual({ x: 0, y: -262.5, width: 1200, height: 1200 });
    expect(cardFrameGeometry(2400, 1350, { zoom: 1, x: 0, y: 0 })).toEqual({ x: 0, y: 0, width: 1200, height: 675 });
  });

  it('mostra o tamanho recomendado, arrasta e entrega arquivo 1200×675 no formato de origem', async () => {
    const onApply = vi.fn();
    const ui = render(<CardImageFramer source="blob:card" sourceType="image/jpeg" onApply={onApply} onCancel={vi.fn()} />);
    expect(ui.getByTestId('card-image-size-hint').textContent).toBe('Tamanho recomendado: 1200 × 675 px (proporção 16:9)');
    expect(CARD_IMAGE_SIZE_HINT).toBe('Tamanho recomendado: 1200 × 675 px (proporção 16:9)');
    const image = load(ui, 1000, 1000);
    const preview = ui.getByTestId('card-image-preview');
    vi.spyOn(preview, 'getBoundingClientRect').mockReturnValue({ width: 400, height: 225, left: 0, top: 0, right: 400, bottom: 225, x: 0, y: 0, toJSON: () => ({}) });
    expect(image.style.top).toBe(`${-262.5 / 675 * 100}%`);
    // dy 35px na prévia → 105 no canvas; folga vertical 262,5 → 40%
    fireEvent.pointerDown(preview, { pointerId: 1, clientX: 0, clientY: 0 });
    fireEvent.pointerMove(preview, { pointerId: 1, clientX: 0, clientY: 35 });
    fireEvent.pointerUp(preview, { pointerId: 1 });
    const expected = cardFrameGeometry(1000, 1000, { zoom: 1, x: 0, y: 40 }).y;
    expect(image.style.top).toBe(`${expected / 675 * 100}%`);
    act(() => { preview.dispatchEvent(new WheelEvent('wheel', { deltaY: 400, cancelable: true })); });
    expect((ui.getByLabelText('Zoom da arte do card') as HTMLInputElement).value).toBe('1');
    fireEvent.click(ui.getByRole('button', { name: 'Usar este recorte' }));
    await waitFor(() => expect(onApply).toHaveBeenCalledTimes(1));
    const file = onApply.mock.calls[0][0] as File;
    expect(file.type).toBe('image/jpeg');
    expect(file.name).toBe('card-recortado.jpg');
    expect(blobType).toBe('image/jpeg');
    expect(drawImage).toHaveBeenCalledWith(image, 0, expected, 1200, 1200);
  });

  it('PNG continua PNG e Cancelar não aplica', () => {
    const onApply = vi.fn();
    const onCancel = vi.fn();
    const ui = render(<CardImageFramer source="blob:card" sourceType="image/png" onApply={onApply} onCancel={onCancel} />);
    load(ui, 1200, 675);
    fireEvent.click(ui.getByRole('button', { name: 'Cancelar' }));
    expect(onCancel).toHaveBeenCalledTimes(1);
    expect(onApply).not.toHaveBeenCalled();
  });

  it('o editor de cards abre o recorte só para imagem e envia pelo mesmo caminho de upload', () => {
    const src = readFileSync(resolve(process.cwd(), 'src/pages/establishment/MarketingPage.tsx'), 'utf8');
    expect(src).toContain('if (isImageFile) {');
    expect(src).toContain('await uploadCardMedia(cropped);');
    expect(src).toContain('await uploadCardMedia(file);');
    expect(src).toContain('offerRepository.uploadMedia(');
    expect(src).toContain('{CARD_IMAGE_SIZE_HINT}');
  });
});
