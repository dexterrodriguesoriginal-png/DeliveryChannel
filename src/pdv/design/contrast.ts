import type { PdvDesignResolved } from './types';
function luminance(hex: string) {
  const channels = [1, 3, 5]
    .map((i) => parseInt(hex.slice(i, i + 2), 16) / 255)
    .map((v) => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4));
  return channels[0] * 0.2126 + channels[1] * 0.7152 + channels[2] * 0.0722;
}
export function contrast(a: string, b: string) {
  const x = luminance(a),
    y = luminance(b);
  return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05);
}
const pairs = [
  ['background', 'text'],
  ['panel', 'text'],
  ['primary', 'primaryText'],
  ['danger', 'dangerText'],
  ['accent', 'accentText'],
  ['card', 'cardText'],
  ['card', 'price'],
] as const;
export function checkContrast({ colors }: PdvDesignResolved) {
  return pairs.filter(([a, b]) => contrast(colors[a], colors[b]) < 4.5);
}
