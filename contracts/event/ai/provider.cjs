'use strict';
// OpenAI-compatible provider client with function tools.
// AI_API_STYLE=responses uses POST {AI_BASE_URL}/responses; AI_API_STYLE=chat uses POST {AI_BASE_URL}/chat/completions.
// Credentials come from the environment only and are never logged.

const MAX_TOOL_ROUNDS = 3;

class ProviderError extends Error {
  constructor(reason, detail) {
    super('AI provider ' + reason);
    this.reason = reason;
    this.detail = detail;
  }
}

function providerFromEnv(env = process.env) {
  const baseUrl = String(env.AI_BASE_URL || '').trim().replace(/\/+$/, '');
  const model = String(env.AI_MODEL || '').trim();
  const apiKey = String(env.AI_API_KEY || '').trim();
  const style = String(env.AI_API_STYLE || 'responses').trim().toLowerCase();
  if (!baseUrl || !model) return null;
  const url = URL.parse(baseUrl);
  if (!url || !['https:', 'http:'].includes(url.protocol)) return null;
  if (!['responses', 'chat'].includes(style)) return null;
  const timeoutMs = Math.max(1000, Number(env.AI_TIMEOUT_MS) || 15000);
  return createProvider({ baseUrl, model, apiKey, style, timeoutMs });
}

function createProvider({ baseUrl, model, apiKey, style, timeoutMs, fetchImpl = fetch }) {
  async function post(path, payload, signal) {
    let response;
    try {
      response = await fetchImpl(baseUrl + path, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', ...(apiKey ? { Authorization: 'Bearer ' + apiKey } : {}) },
        body: JSON.stringify(payload),
        signal
      });
    } catch (error) {
      throw new ProviderError(error?.name === 'TimeoutError' || error?.name === 'AbortError' ? 'timeout' : 'unreachable');
    }
    if (!response.ok) throw new ProviderError('http_' + response.status);
    try {
      return await response.json();
    } catch {
      throw new ProviderError('bad_json');
    }
  }

  const parseArgs = raw => {
    try { return raw ? JSON.parse(raw) : {}; } catch { return {}; }
  };

  async function runResponses({ system, messages, tools, executeTool, signal }) {
    const input = messages.map(m => ({ role: m.role, content: m.content }));
    const toolDefs = tools.map(t => ({ type: 'function', name: t.name, description: t.description, parameters: t.parameters }));
    const used = [];
    for (let round = 0; round <= MAX_TOOL_ROUNDS; round++) {
      const body = await post('/responses', {
        model, instructions: system, input, store: false,
        ...(toolDefs.length && round < MAX_TOOL_ROUNDS ? { tools: toolDefs } : {})
      }, signal);
      const output = Array.isArray(body.output) ? body.output : [];
      const calls = output.filter(item => item.type === 'function_call');
      if (!calls.length) {
        const text = typeof body.output_text === 'string' ? body.output_text
          : output.filter(item => item.type === 'message')
            .flatMap(item => item.content || []).filter(c => c.type === 'output_text').map(c => c.text).join('\n');
        return { text, toolCalls: used, id: body.id };
      }
      for (const item of output) input.push(item);
      for (const call of calls) {
        used.push(call.name);
        const result = await executeTool(call.name, parseArgs(call.arguments));
        input.push({ type: 'function_call_output', call_id: call.call_id, output: JSON.stringify(result) });
      }
    }
    throw new ProviderError('tool_loop');
  }

  async function runChat({ system, messages, tools, executeTool, signal }) {
    const history = [{ role: 'system', content: system }, ...messages.map(m => ({ role: m.role, content: m.content }))];
    const toolDefs = tools.map(t => ({ type: 'function', function: { name: t.name, description: t.description, parameters: t.parameters } }));
    const used = [];
    for (let round = 0; round <= MAX_TOOL_ROUNDS; round++) {
      const body = await post('/chat/completions', {
        model, messages: history,
        ...(toolDefs.length && round < MAX_TOOL_ROUNDS ? { tools: toolDefs } : {})
      }, signal);
      const message = body.choices?.[0]?.message;
      if (!message) throw new ProviderError('bad_shape');
      const calls = Array.isArray(message.tool_calls) ? message.tool_calls : [];
      if (!calls.length) return { text: message.content || '', toolCalls: used, id: body.id };
      history.push({ role: 'assistant', content: message.content || null, tool_calls: calls });
      for (const call of calls) {
        used.push(call.function?.name);
        const result = await executeTool(call.function?.name, parseArgs(call.function?.arguments));
        history.push({ role: 'tool', tool_call_id: call.id, content: JSON.stringify(result) });
      }
    }
    throw new ProviderError('tool_loop');
  }

  return {
    name: style === 'chat' ? 'openai-chat' : 'openai-responses',
    model,
    timeoutMs,
    async run(request) {
      const signal = AbortSignal.timeout(timeoutMs);
      const result = await (style === 'chat' ? runChat : runResponses)({ ...request, signal });
      if (!String(result.text || '').trim()) throw new ProviderError('empty_reply');
      return result;
    }
  };
}

module.exports = { providerFromEnv, createProvider, ProviderError };
