// QA for the โอกาส tab (O01–O09 in qa/opportunities-test-cases.md), against the real backend over HTTP.
// Requests use the same shape as the app: GET /v1/opportunities?area=bangkok&group=job&q=&district=&skill=&workMode=&limit=30
// with empty params left out. t.diagnostic lines carry the observed values for the "actual" column.
// Run: node --test "contracts/event/backend/test/*.test.cjs"
const test = require('node:test');
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');
const { join } = require('node:path');
const { scratchDir, scratchCatalogue, cleanup, startServer, client } = require('./helpers.cjs');

const MINBURI = 'มีนบุรี';
const KITCHEN = ['ทำอาหาร', 'ช่วยงานครัว'];
const districts = require('../../../fixtures/bangkok-district-map.json').districts.map(d => d.name);

// Same query as the app: fixed order, empty values omitted.
function appQuery({ q, district, skill, workMode, limit = 30, cursor } = {}) {
  const params = new URLSearchParams({ area: 'bangkok', group: 'job' });
  for (const [key, value] of Object.entries({ q, district, skill, workMode })) if (value) params.set(key, value);
  params.set('limit', String(limit));
  if (cursor) params.set('cursor', cursor);
  return '/v1/opportunities?' + params;
}

async function withServer(t, env) {
  const dir = scratchDir();
  scratchCatalogue(dir);
  const server = await startServer({ dir, env });
  t.after(async () => { await server.stop(); cleanup(dir); });
  return server;
}

// Every row for a query, following nextCursor, to compare with totalCount.
async function allRows(api, filters) {
  const rows = [];
  let cursor;
  do {
    const page = (await api.get(appQuery({ ...filters, limit: 100, cursor }))).body;
    rows.push(...page.items);
    cursor = page.nextCursor;
  } while (cursor);
  return rows;
}

async function minBuriUser(origin) {
  const api = client(origin);
  assert.equal((await api.consent()).status, 201);
  assert.equal((await api.post('/v1/demo/personas/minburi-mother')).status, 200);
  return api;
}

test('O01 district from the profile, and the count shown equals totalCount', async t => {
  const { origin } = await withServer(t);
  const api = await minBuriUser(origin);
  const district = (await api.get('/v1/me/profile')).body.district;
  assert.equal(district, MINBURI);
  const res = await api.get(appQuery({ district }));
  assert.equal(res.status, 200);
  const all = await allRows(api, { district });
  assert.equal(res.body.totalCount, all.length, 'totalCount is the full match count');
  assert.equal(res.headers.get('x-total-count'), String(all.length));
  assert.ok(res.body.items.length <= 30);
  assert.equal(res.body.items.length, Math.min(30, all.length));
  assert.ok(all.every(i => i.location.district === MINBURI && i.mapGroup === 'job'));
  t.diagnostic(`O01 profile.district=${district} totalCount=${res.body.totalCount} X-Total-Count=${res.headers.get('x-total-count')} page=${res.body.items.length} rowsByCursor=${all.length}`);
});

test('O02 skill chips return only their skill; Min Buri has at least 2 kitchen and 2 housekeeping rows', async t => {
  const { origin } = await withServer(t);
  const api = await minBuriUser(origin);
  const counts = {};
  for (const skill of ['ทำอาหาร', 'ทำความสะอาด', 'ช่วยงานครัว']) {
    const rows = await allRows(api, { district: MINBURI, skill });
    assert.ok(rows.every(i => i.skills.includes(skill)), skill + ' returns only matching rows');
    assert.ok(rows.every(i => i.location.district === MINBURI));
    counts[skill] = rows.map(i => i.id);
  }
  const cooking = new Set(counts['ทำอาหาร']);
  assert.ok(!counts['ทำความสะอาด'].some(id => cooking.has(id)), 'the two chips do not share rows');
  const kitchen = new Set([...counts['ทำอาหาร'], ...counts['ช่วยงานครัว']]);
  assert.ok(kitchen.size >= 2, 'kitchen rows: ' + kitchen.size);
  assert.ok(counts['ทำความสะอาด'].length >= 2, 'housekeeping rows: ' + counts['ทำความสะอาด'].length);
  t.diagnostic(`O02 ทำอาหาร=${counts['ทำอาหาร'].length} ช่วยงานครัว=${counts['ช่วยงานครัว'].length} kitchen(both)=${kitchen.size} ทำความสะอาด=${counts['ทำความสะอาด'].length}`);
});

