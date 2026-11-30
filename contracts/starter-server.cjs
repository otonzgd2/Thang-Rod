const { randomUUID } = require('node:crypto');
const { copyFileSync, existsSync, mkdirSync, readFileSync } = require('node:fs');
const { execFileSync } = require('node:child_process');
const { createServer } = require('node:http');
const { join } = require('node:path');
const { BANGKOK_INFO_PATH, BANGKOK_DEMO_PROVIDER, normalizeJobText, openJobCatalogue } = require('./adapters/job-catalogue');
const { createMoney } = require('./adapters/money');
const { loadBangkokServices, searchBangkokServices } = require('./adapters/bangkok-services');
const { createEventBackend } = require('./event/backend');
const ref = require('./fixtures/reference.json');
const districtMap = require('./fixtures/bangkok-district-map.json');
const pitch = require('./fixtures/minburi-pitch-demo.json');
Object.assign(ref.facts, pitch.facts);
ref.moneyPrograms.push(...pitch.moneyPrograms);
const config = require('./app-config.sample.json');

// Provider settings live in the root .env (outside Git). Variables already set in the shell win.
const envFile = process.env.EVENT_ENV_FILE || join(__dirname, '..', '.env');
if (existsSync(envFile)) process.loadEnvFile(envFile);
const port = Number(process.env.PORT ?? 8080);
if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error('PORT must be 1–65535');
const root = join(__dirname, '..');
const bangkokServices = loadBangkokServices(process.env.BANGKOK_SERVICES_DB || join(root, 'docs/entities/database-script/demo/bangkok-services.db'));
const data = join(__dirname, '.data');
const dbFile = process.env.JOB_DB_FILE || join(data, `starter-${port}.db`);
if (!process.env.JOB_DB_FILE) {
  mkdirSync(data, { recursive: true });
  copyFileSync(join(root, 'docs/entities/database-script/demo/catalogue.db'), dbFile);
}
const catalogue = openJobCatalogue(dbFile);
const money = createMoney(ref);
// The gov purpose stays in the notice: the event backend serves the mock ThaID link (DEMO / MOCK).
const notice = ref.privacyNotice;
const sourcePages = new Map([BANGKOK_INFO_PATH, '/docs/mockups/opportunity-map.html']
  .map(path => [path, readFileSync(join(root, path))]));
