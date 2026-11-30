// HTTP tests: start contracts/starter-server.cjs on a free port with scratch state and call it like the app does.
// Run: node --test contracts/event/backend/test/
const test = require('node:test');
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');
const { join } = require('node:path');
const { scratchDir, scratchCatalogue, cleanup, startServer, client } = require('./helpers.cjs');

async function withServer(t, options = {}) {
  const dir = scratchDir();
  scratchCatalogue(dir);
  const server = await startServer({ dir, ...options });
  t.after(async () => { await server.stop(); cleanup(dir); });
  return server;
}

test('health, request ids and the standard error shape', async t => {
  const { origin } = await withServer(t);
  const health = await client(origin).get('/v1/health');
  assert.equal(health.status, 200);
  assert.equal(health.body.status, 'ok');
  assert.ok(health.body.commit && health.body.commit !== 'starter');
  assert.equal(health.body.store, 'file');
  assert.equal(health.body.storeLayout, 2);
  assert.ok(health.headers.get('x-request-id'));
  const missing = await fetch(origin + '/v1/me/facts');
  assert.equal(missing.status, 400);
  const body = await missing.json();
  assert.equal(body.code, 'MISSING_DEVICE');
  assert.equal(body.requestId, missing.headers.get('x-request-id'));
  const unknown = await client(origin).get('/v1/nope');
  assert.equal(unknown.status, 404);
  assert.equal(unknown.body.retryable, false);
});

test('consent: core is required, notice version is checked, withdrawal blocks writes', async t => {
  const { origin } = await withServer(t);
  const api = client(origin);
  const state = (await api.get('/v1/me/consents')).body;
  assert.equal(state.needsRenewal, true);
  assert.equal((await api.post('/v1/me/consents', { noticeVersion: 'old', ageConfirmed: true, purposes: { core: true } })).status, 422);
  assert.equal((await api.post('/v1/me/consents', { noticeVersion: state.noticeVersion, ageConfirmed: true, purposes: { core: false } })).status, 422, 'cannot withdraw what was never given');
  assert.equal((await api.patch('/v1/me/facts', { work: 'ทำงานอิสระ' })).status, 403);
  assert.equal((await api.consent({ ai: true })).status, 201);
  assert.equal((await api.get('/v1/me/consents')).body.needsRenewal, false);
  assert.equal((await api.patch('/v1/me/facts', { work: 'ทำงานอิสระ' })).status, 200);
  const withdraw = await api.post('/v1/me/consents', { noticeVersion: state.noticeVersion, ageConfirmed: true, purposes: { core: false } });
  assert.equal(withdraw.status, 201);
  const blocked = await api.patch('/v1/me/facts', { work: 'ไม่ได้ทำงาน' });
  assert.equal(blocked.status, 403);
  assert.equal(blocked.body.code, 'CONSENT_REQUIRED');
  assert.deepEqual(blocked.body.missingFields, ['core']);
  assert.equal((await api.get('/v1/me/facts')).body.work, 'ทำงานอิสระ', 'reads still work and the value is unchanged');
});

test('persona preview is public and writes nothing; load needs consent and is per device', async t => {
  const { origin } = await withServer(t);
  const preview = await fetch(origin + '/v1/demo/personas/minburi-mother');
  assert.equal(preview.status, 200);
  const shown = await preview.json();
  assert.equal(shown.dataStatus, 'mock');
  assert.equal(shown.profile.district, 'มีนบุรี');
  assert.equal(shown.identity.dataStatus, 'mock');
  assert.equal(shown.identity.derived.displayName, 'นางมาลี สมมติ');
  assert.equal(shown.sources[0].field, 'identity');
  assert.equal((await fetch(origin + '/v1/demo/personas/not-a-persona')).status, 404);

  const a = client(origin), b = client(origin);
  assert.equal((await a.post('/v1/demo/personas/minburi-mother')).status, 403);
  await a.consent();
  const loaded = await a.post('/v1/demo/personas/minburi-mother');
  assert.equal(loaded.status, 200);
  assert.equal(loaded.body.dataStatus, 'mock');
  assert.equal(loaded.body.persona, 'minburi-mother');
  assert.equal(loaded.body.facts.pitchFloodEquipmentDamaged, true);
  assert.ok(loaded.body.profile.skills.includes('ช่วยงานครัว'));
  assert.equal((await a.get('/v1/me/profile')).body.dataStatus, 'mock');
  assert.equal((await b.get('/v1/me/profile')).status, 404, 'another device sees nothing');
  assert.deepEqual((await b.get('/v1/me/facts')).body, {});
  assert.equal((await a.post('/v1/demo/personas/nope')).status, 404);
});

