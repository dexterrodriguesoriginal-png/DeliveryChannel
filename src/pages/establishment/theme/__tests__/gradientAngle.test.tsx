// @vitest-environment happy-dom
import React from 'react';
import { afterEach, describe, it, expect, vi } from 'vitest';
import { cleanup, render, fireEvent } from '@testing-library/react';
import { GradientAngleControl, normalizeAngle, DIRECTION_PRESETS } from '../tabs/GradientAngleControl';
import { themeToTokens, tokensToTheme, formatCssBackground, getSurfaceBackgroundStyle } from '../../../../lib/theme/themeEngine';

afterEach(cleanup);

describe('Ângulo do gradiente', () => {
  it('tem slider 0–360, campo numérico e quatro atalhos nomeados com seta', () => {
    const onChange = vi.fn();
    const ui = render(<GradientAngleControl angle={90} onChange={onChange} />);
    const range = ui.getByTestId('gradient-angle-range') as HTMLInputElement;
    expect(range.min).toBe('0'); expect(range.max).toBe('360'); expect(range.value).toBe('90');
    expect((ui.getByTestId('gradient-angle-input') as HTMLInputElement).value).toBe('90');
    expect(DIRECTION_PRESETS.map(p => [p.label, p.angle])).toEqual([
      ['De cima para baixo', 180], ['Da esquerda para a direita', 90], ['Diagonal para a direita', 135], ['Diagonal para a esquerda', 225],
    ]);
    fireEvent.change(range, { target: { value: '210' } });
    expect(onChange).toHaveBeenLastCalledWith(210);
    fireEvent.change(ui.getByTestId('gradient-angle-input'), { target: { value: '999' } });
    expect(onChange).toHaveBeenLastCalledWith(360);
    const expected: Record<string, number> = { 'top-bottom': 180, 'left-right': 90, 'diagonal-right': 135, 'diagonal-left': 225 };
    for (const [id, angle] of Object.entries(expected)) {
      const button = ui.getByTestId(`gradient-direction-${id}`);
      expect(button.textContent).toContain(DIRECTION_PRESETS.find(p => p.id === id)!.label);
      fireEvent.click(button);
      expect(onChange).toHaveBeenLastCalledWith(angle);
    }
    // Entrega 7: o último atalho clicado fica marcado (o pai do teste não atualiza o ângulo).
    expect(ui.getByTestId('gradient-direction-diagonal-left').getAttribute('aria-pressed')).toBe('true');
    expect(ui.getByTestId('gradient-direction-left-right').getAttribute('aria-pressed')).toBe('false');
    expect(ui.getByTestId('gradient-direction-top-bottom').getAttribute('aria-pressed')).toBe('false');
    expect(ui.getByRole('button', { name: 'Diagonal para a esquerda' })).toBeTruthy();
    expect(ui.queryByTestId('gradient-angle-custom')).toBeNull();
    expect(ui.queryByTestId('gradient-angle-preset-45')).toBeNull();
  });
  it('o atalho escolhido continua marcado ao mexer no slider ou no campo, sem voltar o ângulo', () => {
    function Harness() {
      const [angle, setAngle] = React.useState(135);
      return <><GradientAngleControl angle={angle} onChange={setAngle} /><output data-testid="angle">{angle}</output></>;
    }
    const ui = render(<Harness />);
    expect(ui.getByTestId('gradient-direction-diagonal-right').getAttribute('aria-pressed')).toBe('true');
    fireEvent.click(ui.getByTestId('gradient-direction-top-bottom'));
    expect(ui.getByTestId('angle').textContent).toBe('180');
    fireEvent.change(ui.getByTestId('gradient-angle-range'), { target: { value: '200' } });
    expect(ui.getByTestId('angle').textContent).toBe('200');
    expect((ui.getByTestId('gradient-angle-range') as HTMLInputElement).value).toBe('200');
    expect(ui.getByTestId('gradient-direction-top-bottom').getAttribute('aria-pressed')).toBe('true');
    for (const id of ['left-right', 'diagonal-right', 'diagonal-left']) expect(ui.getByTestId(`gradient-direction-${id}`).getAttribute('aria-pressed')).toBe('false');
    expect(ui.getByTestId('gradient-angle-adjusted').textContent).toBe('De cima para baixo, ajustado para 200°');
    fireEvent.change(ui.getByTestId('gradient-angle-input'), { target: { value: '135' } });
    expect(ui.getByTestId('gradient-direction-top-bottom').getAttribute('aria-pressed')).toBe('true');
    expect(ui.getByTestId('gradient-direction-diagonal-right').getAttribute('aria-pressed')).toBe('false');
    fireEvent.click(ui.getByTestId('gradient-direction-left-right'));
    fireEvent.change(ui.getByTestId('gradient-angle-range'), { target: { value: '60' } });
    expect(ui.getByTestId('gradient-direction-left-right').getAttribute('aria-pressed')).toBe('true');
    expect(ui.getByTestId('gradient-direction-top-bottom').getAttribute('aria-pressed')).toBe('false');
    expect(ui.getByTestId('angle').textContent).toBe('60');
  });
  it('ângulo salvo fora dos atalhos não marca nenhum e mostra o valor personalizado', () => {
    const onChange = vi.fn();
    const ui = render(<GradientAngleControl angle={45} onChange={onChange} />);
    for (const p of DIRECTION_PRESETS) expect(ui.getByTestId(`gradient-direction-${p.id}`).getAttribute('aria-pressed')).toBe('false');
    expect(ui.getByTestId('gradient-angle-custom').textContent).toBe('Ângulo personalizado: 45°');
    expect(onChange).not.toHaveBeenCalled();
  });
  it('normaliza valores inválidos', () => {
    expect(normalizeAngle('abc', 135)).toBe(135);
    expect(normalizeAngle(-5)).toBe(0);
    expect(normalizeAngle(44.6)).toBe(45);
  });
  it('ida e volta: salvar e recarregar mantém o ângulo e o app aplica no CSS', () => {
    const tokens = themeToTokens({ primaryColor: '#7c3aed' });
    tokens.backgrounds.general = { ...tokens.backgrounds.general, type: 'gradient-linear', gradientColors: ['#faf5ff', '#ede9fe'], gradientStops: 2, angle: 222 };
    const saved = JSON.parse(JSON.stringify(tokensToTheme(tokens, {} as any)));
    const reloaded = themeToTokens(saved);
    expect(reloaded.backgrounds.general.angle).toBe(222);
    expect(formatCssBackground(reloaded.backgrounds.general)).toContain('222deg');
    const style = getSurfaceBackgroundStyle(reloaded.backgrounds.general, '#faf5ff') as Record<string, string>;
    expect(JSON.stringify(style)).toContain('222deg');
  });
});
