import { expect, it } from 'vitest';
import { parseScaleLabel, normalizePlu, ScaleLabelError } from './scaleLabel';

const fmt = { enabled:true, prefix:'2', pluDigits:5, valueKind:'WEIGHT', valueDigits:6 } as const;
it.each([
  ['Toledo Prix','2',5,6,'2001230003500','2001230013974'],
  ['Filizola','20',5,5,'2000123003504','2000123013978'],
  ['Elgin','22',4,6,'2201230003504','2201230013978'],
] as const)('%s em gramas e centavos', (_,prefix,pluDigits,valueDigits,weight,price)=>{
  const format = {...fmt,prefix,pluDigits,valueDigits};
  const plu = '123'.padStart(pluDigits,'0');
  expect(normalizePlu(plu)).toBe('123');
  expect(parseScaleLabel(weight,format)).toEqual({plu,grams:350});
  expect(parseScaleLabel(price,{...format,valueKind:'PRICE'})).toEqual({plu,cents:1397});
});
it('valida apenas etiquetas do formato ativo',()=>{
  for(const code of ['200123000350','20012300035000','3001230003500'])
    expect(parseScaleLabel(code,fmt)).toBeNull();
  expect(parseScaleLabel('2001230003500',{...fmt,enabled:false})).toBeNull();
  expect(()=>parseScaleLabel('2001230003501',fmt)).toThrow(ScaleLabelError);
  expect(()=>parseScaleLabel('2001230000004',fmt)).toThrow('Peso zerado');
});
