import { describe, expect, it } from 'vitest';
import { hasAuthCallbackParams } from '../authCallback';

describe('hasAuthCallbackParams', () => {
  it('reconhece o retorno do login: ?code= e #access_token=', () => {
    expect(hasAuthCallbackParams({ search: '?code=abc123', hash: '' })).toBe(true);
    expect(hasAuthCallbackParams({ search: '', hash: '#access_token=x&refresh_token=y&type=magiclink' })).toBe(true);
    expect(hasAuthCallbackParams({ search: '?foo=1&code=abc', hash: '#/painel' })).toBe(true);
  });

  it('NÃO trata "error_code=" do retorno com erro como login (causa do pisca-pisca da prévia)', () => {
    expect(hasAuthCallbackParams({
      search: '?error=invalid_request&error_code=bad_oauth_state&error_description=OAuth+state+has+expired', hash: '',
    })).toBe(false);
    expect(hasAuthCallbackParams({ search: '', hash: '#error=access_denied&error_code=otp_expired&error_description=x' })).toBe(false);
  });

  it('não confunde parâmetros parecidos nem URLs comuns', () => {
    expect(hasAuthCallbackParams({ search: '?promo_code=1&zipcode=2', hash: '' })).toBe(false);
    expect(hasAuthCallbackParams({ search: '?preview=1', hash: '' })).toBe(false);
    expect(hasAuthCallbackParams({ search: '', hash: '#/painel/design' })).toBe(false);
    expect(hasAuthCallbackParams(null)).toBe(false);
    expect(hasAuthCallbackParams({})).toBe(false);
  });
});