const startedAt = new Date().toISOString();
const publicPaths = new Set(['/v1/health', '/v1/app-config', '/v1/taxonomies', '/v1/privacy/notice', '/v1/money/preview', '/v1/sources', ...sourcePages.keys()]);
const commit = process.env.GIT_COMMIT || (() => { try { return execFileSync('git', ['rev-parse', '--short', 'HEAD'], { cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim(); } catch { return 'unknown'; } })();
const stateFile = process.env.EVENT_STATE_FILE || join(data, `event-state-${port}.json`);
const backend = createEventBackend({ ref, pitch, catalogue, money, notice, port, stateFile, bangkokServices, searchBangkokServices,
  chatModule: process.env.EVENT_CHAT_MODULE || undefined,
  districts: districtMap.districts, sourceLink: (item, origin) => sourceLink(item, origin) });
const modes = { real: ['live', 'curated', 'open_data'], mock: ['mock'], all: null };
const districtKey = value => normalizeJobText(value).replace(/^เขต/, '');
const bangkok = new Set(['กรุงเทพมหานคร', 'กรุงเทพฯ', 'กรุงเทพ', 'กทม', 'bangkok'].map(normalizeJobText));

function sourceLink(item, origin) {
  if (item.provenance.provider !== BANGKOK_DEMO_PROVIDER) return item;
  const sourceUrl = new URL(BANGKOK_INFO_PATH, origin);
  sourceUrl.searchParams.set('id', item.id);
  return { ...item, provenance: { ...item.provenance, sourceUrl: sourceUrl.href } };
}

function search(params) {
  const mode = params.get('dataMode') || 'all';
  if (!Object.hasOwn(modes, mode)) return null;
  const group = params.get('group') || 'all';
  const district = districtKey(params.get('district'));
  const districtCode = params.get('districtCode');
  const area = params.get('area');
  const skill = normalizeJobText(params.get('skill'));
  const workMode = params.get('workMode');
  const text = normalizeJobText(params.get('q'));
  return catalogue.all().filter(item => {
    const { location, provenance } = item;
    return !item.suspicious && provenance.linkStatus !== 'broken' &&
      (!provenance.expiresAt || Date.parse(provenance.expiresAt) > Date.now()) &&
      (group === 'all' || item.mapGroup === group) && (!modes[mode] || modes[mode].includes(provenance.dataStatus)) &&
      (area !== 'bangkok' || bangkok.has(normalizeJobText(location.province))) &&
      (!district || districtKey(location.district) === district) &&
      (!districtCode || (location.districtCode != null ? String(location.districtCode) === districtCode : Boolean(district))) &&
      (!workMode || location.workMode === workMode) &&
      (!skill || item.skills.some(value => normalizeJobText(value) === skill)) &&
      (!text || normalizeJobText(`${item.title} ${item.organization || ''}`).includes(text));
  });
}

function districtPins(items) {
  const pins = new Map();
  for (const { location, provenance } of items) {
    if (provenance.provider !== BANGKOK_DEMO_PROVIDER || location.precision !== 'city') continue;
    const { district, lat, lng } = location;
    if (!district || !Number.isFinite(lat) || !Number.isFinite(lng)) continue;
    const pin = pins.get(district) || { district, lat, lng, count: 0 };
    pin.count++;
    pins.set(district, pin);
  }
  return [...pins.values()];
}

// undefined = empty body, null = unreadable or too large, otherwise the parsed JSON.
async function readJson(req) {
  let size = 0;
  const chunks = [];
  for await (const chunk of req) {
    size += chunk.length;
    if (size > 32768) return null;
    chunks.push(chunk);
  }
  const text = Buffer.concat(chunks).toString('utf8');
  if (!text.trim()) return undefined;
  try { return JSON.parse(text); }
  catch { return null; }
}

const server = createServer(async (req, res) => {
  const requestId = randomUUID();
  const send = (status, body, headers = {}) => {
    if (status === 204) {
      res.writeHead(204, { 'X-Request-Id': requestId, ...headers });
      return res.end();
    }
    // Every error carries the requestId that is also in the X-Request-Id header.
    if (status >= 400 && body && typeof body === 'object' && body.code && !body.requestId) body = { ...body, requestId };
    res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', 'X-Request-Id': requestId, ...headers });
    res.end(JSON.stringify(body));
  };
  const fail = (status, code, message, extra = {}) => send(status, { status, code, message, retryable: status >= 500, ...extra });
  try {
    const origin = new URL('http://' + (req.headers.host || `127.0.0.1:${port}`)).origin;
    const url = new URL(req.url, origin);
    const path = url.pathname, method = req.method, device = req.headers['x-device-id'];
    const detailId = /^\/v1\/opportunities\/([^/]+)$/.exec(path)?.[1];
    const personaPreview = method === 'GET' && /^\/v1\/demo\/personas\/[^/]+$/.test(path);
    if (!publicPaths.has(path) && !detailId && !personaPreview && (typeof device !== 'string' || device.length < 8)) {
      return fail(400, 'MISSING_DEVICE', 'ต้องมี X-Device-Id');
    }
    if (method === 'GET' && path === '/v1/health') return send(200, { status: 'ok', version: '0.16.0-starter',
      commit, startedAt, ai: backend.aiInfo(),
      features: { govConnected: true, demo: true }, sources: catalogue.sources().map(s => ({ provider: s.provider, state: s.state })),
      store: backend.store.kind, storeLayout: backend.store.layout });
    if (method === 'GET' && path === '/v1/app-config') return send(200, { ...config, mode: 'demo', noticeVersion: notice.version,
      featureFlags: { ...config.featureFlags, govConnected: true, demo: true } });
    if (method === 'GET' && path === '/v1/taxonomies') return send(200, { ...ref.taxonomies, facts: ref.facts });
    if (method === 'GET' && path === '/v1/privacy/notice') return send(200, notice);
    if (method === 'GET' && path === '/v1/bangkok-services') return send(200, backend.service.bangkokServicesResult({ id: url.searchParams.get('id'), query: url.searchParams.get('query') }));
    if (method === 'GET' && path === '/v1/opportunities') {
      const items = search(url.searchParams);
      if (!items) return fail(400, 'VALIDATION', 'dataMode ไม่ถูกต้อง');
      const limit = Math.min(100, Math.max(1, Number.parseInt(url.searchParams.get('limit'), 10) || 30));
      const cursor = url.searchParams.get('cursor') || '';
      const start = Math.max(0, Number.parseInt(Buffer.from(cursor, 'base64url').toString(), 10) || 0);
      const end = start + limit;
      return send(200, { items: items.slice(start, end).map(item => sourceLink(item, origin)), totalCount: items.length,
        nextCursor: end < items.length ? Buffer.from(String(end)).toString('base64url') : undefined,
        hasMoreMapLocations: items.slice(end).some(item => item.location.coordinateSource === 'database'),
        hiddenSuspicious: 0, districtPins: url.searchParams.get('includeDistrictPins') === 'true' ? districtPins(items) : undefined },
      { 'X-Total-Count': String(items.length) });
    }
    if (method === 'GET' && detailId) {
      let item = catalogue.get(detailId);
      // An active row past its expiry date is expired: say so, so the detail page can disable saving.
      if (item?.provenance.expiresAt && Date.parse(item.provenance.expiresAt) <= Date.now()) item = { ...item, status: 'expired' };
      // OpenAPI includeClosed: a closed or expired posting for a saved plan. Without it a closed posting is 404.
      if (!item && url.searchParams.get('includeClosed') === 'true') item = catalogue.getClosed(detailId);
      return item ? send(200, sourceLink(item, origin)) : fail(404, 'NOT_FOUND', 'ไม่พบรายการนี้');
    }
    if (method === 'GET' && sourcePages.has(path)) {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
      return res.end(sourcePages.get(path));
    }
    if (method === 'POST' && path === '/v1/money/preview') {
      const body = await readJson(req);
      if (body === null) return fail(400, 'VALIDATION', 'ข้อมูลที่ส่งมาอ่านไม่ได้');
      const { errors, clean } = money.validateFacts(body?.facts);
      if (errors.length) return fail(422, 'VALIDATION', 'ข้อมูลไม่ถูกต้อง', { missingFields: errors });
      const result = money.list(clean, null), next = result.items.find(item => item.status === 'need' && item.nextQuestion);
      return send(200, { ...result, stored: false, nextQuestion: next ? { ...next.nextQuestion, moneyId: next.id } : undefined });
    }
    const handled = await backend.handle({ method, path, url, origin, device, headers: req.headers,
      readBody: (() => { let body; return () => (body ??= readJson(req)); })() });
    if (handled) return send(handled.status, handled.body, handled.headers);
    return fail(404, 'NOT_FOUND', 'ยังไม่มีเส้นทางนี้ในชุดตั้งต้น');
  } catch (error) {
    console.error(error);
    return fail(500, 'INTERNAL', 'ระบบขัดข้อง');
  }
});
server.once('close', () => catalogue.close());
server.listen(port, '127.0.0.1', () => console.log(`Starter API (DEMO / MOCK) http://127.0.0.1:${port}`));
