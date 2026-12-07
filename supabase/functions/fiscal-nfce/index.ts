// JWT validado no handler com Auth.getUser (inclui chaves ES256). O service_role só é usado depois da checagem de papel.
// Segredo opcional FISCAL_CREDENTIALS_KEY (64 hex). Sem ele, usa o segredo 'fiscal_credentials_key' do Supabase Vault.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { createFiscalHandler } from './handler.ts';

Deno.serve(createFiscalHandler(createClient, {
  url: Deno.env.get('SUPABASE_URL') ?? '',
  anon: Deno.env.get('SUPABASE_ANON_KEY') ?? '',
  service: Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '',
  credentialsKey: Deno.env.get('FISCAL_CREDENTIALS_KEY') ?? undefined,
}));
