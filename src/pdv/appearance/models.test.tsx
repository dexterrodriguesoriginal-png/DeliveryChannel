// @vitest-environment happy-dom
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, it, expect, vi } from 'vitest';
import type { Tenant } from '../../types';
import { models } from '../design/models';
import { PdvPreview } from './PdvPreview';
const tenant = { id: 't', name: 'Loja', theme: { primaryColor: '#334455' } } as Tenant;
afterEach(() => {
  cleanup();
  vi.useRealTimers();
});
it.each(Object.entries(models))('%s em três dispositivos e quatro estados', (_, d) => {
  vi.useFakeTimers();
  render(<PdvPreview tenant={tenant} d={d} items={[]} idle />);
  const doc = (screen.getByTitle('Prévia do caixa') as HTMLIFrameElement).contentDocument!;
  const click = (name: string) => fireEvent.click(screen.getByRole('button', { name }));
  const root = doc.querySelector('main')!;
  const tokens = root.style.cssText;
  const states = [];
  for (const device of ['Desktop', 'Tablet', 'Celular']) {
    click(device);
    for (const mode of ['Venda', 'Item atual', 'Ver produtos', 'Parado']) {
      click(mode);
      if (mode === 'Parado') act(() => vi.advanceTimersByTime(3100));
      expect(root.style.cssText).toBe(tokens);
      const slots = [
        ...doc.querySelectorAll(
          '.sale-current,.sale-grid,.sale-order,.pdv-saver,.phone-total,.sale-logo,.order-toggle',
        ),
      ].map((el) => el.className);
      states.push(
        [device, mode, doc.querySelector('.sale')?.getAttribute('data-pdv-layout'), ...slots].join(' / '),
      );
    }
  }
  expect({ tokens, states }).toMatchSnapshot();
});