test('mock ThaID: connect or skip, gov consent, wrong state, disconnect restores', async t => {
  const { origin } = await withServer(t);
  const api = client(origin);
  await api.consent();
  await api.post('/v1/demo/personas/minburi-mother');
  assert.equal((await api.get('/v1/me/gov-link')).body.status, 'not_connected', 'skip leaves the persona usable');
  assert.equal((await api.get('/v1/me/facts')).body.work, 'ทำงานอิสระ');
  const denied = await api.post('/v1/me/gov-link');
  assert.equal(denied.status, 403);
  assert.deepEqual(denied.body.missingFields, ['gov']);
  await api.consent({ gov: true });
  const started = await api.post('/v1/me/gov-link');
  assert.equal(started.status, 201);
  assert.equal(started.body.status, 'pending');
  assert.equal(started.body.mock, true);
  assert.equal((await api.post('/v1/me/gov-link/callback', { state: 'wrong', code: 'x' })).status, 422);
  const done = await api.post('/v1/me/gov-link/callback', { state: started.body.state, code: 'mock-code' });
  assert.equal(done.status, 200);
  assert.equal(done.body.status, 'connected');
  assert.equal(done.body.mock, true);
  assert.equal(done.body.identity.dataStatus, 'mock');
  assert.equal(done.body.identity.derived.displayName, 'นางมาลี สมมติ');
  assert.equal(done.body.identity.derived.district, 'มีนบุรี');
  assert.ok(!JSON.stringify(done.body).match(/\b\d{13}\b/), 'no raw national ID');
  const profile = (await api.get('/v1/me/profile')).body;
  assert.equal(profile.displayName, 'นางมาลี สมมติ');
  assert.deepEqual(profile.fromGov, ['displayName']);
  assert.equal(profile.factProvenance.registryDistrict.source, 'thaid');
  assert.equal((await api.get('/v1/me/facts')).body.registryDistrict, 'มีนบุรี');
  assert.equal((await api.del('/v1/me/gov-link')).status, 204);
  assert.equal((await api.get('/v1/me/profile')).body.displayName, 'แม่มีนบุรี (สมมติ)');
  assert.equal((await api.get('/v1/me/facts')).body.registryDistrict, undefined);
  assert.equal((await api.del('/v1/me/gov-link')).status, 404);
});

test('profile: consent, district coordinates and validation', async t => {
  const { origin } = await withServer(t);
  const api = client(origin);
  assert.equal((await api.put('/v1/me/profile', { skills: ['ทำอาหาร'] })).status, 403);
  assert.equal((await api.get('/v1/me/profile')).status, 404);
  await api.consent();
  const saved = await api.put('/v1/me/profile', { skills: ['ทำอาหาร'], hoursPerWeek: 'ไม่เกิน 10', district: 'เขตบางนา' });
  assert.equal(saved.status, 200);
  assert.equal(saved.body.district, 'บางนา');
  assert.ok(Number.isFinite(saved.body.lat) && Number.isFinite(saved.body.lng));
  const bad = await api.put('/v1/me/profile', { district: 'เมืองในฝัน' });
  assert.equal(bad.status, 422);
  assert.deepEqual(bad.body.missingFields, ['district']);
  assert.equal((await api.put('/v1/me/profile', { skills: 'ทำอาหาร' })).status, 422);
  assert.equal((await api.get('/v1/me/profile')).body.district, 'บางนา', 'a refused write changes nothing');
});