test('O03 q plus district narrows the results and the server honours q', async t => {
  const { origin } = await withServer(t);
  const api = client(origin);
  const district = (await api.get(appQuery({ district: MINBURI }))).body.totalCount;
  const both = await allRows(api, { q: 'ครัว', district: MINBURI });
  const qOnly = (await api.get(appQuery({ q: 'ครัว' }))).body.totalCount;
  assert.ok(both.length > 0);
  assert.ok(both.length < district, 'q narrows the district result');
  assert.ok(both.length < qOnly, 'district narrows the q result');
  assert.ok(both.every(i => (i.title + ' ' + (i.organization || '')).includes('ครัว') && i.location.district === MINBURI));
  assert.equal((await api.get(appQuery({ q: 'คำที่ไม่มีในประกาศใดเลย', district: MINBURI }))).body.totalCount, 0, 'q is applied, not ignored');
  t.diagnostic(`O03 district=${district} q=ครัว+district=${both.length} q-only=${qOnly} nonsense-q=0 titles=${both.map(i => i.title).join(' | ')}`);
});

test('O04 no match in a district, and widening to all of Bangkok returns rows', async t => {
  const { origin } = await withServer(t);
  const api = client(origin);
  // Every one of the 50 Bangkok districts has jobs, so the empty case uses a place outside Bangkok typed in the box.
  const perDistrict = {};
  for (const name of districts) perDistrict[name] = (await api.get(appQuery({ district: name, limit: 1 }))).body.totalCount;
  assert.equal(districts.length, 50);
  assert.ok(Object.values(perDistrict).every(n => n > 0), 'every Bangkok district has jobs');
  const empty = await api.get(appQuery({ district: 'บางบัวทอง' }));
  assert.equal(empty.status, 200);
  assert.equal(empty.body.totalCount, 0);
  assert.deepEqual(empty.body.items, []);
  const wide = (await api.get(appQuery({}))).body;
  assert.ok(wide.totalCount > 0 && wide.items.length > 0);
  const emptySkill = await api.get(appQuery({ district: MINBURI, skill: 'ปลูกผัก' }));
  assert.equal(emptySkill.body.totalCount, 0, 'a skill with no job rows is also empty');
  t.diagnostic(`O04 min-per-district=${Math.min(...Object.values(perDistrict))} บางบัวทอง=0 widened=${wide.totalCount}`);
});

test('O05 every catalogue row is mock and carries the DEMO / MOCK attribution', async t => {
  const { origin } = await withServer(t);
  const api = client(origin);
  const rows = await allRows(api, { district: MINBURI });
  const page = (await api.get(appQuery({}))).body.items;
  for (const item of [...rows, ...page]) {
    assert.equal(item.provenance.dataStatus, 'mock', item.id);
    assert.equal(item.provenance.attribution, 'DEMO / MOCK', item.id);
  }
  t.diagnostic(`O05 rows checked=${rows.length + page.length} all dataStatus=mock attribution="DEMO / MOCK"`);
});

