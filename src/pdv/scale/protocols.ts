export type ScaleReading = { grams: number | null; stable: boolean | null; flags: string[]; raw: string };
export type Format = {
  command: string;
  delimiter: 'STX/ETX' | 'CR/LF' | 'CR' | 'LF';
  decimals: number;
  unit: 'kg' | 'g';
};
const request: Format = { command: '05', delimiter: 'STX/ETX', decimals: 3, unit: 'kg' };
// Todos a homologar. Variantes numéricas simples, sem supor estabilidade pelo modelo.
export const presets = {
  'Toledo (Prix)': request,
  Filizola: { ...request },
  'Elgin (DP)': { ...request },
  Genérico: { ...request, command: '', delimiter: 'CR/LF' },
} satisfies Record<string, Format>;
export type Protocol = Format & { preset: keyof typeof presets };
function parse(raw: string, p: Protocol): ScaleReading {
  const s = raw.replace(/^\x02|\x03$|[\r\n]$/g, '').trim();
  const bad = (reason: string) => ({ raw, grams: null, stable: false, flags: [reason] });
  if (/OL\b|SSSS|OVER/i.test(s)) return bad('Sobrecarga');
  if (/IIII/i.test(s)) return bad('Instável');
  if (/NNNN|-\s*\d/.test(s)) return bad('Negativo');
  const generic = p.preset === 'Genérico';
  const token = s.match(generic ? /\d+(?:[.,]\d+)?/ : /^\+?\d+(?:[.,]\d+)?$/)?.[0];
  if (!token) return bad('Formato inválido');
  const value = Number(token.replace(',', '.')) / (/[.,]/.test(token) ? 1 : 10 ** p.decimals);
  const grams = Math.round(value * (p.unit === 'kg' ? 1000 : 1));
  if (!grams) return bad('Zero');
  if (grams > 9999999) return bad('Fora da faixa');
  const stable = generic && /^US\b/i.test(s) ? false : generic && /^ST\b/i.test(s) ? true : null;
  return { raw, grams, stable, flags: [] };
}
export function decoder(p: Protocol) {
  const framed = p.delimiter === 'STX/ETX';
  let buffer = '',
    discard = false;
  return (bytes: Uint8Array) => {
    const frames: ScaleReading[] = [];
    for (const byte of bytes) {
      if (framed && byte === 2) {
        buffer = '\x02';
        continue;
      }
      if (framed && !buffer) continue;
      const end = framed
        ? byte === 3
        : (byte === 13 && p.delimiter !== 'LF') || (byte === 10 && p.delimiter !== 'CR');
      if (!discard && (buffer || !end)) buffer += String.fromCharCode(byte);
      if (buffer.length > 256) {
        frames.push({ raw: buffer, grams: null, stable: false, flags: ['Quadro longo'] });
        buffer = '';
        discard = !framed;
      }
      if (end) {
        if (buffer) frames.push(parse(buffer, p));
        buffer = '';
        discard = false;
      }
    }
    return frames;
  };
}
