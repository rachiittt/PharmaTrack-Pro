'use strict';

/**
 * Chooses the AI provider from configuration and wraps it with a spending
 * guard.
 *
 * Free providers come first: Gemini (Google AI Studio free tier) and Groq both
 * offer OpenAI-compatible APIs with a free allowance and no card on file.
 * Anthropic is used only when it is the only key present or AI_PROVIDER says so.
 *
 * The guard enforces "never pay": if a provider ever answers that payment,
 * billing or credit is required, AI is switched off for the life of the
 * process and is NOT re-enabled automatically — an operator must restart the
 * server on purpose. When a free daily allowance runs out, AI pauses for an
 * hour and then tries again.
 */

const PRESETS = {
  gemini: {
    label: 'Google Gemini (free tier)',
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
    model: 'gemini-flash-latest',
    vision: true, // images and PDFs
    pdf: true,
    free: true,
  },
  groq: {
    label: 'Groq (free tier)',
    baseUrl: 'https://api.groq.com/openai/v1',
    model: 'openai/gpt-oss-120b',
    vision: false, // set AI_VISION_MODEL to a Groq vision model to read invoice photos
    pdf: false,
    free: true,
  },
  openai: {
    label: 'OpenAI-compatible endpoint',
    baseUrl: null,
    model: null,
    vision: false,
    pdf: false,
    free: false,
  },
  anthropic: {
    label: 'Anthropic Claude (paid per token)',
    model: 'claude-opus-5-5',
    vision: true,
    pdf: true,
    free: false,
  },
};

/** Which provider the configuration selects, or null when AI is off. */
function resolveProvider(config) {
  const keyFor = {
    gemini: config.GEMINI_API_KEY,
    groq: config.GROQ_API_KEY,
    openai: config.AI_API_KEY,
    anthropic: config.ANTHROPIC_API_KEY,
  };
  const name = config.AI_PROVIDER
    ?? ['gemini', 'groq', 'openai', 'anthropic'].find((p) => keyFor[p] && (p !== 'openai' || config.AI_BASE_URL));
  if (!name || !keyFor[name]) return null;
  const preset = PRESETS[name];
  const baseUrl = name === 'openai' ? config.AI_BASE_URL : preset.baseUrl;
  const model = config.AI_MODEL ?? preset.model;
  if ((name === 'openai' && !baseUrl) || !model) return null;
  const visionModel = config.AI_VISION_MODEL ?? (preset.vision ? model : null);
  return {
    name,
    kind: name === 'anthropic' ? 'anthropic' : 'openai',
    label: preset.label,
    free: preset.free,
    apiKey: keyFor[name],
    baseUrl,
    model,
    visionModel,
    pdf: preset.pdf && visionModel === model,
  };
}

/** Thrown when the guard has AI switched off or paused. */
class AiUnavailableError extends Error {
  constructor(code, message) {
    super(message);
    this.code = code;
  }
}

const BILLING = /payment required|billing|insufficient[_ ](credit|balance|funds)|credit balance|prepaid|add (a )?payment|upgrade your plan|purchase credits/i;
const DAILY = /per[_ ]day|daily|RESOURCE_EXHAUSTED|exceeded your current quota|tokens per day|requests per day/i;

/**
 * Remembers whether the provider asked for money (permanent stop) or ran out
 * of its free allowance (temporary pause). One guard per server process.
 */
function createGuard({ now = () => Date.now() } = {}) {
  let stopped = null; // { code, message } — never cleared without a restart
  let pausedUntil = 0;
  let pauseMessage = null;

  return {
    /** Throws if AI must not be called right now. */
    check() {
      if (stopped) throw new AiUnavailableError(stopped.code, stopped.message);
      if (now() < pausedUntil) throw new AiUnavailableError('AI_FREE_LIMIT', pauseMessage);
    },
    /** Classify a failed provider response; returns the error to throw. */
    classify(status, bodyText) {
      const text = String(bodyText || '');
      // Rate limits first: free-tier quota errors often say "check your plan and
      // billing details", but they only mean "wait", not "pay".
      if (status === 429 && DAILY.test(text)) {
        pausedUntil = now() + 60 * 60 * 1000;
        pauseMessage = 'Today\'s free AI allowance is used up. The assistant will try again later; everything else keeps working.';
        return new AiUnavailableError('AI_FREE_LIMIT', pauseMessage);
      }
      if (status === 429) {
        return new AiUnavailableError('AI_BUSY', 'The free AI service is busy. Wait a minute and ask again.');
      }
      if (status === 402 || BILLING.test(text)) {
        stopped = {
          code: 'AI_BILLING_STOPPED',
          message: 'The AI provider asked for payment, so the assistant has been switched off and will stay off. '
            + 'No charge was made. Restart the server only if you have decided to pay for AI.',
        };
        return new AiUnavailableError(stopped.code, stopped.message);
      }
      if (status === 401 || status === 403) {
        return new AiUnavailableError('AI_KEY_INVALID', 'The AI key was rejected. Check the key in backend/.env.');
      }
      return new Error(`AI provider error (${status})`);
    },
    state() {
      if (stopped) return { available: false, reason: stopped.code };
      if (now() < pausedUntil) return { available: false, reason: 'AI_FREE_LIMIT', until: new Date(pausedUntil).toISOString() };
      return { available: true, reason: null };
    },
  };
}

module.exports = { resolveProvider, createGuard, AiUnavailableError, PRESETS };