test('O06 detail matches the DB row, source is http(s) on the API origin, broken link is marked', async t => {
  const dir = scratchDir();
  scratchCatalogue(dir);
  const server = await startServer({ dir });
  t.after(async () => { await server.stop(); cleanup(dir); });
  const api = client(server.origin);
  const [first] = (await api.get(appQuery({ district: MINBURI, skill: 'ทำความสะอาด' }))).body.items;
  const detail = await api.get('/v1/opportunities/' + encodeURIComponent(first.id));
  assert.equal(detail.status, 200);
  const o = detail.body;
  const db = new DatabaseSync(join(dir, 'catalogue.db'));
  const row = db.prepare('SELECT * FROM job_posting WHERE id = ?').get(first.id);
  const source = db.prepare('SELECT data_status, attribution FROM job_source WHERE provider = ?').get(row.provider);
  assert.equal(o.title, row.title);
  assert.equal(o.location.district, row.district);
  assert.equal(o.money.basis, row.money_basis);
  assert.equal(o.money.min, row.money_min ?? undefined);
  assert.equal(o.money.max, row.money_max ?? undefined);
  assert.equal(o.money.unit, row.money_unit ?? undefined);
  assert.deepEqual(o.conditions, JSON.parse(row.conditions));
  assert.equal(o.provenance.provider, row.provider);
  assert.equal(o.provenance.dataStatus, source.data_status);
  assert.equal(o.provenance.attribution, source.attribution);
  assert.equal(o.provenance.fetchedAt, row.fetched_at);
  const url = new URL(o.provenance.sourceUrl);
  assert.ok(['http:', 'https:'].includes(url.protocol));
  assert.equal(url.origin, server.origin, 'source page is on the API origin');
  assert.equal(url.searchParams.get('id'), o.id);
  const page = await fetch(url);
  assert.equal(page.status, 200);
  assert.match(await page.text(), /DEMO \/ MOCK/);
  // The same listing through an emulator address keeps the source on that address.
  // fetch drops a custom Host header, so use node:http to send what the emulator sends.
  const viaEmulator = await new Promise((resolve, reject) => require('node:http').get({
    host: '127.0.0.1', port: server.port, path: '/v1/opportunities/' + encodeURIComponent(o.id),
    headers: { Host: '10.0.2.2:' + server.port }
  }, res => { let text = ''; res.setEncoding('utf8'); res.on('data', c => { text += c; }); res.on('end', () => resolve(JSON.parse(text))); }).on('error', reject));
  assert.equal(new URL(viaEmulator.provenance.sourceUrl).origin, 'http://10.0.2.2:' + server.port);

  db.prepare("UPDATE job_posting SET link_status = 'broken' WHERE id = ?").run(o.id);
  db.close();
  const broken = (await api.get('/v1/opportunities/' + encodeURIComponent(o.id))).body;
  assert.equal(broken.provenance.linkStatus, 'broken', 'the app shows ต้นทางยังเปิดไม่ได้ for this value');
  assert.ok(!(await allRows(api, { district: MINBURI })).some(i => i.id === o.id), 'a broken listing is left out of search');
  t.diagnostic(`O06 id=${o.id} title="${o.title}" money=${o.money.min}-${o.money.max} ${o.money.unit} sourceUrl=${o.provenance.sourceUrl} broken.linkStatus=${broken.provenance.linkStatus}`);
});