test('money: overview reads confirmed facts, mock items keep labels, documents can be ticked', async t => {
  const { origin } = await withServer(t);
  const api = client(origin);
  await api.consent();
  await api.post('/v1/demo/personas/minburi-mother');
  const overview = (await api.get('/v1/money')).body;
  const equipment = overview.items.find(i => i.id === 'demo_flood_equipment');
  assert.equal(equipment.status, 'check');
  assert.equal(equipment.dataStatus, 'mock');
  assert.equal(equipment.amount.basis, 'none');
  assert.match(equipment.amount.note, /รอตรวจ/);
  assert.equal(overview.items.find(i => i.id === 'demo_flood_household').status, 'need', 'home question is still unanswered');
  assert.equal(overview.govLink, 'not_connected');
  const route = await api.get('/v1/money/demo_flood_equipment');
  assert.equal(route.status, 200);
  assert.ok(route.body.sources.every(s => /^https?:\/\//.test(s.url)));
  assert.equal((await api.get('/v1/money/unknown')).status, 404);
  assert.equal((await api.patch('/v1/money/demo_flood_equipment', { documentsReady: [9] })).status, 422);
  const ticked = await api.patch('/v1/money/demo_flood_equipment', { documentsReady: [0] });
  assert.equal(ticked.status, 200);
  assert.equal(ticked.body.documents[0].ready, true);
  const dry = await api.patch('/v1/me/facts', { pitchFloodHomeDamaged: false });
  assert.equal(dry.status, 200);
  assert.equal((await api.get('/v1/money')).body.items.find(i => i.id === 'demo_flood_household').status, 'unlikely', 'a home that was not flooded gives no home result');
  const preview = await fetch(origin + '/v1/money/preview', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ facts: { pitchFloodHomeDamaged: true } }) });
  assert.equal((await preview.json()).stored, false);
  assert.equal((await api.get('/v1/me/facts')).body.pitchFloodHomeDamaged, false, 'preview did not write');
});

test('bangkok services over HTTP: rows, empty result, and an unavailable database', async t => {
  const { origin } = await withServer(t);
  const api = client(origin);
  const list = (await api.get('/v1/bangkok-services')).body;
  assert.equal(list.available, true);
  assert.equal(list.items.length, 25);
  const hit = (await api.get('/v1/bangkok-services?query=' + encodeURIComponent('ผู้สูงอายุ'))).body;
  assert.ok(hit.items.length > 0 && hit.items.every(i => i.sources.length && i.researchedAt));
  assert.deepEqual((await api.get('/v1/bangkok-services?query=zzzzqqqq')).body.items, []);
  const down = await withServer(t, { env: { BANGKOK_SERVICES_DB: join(scratchDir(), 'missing.db') } });
  const missing = (await client(down.origin).get('/v1/bangkok-services')).body;
  assert.equal(missing.available, false);
  assert.deepEqual(missing.items, []);
  assert.match(missing.notice, /ไม่พร้อม/);
});

test('sources lists the dataset and its mock status', async t => {
  const { origin } = await withServer(t);
  const res = await fetch(origin + '/v1/sources');
  assert.equal(res.status, 200);
  const { items } = await res.json();
  assert.ok(items.length > 0 && items.every(s => s.attribution && s.state));
});

