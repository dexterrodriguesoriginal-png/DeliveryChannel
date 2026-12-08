import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { createStaffLoginHandler } from './handler.ts';

Deno.serve(createStaffLoginHandler(createClient, {
  url: Deno.env.get('SUPABASE_URL') ?? '',
  anon: Deno.env.get('SUPABASE_ANON_KEY') ?? '',
  service: Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '',
  ipSalt: Deno.env.get('STAFF_LOGIN_IP_SALT') ?? Deno.env.get('WAITER_LOGIN_IP_SALT') ?? '',
}));
