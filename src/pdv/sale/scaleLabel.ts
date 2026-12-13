export interface ScaleFormat {
  enabled: boolean;
  prefix: '2' | `2${0|1|2|3|4|5|6|7|8|9}`;
  pluDigits: 4|5|6;
  valueKind: 'WEIGHT'|'PRICE';
  valueDigits: 5|6|7;
}

export const validLayout = (f: ScaleFormat) =>
  /^2\d?$/.test(f.prefix) && f.prefix.length + f.pluDigits + f.valueDigits === 12;

export const normalizePlu = (value: string) => value.replace(/^0+(?=\d)/, '');

export function ean13Valid(code: string) {
  return /^\d{13}$/.test(code) &&
    [...code].reduce((sum, n, i) => sum + Number(n) * (i % 2 ? 3 : 1), 0) % 10 === 0;
}

export class ScaleLabelError extends Error {
  constructor(readonly reason: 'CHECKSUM'|'ZERO', message: string) {
    super(message);
  }
}

export function parseScaleLabel(code: string, fmt: ScaleFormat) {
  if (!fmt.enabled || !validLayout(fmt) || !code.startsWith(fmt.prefix) || !/^\d{13}$/.test(code)) return null;
  if (!ean13Valid(code)) throw new ScaleLabelError('CHECKSUM','Etiqueta inválida (dígito verificador)');
  const end = fmt.prefix.length + fmt.pluDigits;
  const plu = code.slice(fmt.prefix.length, end);
  const value = Number(code.slice(end, -1));
  if (!value) throw new ScaleLabelError('ZERO', fmt.valueKind === 'WEIGHT' ?
    'Peso zerado na etiqueta' : 'Preço zerado na etiqueta');
  return fmt.valueKind === 'WEIGHT' ? { plu, grams: value } : { plu, cents: value };
}
