'use strict';

const { createClient } = require('@supabase/supabase-js');

/**
 * Two kinds of Supabase client:
 *  - admin:   service role, bypasses RLS. Used only for Auth admin calls (staff
 *             invites) and server-side bookkeeping (AI usage log, audit rows).
 *  - forUser: anon key + the caller's JWT, so every query and RPC runs under
 *             the caller's Row Level Security policies.
 */
const PLACEHOLDER = /dummy|your-|placeholder|changeme/i;

/** True when a key looks like a real credential rather than the template value. */
function isRealKey(key) {
  return Boolean(key) && !PLACEHOLDER.test(key);
}

function createSupabaseFactory(config) {
  const options = { auth: { autoRefreshToken: false, persistSession: false } };
  // Without a real service-role key the admin client is absent; only staff
  // invites (and AI usage metering) need it, and they report that clearly.
  const admin = isRealKey(config.SUPABASE_SERVICE_ROLE_KEY)
    ? createClient(config.SUPABASE_URL, config.SUPABASE_SERVICE_ROLE_KEY, options)
    : null;
  // Verifies user access tokens; needs only the public key.
  const authClient = createClient(config.SUPABASE_URL, config.SUPABASE_ANON_KEY, options);

  function forUser(accessToken) {
    return createClient(config.SUPABASE_URL, config.SUPABASE_ANON_KEY, {
      ...options,
      global: { headers: { Authorization: `Bearer ${accessToken}` } },
    });
  }

  return { admin, authClient, forUser };
}

module.exports = { createSupabaseFactory, isRealKey };