test('tasks: consent, one task per listing, event replay by key, undo, block, snooze, outcome, delete', async t => {
  const { origin } = await withServer(t);
  const api = client(origin);
  const page = (await api.get('/v1/opportunities?district=' + encodeURIComponent('มีนบุรี') + '&group=job&limit=100')).body;
  const kitchen = page.items.find(i => i.skills.includes('ช่วยงานครัว'));
  assert.equal((await api.post('/v1/tasks', { opportunityId: kitchen.id })).status, 403);
  assert.equal((await api.post('/v1/tasks', {})).status, 400);
  await api.consent();
  assert.equal((await api.post('/v1/tasks', { opportunityId: 'nope' })).status, 404);
  assert.equal((await api.post('/v1/tasks', { opportunityId: kitchen.id, districtCode: 'abc' })).status, 422);
  const first = await api.post('/v1/tasks', { opportunityId: kitchen.id, districtCode: '1048' });
  assert.equal(first.status, 201);
  const second = await api.post('/v1/tasks', { opportunityId: kitchen.id, districtCode: '1047' });
  assert.equal(second.body.id, first.body.id, 'a different districtCode does not create a second task');
  assert.equal((await api.get('/v1/tasks')).body.items.length, 1);
  assert.equal((await api.get('/v1/tasks?status=finished')).body.items.length, 0);
  assert.equal((await api.get('/v1/tasks?status=bogus')).status, 400);
  const path = '/v1/tasks/' + first.body.id;
  const step = () => api.post(path + '/events', { type: 'complete_step' }, { 'Idempotency-Key': 'qa-step-01' });
  const one = await step();
  const replay = await step();
  assert.equal(one.status, 201);
  assert.equal(one.body.doneCount, 1);
  assert.deepEqual(replay.body, one.body, 'same key returns the first result');
  assert.equal((await api.get(path)).body.doneCount, 1);
  assert.equal((await api.get(path + '/events')).body.items.filter(e => e.type === 'complete_step').length, 1);
  const two = await api.post(path + '/events', { type: 'complete_step' }, { 'Idempotency-Key': 'qa-step-02' });
  assert.equal(two.body.doneCount, 2);
  assert.equal((await api.post(path + '/events', { type: 'undo' })).body.doneCount, 1);
  assert.equal((await api.post(path + '/events', { type: 'block' })).status, 422);
  assert.equal((await api.post(path + '/events', { type: 'block', reason: 'missing_documents' })).body.status, 'blocked');
  assert.equal((await api.post(path + '/events', { type: 'complete_step' })).status, 409, 'a blocked plan does not advance');
  assert.equal((await api.post(path + '/events', { type: 'resume' })).body.status, 'active');
  assert.equal((await api.post(path + '/events', { type: 'resume' })).status, 409);
  const snoozed = await api.post(path + '/events', { type: 'snooze', until: 'tomorrow' });
  assert.equal(snoozed.body.status, 'snoozed');
  assert.equal(snoozed.body.dueText, 'พรุ่งนี้');
  await api.post(path + '/events', { type: 'resume' });
  assert.equal((await api.post(path + '/events', { type: 'fly' })).status, 422);
  assert.equal((await api.post(path + '/events', { type: 'report_outcome', result: 'maybe' })).status, 422);
  const outcome = await api.post(path + '/events', { type: 'report_outcome', result: 'received', amountReported: 500 });
  assert.equal(outcome.body.status, 'finished');
  assert.equal(outcome.body.outcome.reportedBy, 'user');
  assert.equal((await api.post('/v1/tasks/missing/events', { type: 'resume' })).status, 404);
  assert.equal((await api.del(path)).status, 204);
  assert.equal((await api.get(path)).status, 404);
  assert.equal((await api.get('/v1/tasks')).body.items.length, 0);
  assert.equal((await api.consent()).status, 201);
});

test('closed listing: 409 and no task, but an already saved plan stays', async t => {
  const dir = scratchDir();
  scratchCatalogue(dir);
  const server = await startServer({ dir });
  t.after(async () => { await server.stop(); cleanup(dir); });
  const api = client(server.origin);
  await api.consent();
  const items = (await api.get('/v1/opportunities?district=' + encodeURIComponent('มีนบุรี') + '&group=job&limit=100')).body.items.filter(i => i.skills.includes('ช่วยงานครัว'));
  const [saved, later] = items;
  assert.equal((await api.post('/v1/tasks', { opportunityId: saved.id })).status, 201);
  const db = new DatabaseSync(join(dir, 'catalogue.db'));
  db.prepare("UPDATE job_posting SET status = 'closed' WHERE id IN (?, ?)").run(saved.id, later.id);
  db.close();
  const refused = await api.post('/v1/tasks', { opportunityId: later.id });
  assert.equal(refused.status, 409);
  assert.match(refused.body.message, /ปิดรับแล้ว/);
  assert.equal((await api.get('/v1/tasks')).body.items.length, 1);
  assert.equal((await api.post('/v1/tasks', { opportunityId: saved.id })).status, 201, 'repeat of a saved listing returns the saved task');
  assert.equal((await api.get('/v1/tasks')).body.items[0].opportunityId, saved.id, 'progress is kept after the listing closes');
});

