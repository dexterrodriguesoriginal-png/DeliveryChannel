/**
 * A URL atual é um retorno de login (OAuth/magic link) que o Supabase ainda precisa consumir?
 *
 * Só conta o parâmetro `code` de verdade e o `access_token` do fragmento. Antes o app usava
 * `search.includes('code=')`, que também casa com `error_code=bad_oauth_state` do retorno do Google com
 * erro: o painel passava a achar que estava confirmando um login, repetia a confirmação a cada SIGNED_IN
 * (inclusive os emitidos pelo iframe da prévia), ligava o loading global e desmontava o painel em loop.
 */
export function hasAuthCallbackParams(loc: { search?: string; hash?: string } | null | undefined): boolean {
  if (!loc) return false;
  try {
    const search = new URLSearchParams(loc.search || '');
    if (search.has('error') || search.has('error_code')) return false;
    if (search.has('code')) return true;
    const hash = new URLSearchParams((loc.hash || '').replace(/^#/, ''));
    if (hash.has('error') || hash.has('error_code')) return false;
    return hash.has('access_token');
  } catch {
    return false;
  }
}