test('O07 save twice gives one task; closed and expired listings return 409 with a Thai message', async t => {
  const dir = scratchDir();
  scratchCatalogue(dir);
  const server = await startServer({ dir });
  t.after(async () => { await server.stop(); cleanup(dir); });
  const api = await minBuriUser(server.origin);
  const rows = (await api.get(appQuery({ district: MINBURI, skill: 'ทำความสะอาด' }))).body.items;
  const [save, close, expire] = rows;
  assert.ok(expire, 'three housekeeping rows to use');
  const post = id => api.post('/v1/tasks', { opportunityId: id }, { 'Idempotency-Key': 'save-' + id });
  const a = await post(save.id);
  const b = await post(save.id);
  assert.equal(a.status, 201);
  assert.equal(b.status, 201);
  assert.equal(b.body.id, a.body.id);
  assert.equal((await api.get('/v1/tasks')).body.items.length, 1);

  const db = new DatabaseSync(join(dir, 'catalogue.db'));
  db.prepare("UPDATE job_posting SET status = 'closed' WHERE id = ?").run(close.id);
  db.prepare("UPDATE job_posting SET expires_at = '2020-01-01T00:00:00.000Z' WHERE id = ?").run(expire.id);
  db.close();
  for (const id of [close.id, expire.id]) {
    const refused = await post(id);
    assert.equal(refused.status, 409, id);
    assert.equal(refused.body.code, 'STALE_DATA');
    assert.match(refused.body.message, /ปิดรับแล้ว/);
    assert.ok(refused.body.requestId);
  }
  assert.equal((await api.get('/v1/tasks')).body.items.length, 1, 'no task for a closed or expired listing');
  // Detail: an expired row says expired so the app shows ปิดรับแล้ว; a closed row is 404 unless includeClosed.
  assert.equal((await api.get('/v1/opportunities/' + expire.id)).body.status, 'expired');
  assert.equal((await api.get('/v1/opportunities/' + close.id)).status, 404);
  assert.equal((await api.get('/v1/opportunities/' + close.id + '?includeClosed=true')).body.status, 'closed');
  assert.equal((await api.get('/v1/opportunities/' + save.id)).body.status, undefined, 'an open row has no status');
  t.diagnostic(`O07 task=${a.body.id} repeat=${b.body.id} tasks=1 closed→409 "${(await post(close.id)).body.message}" expired→409 detail.status=expired`);
});

test('O08 Bangkok services: 25 rows with sources, no match, and a missing database', async t => {
  const { origin } = await withServer(t);
  const api = client(origin);
  const all = (await api.get('/v1/bangkok-services')).body;
  assert.equal(all.available, true);
  assert.equal(all.items.length, 25);
  for (const item of all.items) {
    assert.ok(item.sources.length > 0 && item.sources.every(s => /^https?:\/\//.test(s.url) && s.title), item.id);
    assert.match(item.researchedAt, /^\d{4}-\d{2}-\d{2}$/);
    assert.equal(item.dataStatus, 'curated_reference');
  }
  const none = (await api.get('/v1/bangkok-services?query=' + encodeURIComponent('zzzzqqqq'))).body;
  assert.equal(none.available, true);
  assert.deepEqual(none.items, []);
  const down = await withServer(t, { BANGKOK_SERVICES_DB: join(scratchDir(), 'missing.db') });
  const missing = (await client(down.origin).get('/v1/bangkok-services')).body;
  assert.equal(missing.available, false);
  assert.deepEqual(missing.items, []);
  t.diagnostic(`O08 rows=25 researchedAt=${[...new Set(all.items.map(i => i.researchedAt))].join(',')} no-match=0 missing-db available=false items=0`);
});

test('O09 saved tasks stay per device and survive a restart', async t => {
  const dir = scratchDir();
  scratchCatalogue(dir);
  const servers = [];
  t.after(async () => { for (const s of servers) await s.stop(); cleanup(dir); });
  let server = await startServer({ dir });
  servers.push(server);
  const a = await minBuriUser(server.origin);
  const b = await minBuriUser(server.origin);
  const [row] = (await a.get(appQuery({ district: MINBURI, skill: 'ทำความสะอาด' }))).body.items;
  const saved = (await a.post('/v1/tasks', { opportunityId: row.id }, { 'Idempotency-Key': 'save-' + row.id })).body;
  assert.equal((await b.get('/v1/tasks')).body.items.length, 0, 'another device sees no task');
  await server.stop();
  server = await startServer({ dir });
  servers.push(server);
  const after = client(server.origin, a.device);
  const tasks = (await after.get('/v1/tasks')).body.items;
  assert.equal(tasks.length, 1);
  assert.equal(tasks[0].id, saved.id);
  const again = await after.post('/v1/tasks', { opportunityId: row.id }, { 'Idempotency-Key': 'save-' + row.id });
  assert.equal(again.body.id, saved.id, 'saving after restart returns the same task');
  assert.equal((await client(server.origin, b.device).get('/v1/tasks')).body.items.length, 0);
  t.diagnostic(`O09 deviceA task=${saved.id} after restart=${tasks[0].id} deviceB tasks=0`);
});
