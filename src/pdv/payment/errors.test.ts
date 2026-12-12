import { expect, it } from 'vitest';
import { PdvError } from '../pdvErrors';
import { paymentError } from './errors';

it('protege a tentativa incerta e oculta detalhes técnicos', () => {
  for (const error of [new Error('timeout'), new PdvError('timeout', 'NETWORK')]) {
    expect(paymentError(error).action).toBe('retry');
    expect(paymentError(error).message).not.toContain('timeout');
  }
  expect(paymentError(new PdvError('Indisponível', 'OUT_OF_STOCK'))).toEqual({action:'cart', message:'Indisponível'});
  expect(paymentError(new PdvError('', 'INVALID_PAYMENT')).action).toBe('edit');
  expect(paymentError(new PdvError('', 'IDEMPOTENCY_CONFLICT')).action).toBe('conflict');
});
