// @vitest-environment happy-dom
import React from 'react';
import { it, expect, afterEach } from 'vitest';
import { cleanup, render, fireEvent } from '@testing-library/react';
import { Bar, Line, Donut, Sparkline } from './SalesCharts';
afterEach(cleanup);
for (const Chart of [Bar, Line, Donut, Sparkline])
  it(Chart.name + ' handles edge cases and keyboard', () => {
    const element = (v: number[]) => (
      <Chart
        label="Teste"
        points={v.map((value, i) => ({ name: 'Dia ' + i, value }))}
      />
    );
    const view = render(element([]));
    view.getByText('Sem movimento');
    for (const v of [[0], [-3, 0, 1], Array(366).fill(0)]) {
      view.rerender(element(v));
      expect(view.container.innerHTML).not.toMatch(/NaN|Infinity/);
    }
    const svg = view.getByRole('img', { name: /Teste/ });
    fireEvent.focus(svg);
    fireEvent.keyDown(svg, { key: 'ArrowRight' });
    view.getByText(/Dia 1 ·/);
  });
