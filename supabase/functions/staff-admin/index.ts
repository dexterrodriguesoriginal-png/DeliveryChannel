// JWT é verificado com Auth.getUser no handler. A service role só é usada depois de validar OWNER/MANAGER + manage_team.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { createStaffAdminHandler } from './handler.ts';

Deno.serve(createStaffAdminHandler(createClient, {
  url: Deno.env.get('SUPABASE_URL') ?? '',
  anon: Deno.env.get('SUPABASE_ANON_KEY') ?? '',
  service: Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '',
}));
