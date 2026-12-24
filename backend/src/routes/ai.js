'use strict';

const { Router } = require('express');
const { z } = require('zod');
const { validate } = require('../middleware/validate');
const { requireMember } = require('../middleware/auth');
const { HttpError, unwrap } = require('../lib/errors');
const { askAssistant } = require('../services/ai/assistant');
const { extractInvoice, buildDraft, MEDIA_TYPES } = require('../services/ai/invoiceExtraction');
const { askAssistantOpenAI, extractInvoiceOpenAI } = require('../services/ai/openaiCompat');
const { AiUnavailableError } = require('../services/ai/provider');

const UNAVAILABLE_STATUS = { AI_BUSY: 429, AI_FREE_LIMIT: 429, AI_BILLING_STOPPED: 503, AI_KEY_INVALID: 502 };
/** Guard/provider states become clear HTTP errors instead of a generic 502. */
const toHttp = (err) => (err instanceof AiUnavailableError
  ? new HttpError(UNAVAILABLE_STATUS[err.code] ?? 503, err.code, err.message)
  : err);

const askSchema = z.object({
  question: z.string().trim().min(3).max(500),
  branch_id: z.string().uuid().nullable().optional(),
});

const invoiceSchema = z.object({
  file_path: z.string().min(5).max(300),
});

const MAX_INVOICE_BYTES = 10 * 1024 * 1024;

/**
 * AI endpoints. The provider key never leaves the server, every data lookup
 * runs with the caller's RLS-scoped client, outputs are suggestions only, and
 * usage metadata (never prompt content) is logged per pharmacy for quotas.
 * `ai` is { kind: 'anthropic'|'openai', label, free, model, visionModel, pdf, client, guard } or null.
 */
function aiRouter({ supabase, config, ai }) {
  const router = Router({ mergeParams: true });
  const staff = requireMember('owner', 'manager', 'pharmacist');

  async function enforceQuota(pharmacyId) {
    if (!supabase.admin) return; // metering needs the service-role key
    const since = new Date(Date.now() - 24 * 3600 * 1000).toISOString();
    const { count, error } = await supabase.admin
      .from('ai_requests').select('id', { count: 'exact', head: true })
      .eq('pharmacy_id', pharmacyId).gte('created_at', since);
    if (error) throw new HttpError(502, 'DATABASE_ERROR', 'Could not check AI usage');
    if (count >= config.AI_DAILY_LIMIT_PER_PHARMACY) {
      throw new HttpError(429, 'AI_QUOTA', 'Daily assistant limit reached for this pharmacy. Try again tomorrow.');
    }
  }

  async function logUsage(req, feature, status, usage) {
    if (!supabase.admin) return;
    await supabase.admin.from('ai_requests').insert({
      pharmacy_id: req.membership.pharmacyId, user_id: req.user.id, feature, status,
      input_tokens: usage?.input_tokens ?? null, output_tokens: usage?.output_tokens ?? null,
    });
  }

  function requireConfigured() {
    if (!ai) {
      throw new HttpError(503, 'AI_NOT_CONFIGURED', 'The assistant is not configured on this server. Add a free GEMINI_API_KEY (or GROQ_API_KEY) to backend/.env and restart.');
    }
    try { ai.guard.check(); } catch (err) { throw toHttp(err); }
  }

  router.get('/status', staff, (_req, res) => {
    const state = ai ? ai.guard.state() : { available: false, reason: 'AI_NOT_CONFIGURED' };
    res.json({
      configured: Boolean(ai) && state.available,
      reason: state.reason,
      provider: ai?.label ?? null,
      free: ai?.free ?? null,
      model: ai?.model ?? null,
      invoice_reading: Boolean(ai?.visionModel),
    });
  });

  router.post('/ask', staff, validate(askSchema), async (req, res, next) => {
    try {
      requireConfigured();
      const { pharmacyId, branchId } = req.membership;
      await enforceQuota(pharmacyId);
      const ask = ai.kind === 'anthropic' ? askAssistant : askAssistantOpenAI;
      const result = await ask({
        client: ai.client, model: ai.model, db: req.db,
        ctx: { pharmacyId, branchId: branchId ?? req.validatedBody.branch_id ?? null },
        question: req.validatedBody.question,
      });
      await logUsage(req, 'assistant', result.status, result.usage);
      res.json({ answer: result.answer, tools_used: [...new Set(result.toolsUsed)], truncated: Boolean(result.truncated) });
    } catch (err) {
      if (req.membership && !(err instanceof HttpError)) await logUsage(req, 'assistant', 'error').catch(() => {});
      next(toHttp(err));
    }
  });

  router.post('/invoice-extract', staff, validate(invoiceSchema), async (req, res, next) => {
    try {
      requireConfigured();
      const { pharmacyId } = req.membership;
      const { file_path } = req.validatedBody;
      if (!file_path.startsWith(`${pharmacyId}/`) || file_path.includes('..')) {
        throw new HttpError(403, 'FORBIDDEN', 'File does not belong to this pharmacy');
      }
      const extension = file_path.split('.').pop().toLowerCase();
      if (!MEDIA_TYPES[extension]) throw new HttpError(400, 'INVALID_INPUT', 'Upload a PDF, PNG, JPG or WEBP invoice');
      if (!ai.visionModel) {
        throw new HttpError(501, 'AI_NO_VISION', `${ai.label} can't read invoice images. Enter the invoice by hand, or use a free Gemini key.`);
      }
      if (extension === 'pdf' && !ai.pdf) {
        throw new HttpError(400, 'INVALID_INPUT', 'This AI provider reads photos only. Upload a JPG or PNG of the invoice.');
      }
      await enforceQuota(pharmacyId);

      // Download with the caller's client so storage RLS decides access.
      const { data: blob, error } = await req.db.storage.from('purchase-invoices').download(file_path);
      if (error || !blob) throw new HttpError(404, 'NOT_FOUND', 'Invoice file not found');
      const buffer = Buffer.from(await blob.arrayBuffer());
      if (buffer.length > MAX_INVOICE_BYTES) throw new HttpError(413, 'PAYLOAD_TOO_LARGE', 'Invoice files must be under 10 MB');

      const { extraction, usage } = ai.kind === 'anthropic'
        ? await extractInvoice({ client: ai.client, model: ai.visionModel, fileBuffer: buffer, extension })
        : await extractInvoiceOpenAI({ client: ai.client, model: ai.visionModel, fileBuffer: buffer, mediaType: MEDIA_TYPES[extension] });
      const products = unwrap(await req.db.from('products').select('id, name').eq('pharmacy_id', pharmacyId).eq('is_archived', false));
      await logUsage(req, 'invoice_ocr', 'ok', usage);
      res.json(buildDraft(extraction, products));
    } catch (err) {
      if (req.membership && !(err instanceof HttpError)) await logUsage(req, 'invoice_ocr', 'error').catch(() => {});
      if (err instanceof AiUnavailableError) return next(toHttp(err));
      if (!(err instanceof HttpError) && err?.message) {
        return next(new HttpError(502, 'AI_FAILED', err.message.slice(0, 200)));
      }
      next(err);
    }
  });

  return router;
}

module.exports = { aiRouter };
