// HTTP routes owned by P3. handle() returns { status, body, headers? }, or null when the path is not one of ours
// so contracts/starter-server.cjs keeps serving its own starter endpoints.
const { error } = require('./service');

const AI_UNAVAILABLE = () => error(503, 'AI_UNAVAILABLE', 'ผู้ช่วย AI ยังไม่พร้อมใช้งาน ลองใหม่อีกครั้งในอีกสักครู่');
const BAD_JSON = () => error(400, 'VALIDATION', 'ข้อมูลที่ส่งมาอ่านไม่ได้');
const seg = value => { try { return decodeURIComponent(value); } catch { return undefined; } };

function createRoutes({ service, getChat, sources }) {
  const routes = [];
  const add = (method, pattern, handler) => routes.push({ method, pattern, handler });

  const needBody = async ctx => { const body = await ctx.readBody(); return body === null ? null : body ?? {}; };
  const withBody = fn => async ctx => { const body = await needBody(ctx); return body === null ? BAD_JSON() : fn(ctx, body); };

  add('GET', /^\/v1\/me\/consents$/, ctx => service.getConsents(ctx.device));
  add('POST', /^\/v1\/me\/consents$/, withBody((ctx, body) => service.postConsent(ctx.device, body)));
  add('DELETE', /^\/v1\/me$/, ctx => service.deleteMe(ctx.device));
  add('GET', /^\/v1\/me\/profile$/, ctx => service.getProfile(ctx.device));
  add('PUT', /^\/v1\/me\/profile$/, withBody((ctx, body) => service.putProfile(ctx.device, body)));
  add('GET', /^\/v1\/me\/facts$/, ctx => service.getFacts(ctx.device));
  add('PATCH', /^\/v1\/me\/facts$/, withBody((ctx, body) => service.patchFacts(ctx.device, body)));
  add('GET', /^\/v1\/me\/settings$/, ctx => service.getSettings(ctx.device));
  add('PATCH', /^\/v1\/me\/settings$/, withBody((ctx, body) => service.patchSettings(ctx.device, body)));
  add('GET', /^\/v1\/me\/memory$/, ctx => service.listMemory(ctx.device));
  add('POST', /^\/v1\/me\/memory$/, withBody((ctx, body) => service.addMemory(ctx.device, body)));
  add('DELETE', /^\/v1\/me\/memory\/([^/]+)$/, (ctx, m) => service.deleteMemory(ctx.device, seg(m[1])));
  add('GET', /^\/v1\/me\/export$/, ctx => service.exportMe(ctx.device));
  add('GET', /^\/v1\/me\/gov-link$/, ctx => service.getGovLink(ctx.device));
  add('POST', /^\/v1\/me\/gov-link$/, ctx => service.startGovLink(ctx.device));
  add('DELETE', /^\/v1\/me\/gov-link$/, ctx => service.deleteGovLink(ctx.device));
  add('POST', /^\/v1\/me\/gov-link\/callback$/, withBody((ctx, body) => service.finishGovLink(ctx.device, body)));

  add('GET', /^\/v1\/money$/, ctx => service.moneyOverview(ctx.device));
  add('GET', /^\/v1\/money\/([^/]+)$/, (ctx, m) => service.moneyRoute(ctx.device, seg(m[1])));
  add('PATCH', /^\/v1\/money\/([^/]+)$/, async (ctx, m) => {
    const body = await needBody(ctx);
    return body === null ? BAD_JSON() : service.patchMoneyRoute(ctx.device, seg(m[1]), body);
  });

  add('GET', /^\/v1\/tasks$/, ctx => service.listTasks(ctx.device, ctx.url.searchParams.get('status') || undefined));
  add('POST', /^\/v1\/tasks$/, withBody((ctx, body) => service.createTask(ctx.device, body)));
  add('GET', /^\/v1\/tasks\/([^/]+)$/, (ctx, m) => service.getTask(ctx.device, seg(m[1])));
  add('DELETE', /^\/v1\/tasks\/([^/]+)$/, (ctx, m) => service.deleteTask(ctx.device, seg(m[1])));
  add('GET', /^\/v1\/tasks\/([^/]+)\/events$/, (ctx, m) => service.listTaskEvents(ctx.device, seg(m[1])));
  add('POST', /^\/v1\/tasks\/([^/]+)\/events$/, async (ctx, m) => {
    const body = await needBody(ctx);
    return body === null ? BAD_JSON() : service.createTaskEvent(ctx.device, seg(m[1]), body, ctx.headers['idempotency-key'] || undefined);
  });

  add('GET', /^\/v1\/demo\/personas\/([^/]+)$/, (ctx, m) => service.previewPersona(seg(m[1])));
  add('POST', /^\/v1\/demo\/personas\/([^/]+)$/, (ctx, m) => service.loadPersona(ctx.device, seg(m[1]), ctx.url.searchParams.get('keepPlans') === 'true'));
  add('GET', /^\/v1\/sources$/, () => ({ status: 200, body: { items: sources() } }));

  // Chat seam: parse HTTP here, the conversation logic is createChat(ports) from contracts/event/ai/chat.cjs.
  const chatRoute = (pick) => async (ctx, m) => {
    const chat = getChat();
    if (!chat) return AI_UNAVAILABLE();
    const body = await needBody(ctx);
    if (body === null) return BAD_JSON();
    const out = await pick(chat, ctx, m, body);
    return out && Number.isInteger(out.status) ? { status: out.status, body: out.body } : error(502, 'AI_UNAVAILABLE', 'ผู้ช่วย AI ตอบกลับไม่ถูกรูปแบบ');
  };
  add('POST', /^\/v1\/ai\/conversations$/, chatRoute((chat, ctx, m, body) => chat.open({ deviceId: ctx.device, body })));
  add('POST', /^\/v1\/ai\/conversations\/([^/]+)\/messages$/, chatRoute((chat, ctx, m, body) => chat.send({ deviceId: ctx.device, conversationId: seg(m[1]), body })));
  add('POST', /^\/v1\/ai\/conversations\/([^/]+)\/actions\/([^/]+)$/, chatRoute((chat, ctx, m, body) =>
    chat.decide({ deviceId: ctx.device, conversationId: seg(m[1]), actionId: seg(m[2]), body })));

  return {
    async handle(ctx) {
      for (const route of routes) {
        if (route.method !== ctx.method) continue;
        const m = route.pattern.exec(ctx.path);
        if (!m) continue;
        if (m.slice(1).some(part => seg(part) === undefined)) return error(400, 'VALIDATION', 'พารามิเตอร์ใน URL ไม่ถูกต้อง');
        return route.handler(ctx, m);
      }
      return null;
    }
  };
}

module.exports = { createRoutes };
