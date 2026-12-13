import { it, expect } from 'vitest';
import { decoder, presets } from './protocols';
for (const preset of Object.keys(presets) as (keyof typeof presets)[]) {
  it(preset, () => {
    const read = decoder({ ...presets[preset], preset });
    const bytes = (s: string) => read(new TextEncoder().encode(s));
    const frame = (s: string) => (preset === 'Genérico' ? s + '\r\n' : '\x02' + s + '\x03');
    const f = frame('00350');
    expect(bytes(f)[0].grams).toBe(350);
    expect(bytes(f.slice(0, 2))).toEqual([]);
    expect(bytes(f.slice(2, 4))).toEqual([]);
    expect(bytes(f.slice(4))[0].grams).toBe(350);
    expect(bytes(frame('0,350') + frame('0.350')).map((r) => r.grams)).toEqual([350, 350]);
    for (const s of ['lixo', 'IIIII', 'OL', 'SSSSS', '-350', '00000', 'x'.repeat(300)])
      expect(bytes(frame(s))[0].grams).toBeNull();
    if (preset === 'Genérico') expect(bytes(frame('ST, 0,350 kg'))[0].stable).toBe(true);
  });
}
