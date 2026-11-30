// End-to-end HTTP tests with P1's real contracts/event/ai/chat.cjs, following the Min Buri checklist
// in Money-Anywhere-Event-Prompts.md. No live provider: turns use fallback_rules, built from the same port results.
// Run: node --test "contracts/event/backend/test/*.test.cjs"
const test = require('node:test');
const assert = require('node:assert/strict');
const { createServer } = require('node:http');
const { writeFileSync } = require('node:fs');
const { DatabaseSync } = require('node:sqlite');
const { join } = require('node:path');
const { scratchDir, scratchCatalogue, cleanup, startServer, client } = require('./helpers.cjs');

const MINBURI = 'มีนบุรี';
const KITCHEN = ['ทำอาหาร', 'ช่วยงานครัว'];
const HOUSEKEEPING = /แม่บ้าน|ทำความสะอาด/u;

async function withServer(t, options = {}) {
  const dir = options.dir || scratchDir();
  if (!options.dir) scratchCatalogue(dir);
  const server = await startServer({ dir, env: options.env });
  t.after(async () => { await server.stop(); if (!options.dir) cleanup(dir); });
  return server;
}

function chatOf(api) {
  let id;
  const send = async (text, status = 200) => {
    const res = await api.post('/v1/ai/conversations/' + encodeURIComponent(id) + '/messages', { text });
    assert.equal(res.status, status, text + ' -> ' + JSON.stringify(res.body).slice(0, 300));
    return res.body;
  };
  const decide = async (actionId, decision, status = 200) => {
    const res = await api.post('/v1/ai/conversations/' + encodeURIComponent(id) + '/actions/' + encodeURIComponent(actionId), { decision });
    assert.equal(res.status, status, decision + ' ' + actionId + ' -> ' + JSON.stringify(res.body).slice(0, 300));
    return res.body;
  };
  return {
    async open() {
      const res = await api.post('/v1/ai/conversations', { mode: 'guided' });
      assert.equal(res.status, 201, JSON.stringify(res.body));
      id = res.body.conversationId;
      return res.body;
    },
    send, decide, get id() { return id; }
  };
}

async function demoUser(origin, { gov = false } = {}) {
  const api = client(origin);
  assert.equal((await api.consent({ ai: true, gov })).status, 201);
  assert.equal((await api.post('/v1/demo/personas/minburi-mother')).status, 200);
  if (gov) {
    const started = (await api.post('/v1/me/gov-link')).body;
    assert.equal((await api.post('/v1/me/gov-link/callback', { state: started.state, code: 'mock-code' })).status, 200);
  }
  return api;
}

const actionOf = (turn, tool) => turn.pendingActions.find(a => a.tool === tool);
const tasksOf = async api => (await api.get('/v1/tasks')).body.items;
const factsOf = async api => (await api.get('/v1/me/facts')).body;
const moneyItem = async (api, id) => (await api.get('/v1/money')).body.items.find(i => i.id === id);

