'use strict';

const { openaiTools, runTool } = require('./tools');
const { SYSTEM_PROMPT } = require('./assistant');
const { extractionSchema, OUTPUT_SCHEMA, EXTRACTION_PROMPT } = require('./invoiceExtraction');

/**
 * AI over the OpenAI-compatible Chat Completions API, which the free tiers of
 * Google Gemini and Groq both speak. Plain fetch, no SDK. Every failed call is
 * passed through the spending guard, which switches AI off for good if the
 * provider ever asks for payment.
 */

const MAX_TOOL_ROUNDS = 6;
const TIMEOUT_MS = 60000;

function createOpenAiClient({ baseUrl, apiKey, guard, fetchImpl = fetch }) {
  const url = `${baseUrl.replace(/\/$/, '')}/chat/completions`;
  return {
    async complete(body) {
      guard.check();
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), TIMEOUT_MS);
      let res;
      try {
        res = await fetchImpl(url, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${apiKey}` },
          body: JSON.stringify(body),
          signal: controller.signal,
        });
      } catch (err) {
        throw new Error(err.name === 'AbortError' ? 'The AI service took too long to answer' : 'Could not reach the AI service');
      } finally {
        clearTimeout(timer);
      }
      if (!res.ok) throw guard.classify(res.status, await res.text().catch(() => ''));
      return res.json();
    },
  };
}

const usageOf = (r) => ({ input_tokens: r?.usage?.prompt_tokens ?? 0, output_tokens: r?.usage?.completion_tokens ?? 0 });

function parseArgs(raw) {
  if (raw == null || raw === '') return {};
  if (typeof raw === 'object') return raw;
  try { return JSON.parse(raw); } catch { return { __invalid_json: String(raw).slice(0, 200) }; }
}

/** Tool loop for one question, mirroring the Anthropic version in assistant.js. */
async function askAssistantOpenAI({ client, model, db, ctx, question }) {
  const messages = [
    { role: 'system', content: SYSTEM_PROMPT },
    { role: 'user', content: question },
  ];
  const toolsUsed = [];
  const usage = { input_tokens: 0, output_tokens: 0 };

  for (let round = 0; round <= MAX_TOOL_ROUNDS; round += 1) {
    const response = await client.complete({
      model,
      messages,
      tools: openaiTools(),
      tool_choice: 'auto',
      temperature: 0.2,
      max_tokens: 2000,
    });
    const u = usageOf(response);
    usage.input_tokens += u.input_tokens;
    usage.output_tokens += u.output_tokens;

    const choice = response?.choices?.[0];
    const message = choice?.message;
    if (!message) throw new Error('The AI service returned an empty answer');

    if (choice.finish_reason === 'content_filter') {
      return {
        answer: 'I can only help with this pharmacy\'s stock, purchases and sales. For anything clinical, please consult a registered pharmacist or doctor.',
        toolsUsed, usage, status: 'rejected',
      };
    }

    const calls = message.tool_calls ?? [];
    if (!calls.length) {
      const answer = typeof message.content === 'string'
        ? message.content.trim()
        : (message.content ?? []).map((p) => p.text ?? '').join('\n').trim();
      return {
        answer: answer || 'I could not produce an answer for that question.',
        toolsUsed, usage, status: 'ok', truncated: choice.finish_reason === 'length',
      };
    }

    // Pass the assistant turn back as received, then one tool message per call.
    messages.push({ role: 'assistant', content: message.content ?? '', tool_calls: calls });
    const results = await Promise.all(calls.map(async (call) => {
      const name = call.function?.name;
      toolsUsed.push(name);
      const out = await runTool(db, ctx, name, parseArgs(call.function?.arguments));
      return { role: 'tool', tool_call_id: call.id, content: out.isError ? `Error: ${out.content}` : out.content };
    }));
    messages.push(...results);
  }

  return {
    answer: 'That question needed more lookups than I can run at once. Try asking about one thing at a time.',
    toolsUsed, usage, status: 'error',
  };
}

/** Strip ```json fences some models add around JSON. */
function jsonFrom(text) {
  const t = String(text || '').trim().replace(/^```(?:json)?\s*/i, '').replace(/```$/, '').trim();
  return JSON.parse(t);
}

/** Supplier-invoice reading. Output is a draft the user reviews, as in invoiceExtraction.js. */
async function extractInvoiceOpenAI({ client, model, fileBuffer, mediaType }) {
  const dataUrl = `data:${mediaType};base64,${fileBuffer.toString('base64')}`;
  const response = await client.complete({
    model,
    temperature: 0,
    max_tokens: 8000,
    response_format: { type: 'json_object' },
    messages: [{
      role: 'user',
      content: [
        { type: 'image_url', image_url: { url: dataUrl } },
        { type: 'text', text: `${EXTRACTION_PROMPT}\nReply with one JSON object only, matching this JSON Schema:\n${JSON.stringify(OUTPUT_SCHEMA)}` },
      ],
    }],
  });
  const text = response?.choices?.[0]?.message?.content;
  if (!text) throw new Error('No data was extracted from the invoice');
  let raw;
  try { raw = jsonFrom(typeof text === 'string' ? text : text.map((p) => p.text ?? '').join('')); } catch {
    throw new Error('The extracted data was unreadable. Enter the invoice manually.');
  }
  const parsed = extractionSchema.safeParse(raw);
  if (!parsed.success) throw new Error('The extracted data was incomplete. Enter the invoice manually.');
  return { extraction: parsed.data, usage: usageOf(response) };
}

module.exports = { createOpenAiClient, askAssistantOpenAI, extractInvoiceOpenAI };