test('state survives a restart and stays per device', async t => {
  const dir = scratchDir();
  scratchCatalogue(dir);
  const servers = [];
  t.after(async () => { for (const s of servers) await s.stop(); cleanup(dir); });
  let server = await startServer({ dir });
  servers.push(server);
  const device = 'restart-device-' + Date.now();
  let api = client(server.origin, device);
  await api.consent({ ai: true });
  await api.post('/v1/demo/personas/minburi-mother');
  await api.patch('/v1/me/facts', { pitchFloodHomeDamaged: true });
  const list = (await api.get('/v1/opportunities?district=' + encodeURIComponent('มีนบุรี') + '&group=job&limit=100')).body.items;
  const cleaning = list.find(i => i.skills.includes('ทำความสะอาด'));
  assert.ok(cleaning, 'a Min Buri housekeeping listing: ' + list.length);
  const task = (await api.post('/v1/tasks', { opportunityId: cleaning.id })).body;
  await api.post('/v1/tasks/' + task.id + '/events', { type: 'complete_step' });
  const stranger = client(server.origin);
  await stranger.consent();
  await server.stop();

  server = await startServer({ dir });
  servers.push(server);
  api = client(server.origin, device);
  assert.equal((await api.get('/v1/me/consents')).body.needsRenewal, false);
  assert.equal((await api.get('/v1/me/consents')).body.current.purposes.ai, true);
  const facts = (await api.get('/v1/me/facts')).body;
  assert.equal(facts.pitchFloodHomeDamaged, true);
  assert.equal(facts.pitchFloodEquipmentDamaged, true);
  assert.equal((await api.get('/v1/me/profile')).body.district, 'มีนบุรี');
  const tasks = (await api.get('/v1/tasks')).body.items;
  assert.equal(tasks.length, 1);
  assert.equal(tasks[0].id, task.id);
  assert.equal(tasks[0].doneCount, 1);
  assert.equal((await api.post('/v1/tasks', { opportunityId: task.opportunityId })).body.id, task.id, 'repeat write after restart returns the same task');
  assert.equal((await client(server.origin, stranger.device).get('/v1/tasks')).body.items.length, 0);
  assert.equal((await client(server.origin).get('/v1/me/consents')).body.needsRenewal, true);
  const health = (await client(server.origin).get('/v1/health')).body;
  assert.equal(health.store, 'file');
});

test('settings, memory, export and delete', async t => {
  const { origin } = await withServer(t);
  const api = client(origin);
  assert.equal((await api.get('/v1/me/settings')).body.largeText, false);
  assert.equal((await api.patch('/v1/me/settings', { largeText: 'yes' })).status, 400);
  assert.equal((await api.patch('/v1/me/settings', { largeText: true })).body.largeText, true);
  assert.equal((await api.post('/v1/me/memory', { text: 'ชอบงานเช้า' })).status, 403);
  await api.consent({ ai: true });
  const note = await api.post('/v1/me/memory', { text: 'ชอบงานเช้า' });
  assert.equal(note.status, 201);
  assert.equal((await api.get('/v1/me/memory')).body.items.length, 1);
  assert.equal((await api.del('/v1/me/memory/' + note.body.id)).status, 204);
  assert.equal((await api.del('/v1/me/memory/' + note.body.id)).status, 404);
  await api.patch('/v1/me/facts', { work: 'ทำงานอิสระ' });
  const exported = (await api.get('/v1/me/export')).body;
  assert.equal(exported.facts.work, 'ทำงานอิสระ');
  assert.ok(exported.notStored.length > 0 && exported.storedFields.includes('tasks'));
  assert.equal((await api.del('/v1/me')).status, 204);
  assert.equal((await api.get('/v1/me/consents')).body.needsRenewal, true);
  assert.deepEqual((await api.get('/v1/me/facts')).body, {});
});

