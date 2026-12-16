import type { CSSProperties } from 'react';
import { classico } from './models/classico';
import type { PdvDesignResolved } from './types';

export function designToCssVars({ colors, shape, type, motion, layout }: PdvDesignResolved) {
  const style: CSSProperties & Record<`--pdv-${string}`, string> = {};
  for (const [key, value] of Object.entries(colors)) {
    if (key !== 'mode') style[`--pdv-${key.replace(/[A-Z]/g, (c) => '-' + c.toLowerCase())}`] = value;
  }
  // A identidade do manifesto chega de forma assíncrona na E8.
  if (colors.accent === classico.colors.accent) style['--pdv-accent'] = 'var(--brand)';
  if (colors.primary === classico.colors.primary)
    style['--pdv-primary'] = 'color-mix(in srgb, var(--pdv-accent) 34%, white)';
  style['--pdv-radius'] = shape.radius + 'px';
  style['--pdv-scale'] = String(type.scale);
  style['--pdv-family'] = ['inherit', 'serif', 'monospace'].includes(type.family) ? type.family : type.family + ', sans-serif';
  style['--pdv-total'] = type.total_size + 'rem';
  style['--pdv-duration'] = motion === 'NONE' ? '0s' : '0.19s';
  style['--pdv-density'] = layout.density === 'COMPACT' ? '6px' : '12px';
  const attributes = Object.fromEntries(
    Object.entries(layout).map(([key, value]) => ['data-pdv-' + key.replaceAll('_', '-'), value]),
  );
  return { style, attributes: { ...attributes, 'data-pdv-mode': colors.mode } };
}
