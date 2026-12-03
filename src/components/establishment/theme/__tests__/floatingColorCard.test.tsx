// @vitest-environment happy-dom
import React from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render } from '@testing-library/react';
import { FloatingColorCard, resetFloatingColorCardPosition } from '../FloatingColorCard';

const setViewport = (width: number, height: number) => {
  Object.defineProperty(window, 'innerWidth', { configurable: true, value: width });
  Object.defineProperty(window, 'innerHeight', { configurable: true, value: height });
};
beforeEach(() => { resetFloatingColorCardPosition(); setViewport(1280, 800); });
afterEach(cleanup);

const renderCard = (onClose = vi.fn()) => render(
  <FloatingColorCard id="card" title="Cor X" description="Desc" hex="#123456" onClose={onClose}>
    <div data-testid="picker-body">picker</div>
  </FloatingColorCard>,
);
const pos = (el: HTMLElement) => ({ x: parseFloat(el.style.left), y: parseFloat(el.style.top) });

describe('FloatingColorCard', () => {
  it('arrasta pela alça, fica dentro da janela e o corpo não move o cartão', () => {
    const ui = renderCard();
    const card = ui.getByTestId('floating-color-card');
    expect(card.getAttribute('data-layout')).toBe('floating');
    const handle = ui.getByTestId('floating-color-card-handle');
    const start = pos(card);
    fireEvent.pointerDown(handle, { pointerId: 1, clientX: 500, clientY: 100 });
    fireEvent.pointerMove(handle, { pointerId: 1, clientX: 400, clientY: 160 });
    expect(pos(card)).toEqual({ x: start.x - 100, y: start.y + 60 });
    fireEvent.pointerMove(handle, { pointerId: 1, clientX: -5000, clientY: -5000 });
    expect(pos(card)).toEqual({ x: 8, y: 8 });
    fireEvent.pointerMove(handle, { pointerId: 1, clientX: 50000, clientY: 50000 });
    const far = pos(card);
    expect(far.x).toBeLessThanOrEqual(1280);
    expect(far.y).toBeLessThanOrEqual(800);
    fireEvent.pointerUp(handle, { pointerId: 1 });
    const settled = pos(card);
    fireEvent.pointerDown(ui.getByTestId('picker-body'), { pointerId: 2, clientX: 10, clientY: 10 });
    fireEvent.pointerMove(ui.getByTestId('picker-body'), { pointerId: 2, clientX: 300, clientY: 300 });
    expect(pos(card)).toEqual(settled);
  });

  it('setas movem 16px e Shift+seta 48px; Esc fecha', () => {
    const onClose = vi.fn();
    const ui = renderCard(onClose);
    const card = ui.getByTestId('floating-color-card');
    const handle = ui.getByTestId('floating-color-card-handle');
    fireEvent.pointerDown(handle, { pointerId: 1, clientX: 0, clientY: 0 });
    fireEvent.pointerMove(handle, { pointerId: 1, clientX: -400, clientY: 100 });
    fireEvent.pointerUp(handle, { pointerId: 1 });
    const start = pos(card);
    fireEvent.keyDown(handle, { key: 'ArrowLeft' });
    expect(pos(card).x).toBe(start.x - 16);
    fireEvent.keyDown(handle, { key: 'ArrowDown', shiftKey: true });
    expect(pos(card).y).toBe(start.y + 48);
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(onClose).toHaveBeenCalledTimes(1);
  });

  it('em tela estreita vira folha de base sem arraste', () => {
    setViewport(390, 800);
    const ui = renderCard();
    const card = ui.getByTestId('floating-color-card');
    expect(card.getAttribute('data-layout')).toBe('sheet');
    expect(card.className).toContain('bottom-0');
    expect(card.style.left).toBe('');
    const handle = ui.getByTestId('floating-color-card-handle');
    fireEvent.pointerDown(handle, { pointerId: 1, clientX: 0, clientY: 0 });
    fireEvent.pointerMove(handle, { pointerId: 1, clientX: 100, clientY: 100 });
    expect(card.style.left).toBe('');
    expect(ui.getByRole('button', { name: 'Fechar' })).toBeTruthy();
  });
});
