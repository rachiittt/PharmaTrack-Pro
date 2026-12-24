'use strict';

const { loadConfig } = require('./config');
const { createSupabaseFactory } = require('./lib/supabase');
const { createApp } = require('./app');
const { resolveProvider, createGuard } = require('./services/ai/provider');
const { createOpenAiClient } = require('./services/ai/openaiCompat');

let config;
try {
  config = loadConfig();
} catch (err) {
  console.error(`\n${err.message}\n`);
  process.exit(1);
}

const supabase = createSupabaseFactory(config);
// AI: free providers first (Gemini, Groq); Anthropic only if it is the one configured.
const provider = resolveProvider(config);
let ai = null;
if (provider) {
  const guard = createGuard();
  const client = provider.kind === 'anthropic'
    ? new (require('@anthropic-ai/sdk'))({ apiKey: provider.apiKey })
    : createOpenAiClient({ baseUrl: provider.baseUrl, apiKey: provider.apiKey, guard });
  ai = { ...provider, client, guard };
  delete ai.apiKey;
}
const app = createApp({ config, supabase, ai });

const server = app.listen(config.PORT, async () => {
  console.log(`PharmaTrack Pro API listening on :${config.PORT} (${config.NODE_ENV})`);
  console.log(`  CORS origin: ${config.FRONTEND_URL}`);
  console.log(`  AI features: ${ai ? `enabled — ${ai.label}, model ${ai.model}${ai.free ? '' : ' (PAID per token)'}` : 'disabled — add a free GEMINI_API_KEY to enable'}`);
  console.log(`  Staff invites: ${supabase.admin ? 'enabled' : 'disabled — set SUPABASE_SERVICE_ROLE_KEY in backend/.env'}`);
  try {
    const res = await fetch(`${config.SUPABASE_URL}/auth/v1/health`, { headers: { apikey: config.SUPABASE_ANON_KEY } });
    console.log(res.ok ? '  Supabase: connected' : `  Supabase: responded ${res.status} — check SUPABASE_URL and SUPABASE_ANON_KEY`);
  } catch (err) {
    console.log(`  Supabase: NOT reachable — ${err.message}`);
  }
});

server.on('error', (err) => {
  console.error(err.code === 'EADDRINUSE' ? `Port ${config.PORT} is already in use.` : err);
  process.exit(1);
});

for (const signal of ['SIGINT', 'SIGTERM']) {
  process.on(signal, () => server.close(() => process.exit(0)));
}