test('chat seam: 503 without chat.cjs, and parsed HTTP reaches createChat(ports) when it exists', async t => {
  // P1's chat.cjs is merged now, so point at a missing module to check the 503 path.
  const none = await withServer(t, { env: { EVENT_CHAT_MODULE: join(__dirname, 'missing', 'chat.cjs') } });
  const early = client(none.origin);
  const unavailable = await early.post('/v1/ai/conversations', { mode: 'guided' });
  assert.equal(unavailable.status, 503);
  assert.equal(unavailable.body.code, 'AI_UNAVAILABLE');
  assert.equal(unavailable.body.retryable, true);
  assert.ok(unavailable.body.requestId);
  assert.equal((await early.get('/v1/health')).body.ai.provider, 'unconfigured');

  const { origin } = await withServer(t, { env: { EVENT_CHAT_MODULE: join(__dirname, 'fake-chat.cjs') } });
  const api = client(origin);
  const open = await api.post('/v1/ai/conversations', { mode: 'guided' });
  assert.equal(open.status, 201);
  assert.equal(open.body.deviceId, api.device);
  assert.deepEqual(open.body.body, { mode: 'guided' });
  assert.deepEqual(open.body.portNames, ['confirmFacts', 'getOpportunity', 'hasAiConsent', 'previewBenefits', 'readFacts', 'readJobContext',
    'saveJobTask', 'searchBangkokServices', 'searchJobs']);
  const empty = await fetch(origin + '/v1/ai/conversations', { method: 'POST', headers: { 'X-Device-Id': api.device } });
  assert.equal(empty.status, 201, 'the body is optional when opening');
  const sent = await api.post('/v1/ai/conversations/conv-1/messages', { text: 'หางานแถวบางนา' });
  assert.equal(sent.status, 200);
  assert.equal(sent.body.conversationId, 'conv-1');
  assert.equal(sent.body.echo.text, 'หางานแถวบางนา');
  assert.ok(sent.body.sourceUrl.startsWith(origin + '/'), 'ports build source URLs from the origin of the current request: ' + sent.body.sourceUrl);
  const broken = await fetch(origin + '/v1/ai/conversations/conv-1/messages', { method: 'POST', headers: { 'X-Device-Id': api.device, 'Content-Type': 'application/json' }, body: '{bad' });
  assert.equal(broken.status, 400);
  const rejected = await api.post('/v1/ai/conversations/conv-1/actions/act%201', { decision: 'reject' });
  assert.equal(rejected.body.actionId, 'act 1');
  assert.equal((await api.post('/v1/ai/conversations/conv-1/actions/a1', { decision: 'confirm' })).body.code, 'CONSENT_REQUIRED');
  await api.consent();
  const confirmed = await api.post('/v1/ai/conversations/conv-1/actions/a1', { decision: 'confirm' });
  assert.equal(confirmed.status, 200);
  assert.equal(confirmed.body.status, 'done');
  const again = await api.post('/v1/ai/conversations/conv-1/actions/a1', { decision: 'confirm' });
  assert.equal(again.body.result.id, confirmed.body.result.id);
  assert.equal((await api.get('/v1/tasks')).body.items.length, 1);
  assert.deepEqual((await api.get('/v1/health')).body.ai, { provider: 'unconfigured', agent: 'createChat', fallback: 'rules' });
  const live = await withServer(t, { env: { EVENT_CHAT_MODULE: join(__dirname, 'fake-chat.cjs'), AI_BASE_URL: 'https://provider.example/v1', AI_MODEL: 'test-model' } });
  const health = (await client(live.origin).get('/v1/health')).body.ai;
  assert.deepEqual(health, { provider: 'openai-responses', model: 'test-model', agent: 'createChat' }, 'health shows the configured provider and model, never the key');
});