// Every chat link must match the catalogue record it came from (ID, title, district, provenance, source URL).
async function assertGrounded(api, turn, { district }) {
  const links = turn.opportunityLinks || [];
  assert.ok(links.length <= 3, 'at most three links');
  for (const link of links) {
    const item = (await api.get('/v1/opportunities/' + encodeURIComponent(link.opportunityId))).body;
    assert.equal(item.id, link.opportunityId);
    assert.equal(item.title, link.title);
    assert.equal(item.provenance.dataStatus, link.dataStatus);
    assert.equal(link.dataStatus, 'mock');
    if (district) assert.equal(link.district, district);
    assert.equal(link.sourceUrl, item.provenance.sourceUrl, 'source URL comes from the record');
    assert.ok(/^https?:\/\//.test(link.sourceUrl));
    assert.ok(link.savedTaskId || turn.pendingActions.some(a => a.id === link.actionId && a.tool === 'create_task'));
  }
  if (links.length) assert.match(turn.reply, /DEMO \/ MOCK/);
  return links;
}

// The full set the backend holds for the filters, to compare with jobSearch.resultCount.
async function catalogueIds(api, district, skills) {
  const ids = new Set();
  for (const skill of skills) {
    const query = new URLSearchParams({ group: 'job', skill, limit: '100', ...(district ? { district } : {}) });
    for (const item of (await api.get('/v1/opportunities?' + query)).body.items) ids.add(item.id);
  }
  return ids;
}

test('Min Buri: ThaID connected, benefit cards, home answer, reject, confirm, retry, stale action, Home readback', async t => {
  const { origin } = await withServer(t);
  const api = await demoUser(origin, { gov: true });
  const chat = chatOf(api);
  await chat.open();
  const before = await factsOf(api);

  // Benefits and jobs in one message.
  const first = await chat.send('อยากเช็กสิทธิหลังน้ำท่วม และหางานแถวมีนบุรี');
  assert.equal(first.aiStatus, 'fallback_rules');
  for (const tool of ['search_opportunities', 'preview_benefits']) assert.ok(first.toolCalls.some(c => c.tool === tool), tool);
  const cards = first.benefitLinks || [];
  assert.ok(cards.length > 0, 'benefit cards are shown');
  for (const card of cards) {
    assert.equal(typeof card.moneyId, 'string', 'benefitLinks.moneyId is required by OpenAPI: ' + JSON.stringify(card));
    for (const field of ['title', 'status', 'amount', 'dataStatus']) assert.ok(card[field] !== undefined, field);
    assert.equal((await api.get('/v1/money/' + card.moneyId)).status, 200, 'each card opens its detail route');
  }
  const equipment = cards.find(c => c.moneyId === 'demo_flood_equipment');
  assert.ok(equipment, 'confirmed equipment damage gives the equipment card');
  assert.equal(equipment.dataStatus, 'mock');
  assert.equal(equipment.amount.basis, 'none');
  assert.match(equipment.amount.note, /รอตรวจ/);
  assert.ok(!cards.some(c => c.moneyId === 'demo_flood_household'), 'no home card before the home answer');
  assert.equal(first.step?.fact, 'pitchFloodHomeDamaged', 'the home question is asked');
  assert.ok(!actionOf(first, 'update_facts'), 'nothing to confirm yet');
  assert.equal(first.jobSearch.district, MINBURI);
  for (const skill of ['ทำความสะอาด', 'ช่วยงานครัว']) assert.ok(first.jobSearch.skills.includes(skill), 'profile skill ' + skill);
  const expected = await catalogueIds(api, MINBURI, first.jobSearch.skills);
  assert.equal(first.jobSearch.resultCount, expected.size, 'resultCount is the full match count');
  assert.ok(expected.size >= 4);
  await assertGrounded(api, first, { district: MINBURI });
  assert.deepEqual(await factsOf(api), before, 'a chat turn writes nothing');

  // Home answer: a preview and a pending update_facts, still no write.
  const home = await chat.send('บ้านโดนน้ำท่วมเสียหาย');
  const offer = actionOf(home, 'update_facts');
  assert.ok(offer, 'update_facts is proposed');
  assert.match(offer.label, /บ้านได้รับผลกระทบ/);
  assert.ok((home.benefitLinks || []).some(c => c.moneyId === 'demo_flood_household'), 'preview shows the home card');
  assert.equal((await factsOf(api)).pitchFloodHomeDamaged, undefined, 'preview does not write');
  assert.equal((await moneyItem(api, 'demo_flood_household')).status, 'need', 'Home does not read a provisional answer');

  // Reject keeps old values.
  assert.deepEqual(await chat.decide(offer.id, 'reject'), { status: 'rejected' });
  assert.deepEqual(await factsOf(api), before);

  // Confirm writes once; the same actionId returns the same result.
  const again = await chat.send('บ้านโดนน้ำท่วมเสียหายจริงค่ะ');
  const confirmOffer = actionOf(again, 'update_facts');
  const done = await chat.decide(confirmOffer.id, 'confirm');
  assert.equal(done.status, 'done');
  assert.equal(done.result.facts.pitchFloodHomeDamaged, true);
  assert.deepEqual(await chat.decide(confirmOffer.id, 'confirm'), done, 'retry returns the first result');
  const version = done.result.version;
  const household = await moneyItem(api, 'demo_flood_household');
  assert.equal(household.status, 'check', 'Home reads the confirmed answer');
  assert.equal(household.dataStatus, 'mock');
  assert.equal(household.amount.basis, 'none');

  // An old action after newer data must not overwrite the latest value.
  const flip = await chat.send('บ้านไม่ได้รับผลกระทบ');
  const stale = actionOf(flip, 'update_facts');
  assert.equal((await api.patch('/v1/me/facts', { pitchFloodEquipmentDamaged: false })).status, 200, 'newer data from another screen');
  const refused = await chat.decide(stale.id, 'confirm', 409);
  assert.equal(refused.code, 'STALE_DATA');
  assert.equal((await factsOf(api)).pitchFloodHomeDamaged, true, 'the latest value stays');
  await chat.decide(stale.id, 'confirm', 409);
  assert.notEqual(version, undefined);

  // Home and profile read back from the API.
  const profile = (await api.get('/v1/me/profile')).body;
  assert.equal(profile.displayName, 'นางมาลี สมมติ', 'ThaID mock name');
  assert.equal(profile.district, MINBURI);
  assert.equal(profile.dataStatus, 'mock');
  assert.equal((await api.get('/v1/me/gov-link')).body.status, 'connected');
});

test('Min Buri: ThaID skipped and a home that was not flooded gives no home result', async t => {
  const { origin } = await withServer(t);
  const api = await demoUser(origin);
  assert.equal((await api.get('/v1/me/gov-link')).body.status, 'not_connected');
  const chat = chatOf(api);
  await chat.open();
  const ask = await chat.send('เช็กสิทธิหลังน้ำท่วม');
  assert.equal(ask.step?.fact, 'pitchFloodHomeDamaged');
  const dry = await chat.send('ไม่ได้รับผลกระทบค่ะ');
  const offer = actionOf(dry, 'update_facts');
  assert.ok(offer && /ไม่ได้รับผลกระทบ/.test(offer.label));
  assert.ok(!(dry.benefitLinks || []).some(c => c.moneyId === 'demo_flood_household'), 'no home card for a dry home');
  assert.equal((await chat.decide(offer.id, 'confirm')).status, 'done');
  assert.equal((await factsOf(api)).pitchFloodHomeDamaged, false, 'false is stored, not dropped');
  assert.equal((await moneyItem(api, 'demo_flood_household')).status, 'unlikely');
  const jobs = await chat.send('หางานใกล้บ้าน');
  assert.equal(jobs.jobSearch.district, MINBURI, 'district from the profile when ThaID is skipped');
  assert.equal(jobs.jobSearch.districtSource, 'profile');
});

test('Min Buri jobs: both types, kitchen only, save, repeat, closed listing, more, no match and explicit widening', async t => {
  const dir = scratchDir();
  scratchCatalogue(dir);
  t.after(() => cleanup(dir));
  const { origin } = await withServer(t, { dir });
  const api = await demoUser(origin);
  const chat = chatOf(api);
  await chat.open();

  const both = await chat.send('หางานแถวมีนบุรี');
  const all = await catalogueIds(api, MINBURI, both.jobSearch.skills);
  const kitchenIds = await catalogueIds(api, MINBURI, KITCHEN);
  const cleaningIds = await catalogueIds(api, MINBURI, ['ทำความสะอาด']);
  assert.ok(kitchenIds.size >= 2 && cleaningIds.size >= 2, 'kitchen and housekeeping in Min Buri');
  assert.ok([...cleaningIds].every(id => all.has(id)) && [...kitchenIds].every(id => all.has(id)), 'both types are in the result set');
  assert.equal(both.jobSearch.resultCount, all.size);

  const kitchen = await chat.send('ขอเฉพาะงานครัว');
  assert.equal(kitchen.jobSearch.kitchenOnly, true);
  assert.ok(kitchen.jobSearch.resultCount >= 2);
  const links = await assertGrounded(api, kitchen, { district: MINBURI });
  assert.ok(links.length >= 2);
  for (const link of links) {
    const item = (await api.get('/v1/opportunities/' + link.opportunityId)).body;
    assert.ok(item.skills.some(s => KITCHEN.includes(s)), item.title);
    assert.ok(!HOUSEKEEPING.test(item.title) && !item.skills.includes('ทำความสะอาด'), 'no housekeeping: ' + item.title);
  }

  // Save one listing; confirming again gives the same task.
  const [keep, closeLater] = links;
  const saved = await chat.decide(keep.actionId, 'confirm');
  assert.equal(saved.status, 'done');
  assert.equal(saved.result.opportunityId, keep.opportunityId);
  assert.equal((await chat.decide(keep.actionId, 'confirm')).result.id, saved.result.id);
  assert.equal((await tasksOf(api)).length, 1);

  // A listing that closed after the offer: 409 and no task.
  const db = new DatabaseSync(join(dir, 'catalogue.db'));
  db.prepare("UPDATE job_posting SET status = 'closed' WHERE id = ?").run(closeLater.opportunityId);
  db.close();
  const closed = await chat.decide(closeLater.actionId, 'confirm', 409);
  assert.match(closed.message, /ปิดรับแล้ว/);
  assert.equal((await tasksOf(api)).length, 1);

  // More results leave out what was shown and the closed listing.
  const more = await chat.send('ดูงานอื่น');
  assert.ok(more.jobSearch.excluded > 0);
  for (const link of more.opportunityLinks || []) {
    assert.ok(!links.some(l => l.opportunityId === link.opportunityId), 'already shown: ' + link.title);
    assert.notEqual(link.opportunityId, closeLater.opportunityId);
  }

  // No match: every Min Buri kitchen-assistant listing states another shift. The user widens with the offered button.
  const chat2 = chatOf(api);
  await chat2.open();
  const empty = await chat2.send('หางานครัวกะดึกแถวมีนบุรี');
  assert.equal(empty.jobSearch.shift, 'night');
  assert.deepEqual(empty.jobSearch.skills, ['ช่วยงานครัว']);
  assert.equal(empty.jobSearch.resultCount, 0);
  assert.equal((empty.opportunityLinks || []).length, 0);
  assert.ok(empty.reply.includes(MINBURI), 'the reply names the area');
  for (const choice of ['ค้นทั้งกรุงเทพฯ', 'ไม่จำกัดทักษะ']) assert.ok(empty.quickReplies.includes(choice), choice);
  const anySkill = await chat2.send('ไม่จำกัดทักษะ');
  assert.equal(anySkill.jobSearch.district, MINBURI, 'the area stays');
  assert.equal(anySkill.jobSearch.skills, undefined);
  assert.ok(anySkill.jobSearch.resultCount > 0, 'widening finds listings without a stated shift (S1)');
  await assertGrounded(api, anySkill, { district: MINBURI });

  // Explicit area widening keeps the other filters.
  const chat3 = chatOf(api);
  await chat3.open();
  const local = await chat3.send('ขอเฉพาะงานครัวแถวมีนบุรี');
  const wide = await chat3.send('ค้นทั้งกรุงเทพฯ');
  assert.equal(wide.jobSearch.district, undefined);
  assert.equal(wide.jobSearch.kitchenOnly, true);
  assert.ok(wide.jobSearch.resultCount > local.jobSearch.resultCount);
  await assertGrounded(api, wide, {});
  assert.equal((await tasksOf(api)).length, 1, 'searching writes nothing');
});

test('devices stay separate through chat, and facts and plans survive a restart', async t => {
  const dir = scratchDir();
  scratchCatalogue(dir);
  const servers = [];
  t.after(async () => { for (const s of servers) await s.stop(); cleanup(dir); });
  let server = await startServer({ dir });
  servers.push(server);
  const a = await demoUser(server.origin);
  const chat = chatOf(a);
  await chat.open();
  const jobs = await chat.send('หางานแถวมีนบุรี');
  const link = jobs.opportunityLinks[0];
  const task = (await chat.decide(link.actionId, 'confirm')).result;
  const home = await chat.send('บ้านโดนน้ำท่วมเสียหาย');
  assert.equal((await chat.decide(actionOf(home, 'update_facts').id, 'confirm')).status, 'done');

  const b = client(server.origin);
  await b.consent({ ai: true });
  assert.equal((await tasksOf(b)).length, 0);
  assert.deepEqual(await factsOf(b), {});
  const foreign = await b.post('/v1/ai/conversations/' + chat.id + '/actions/' + link.actionId, { decision: 'confirm' });
  assert.equal(foreign.status, 404, 'another device cannot use this conversation');
  assert.equal((await b.post('/v1/ai/conversations/' + chat.id + '/messages', { text: 'หางาน' })).status, 404);

  await server.stop();
  server = await startServer({ dir });
  servers.push(server);
  const after = client(server.origin, a.device);
  const tasks = await tasksOf(after);
  assert.equal(tasks.length, 1);
  assert.equal(tasks[0].id, task.id);
  assert.equal((await factsOf(after)).pitchFloodHomeDamaged, true);
  assert.equal((await moneyItem(after, 'demo_flood_household')).status, 'check', 'Home reads the saved answer after restart');
  assert.equal((await tasksOf(client(server.origin, b.device))).length, 0);
  // Chat history is not stored (agreed in the prompts): the old conversation is gone, a new one works.
  const gone = await after.post('/v1/ai/conversations/' + chat.id + '/messages', { text: 'หางานแถวมีนบุรี' });
  assert.equal(gone.status, 404);
  const fresh = chatOf(after);
  await fresh.open();
  const again = await fresh.send('หางานแถวมีนบุรี');
  const same = again.opportunityLinks.find(l => l.opportunityId === link.opportunityId);
  assert.ok(same?.actionId, 'the saved listing is offered again in a new conversation');
  assert.equal((await fresh.decide(same.actionId, 'confirm')).result.id, task.id, 'saving it again returns the same task');
  assert.equal((await tasksOf(after)).length, 1);
});

test('Bangkok services through chat: rows when ready, nothing invented when the database is missing', async t => {
  const { origin } = await withServer(t);
  const api = await demoUser(origin);
  const listed = (await api.get('/v1/bangkok-services?query=' + encodeURIComponent('น้ำท่วม'))).body;
  const chat = chatOf(api);
  await chat.open();
  const ready = await chat.send('มีบริการช่วยเหลือน้ำท่วมของกทม.ไหม');
  assert.ok(ready.toolCalls.some(c => c.tool === 'search_bangkok_services'));
  if (listed.items.length) assert.ok(ready.reply.includes(listed.items[0].title), 'a real row is named');
  else assert.ok(!/บริการอ้างอิงในกรุงเทพฯ ที่เกี่ยวข้อง/.test(ready.reply));

  const down = await withServer(t, { env: { BANGKOK_SERVICES_DB: join(scratchDir(), 'missing.db') } });
  const api2 = await demoUser(down.origin);
  const chat2 = chatOf(api2);
  await chat2.open();
  const missing = await chat2.send('มีบริการช่วยเหลือน้ำท่วมของกทม.ไหม');
  assert.ok(missing.toolCalls.some(c => c.tool === 'search_bangkok_services'));
  assert.match(missing.reply, /ยังไม่พร้อม/);
  for (const item of listed.items) assert.ok(!missing.reply.includes(item.title), 'no row from a missing database');
});

test('provider settings from .env reach health, a refused or slow provider falls back to the catalogue', async t => {
  // A provider that accepts the connection and never answers, to force the timeout.
  const hanging = createServer(() => {});
  await new Promise(r => hanging.listen(0, '127.0.0.1', r));
  t.after(() => new Promise(r => { hanging.closeAllConnections(); hanging.close(r); }));
  const dir = scratchDir();
  scratchCatalogue(dir);
  t.after(() => cleanup(dir));
  const envFile = join(dir, 'test.env');
  writeFileSync(envFile, [
    'AI_BASE_URL=http://127.0.0.1:' + hanging.address().port + '/v1', 'AI_API_STYLE=responses',
    'AI_MODEL=env-file-model', 'AI_API_KEY=sk-test-never-shown', 'AI_TIMEOUT_MS=1000'
  ].join('\n'));
  const server = await startServer({ dir, env: { EVENT_ENV_FILE: envFile } });
  t.after(() => server.stop());
  const health = (await client(server.origin).get('/v1/health')).body;
  assert.deepEqual(health.ai, { provider: 'openai-responses', model: 'env-file-model', agent: 'createChat' });
  assert.ok(!JSON.stringify(health).includes('sk-test'), 'the key never appears');

  const api = await demoUser(server.origin);
  const chat = chatOf(api);
  await chat.open();
  const started = Date.now();
  const turn = await chat.send('หางานแถวมีนบุรี');
  assert.equal(turn.aiStatus, 'fallback_rules', 'timeout falls back');
  assert.ok(Date.now() - started < 10000, 'the per-turn budget is honoured');
  assert.ok(turn.jobSearch.resultCount > 0, 'fallback still recomputes from the catalogue');
  await assertGrounded(api, turn, { district: MINBURI });
  assert.ok(!JSON.stringify(turn).includes('sk-test'));
});
