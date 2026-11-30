// Port-level tests: the nine ports P1 receives in createChat(ports), against the real catalogue copy.
// Run: node --test contracts/event/backend/test/
const test = require('node:test');
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');
const { join } = require('node:path');
const { scratchDir, cleanup, createInProcess, giveConsent } = require('./helpers.cjs');

function setup(t, options = {}) {
  const dir = scratchDir();
  const env = createInProcess({ dir, ...options });
  t.after(() => { env.close(); cleanup(dir); });
  return { dir, ...env };
}
const KITCHEN = ['ทำอาหาร', 'ช่วยงานครัว'];

test('searchJobs: multi-skill returns listings with at least one exact skill and stays in the district', async t => {
  const { ports } = setup(t);
  const { items } = await ports.searchJobs({ district: 'มีนบุรี', skills: ['ช่วยงานครัว', 'ทำความสะอาด'] });
  assert.ok(items.length >= 4, 'two kitchen and two housekeeping listings are prepared for Min Buri');
  assert.ok(items.every(i => i.location.district === 'มีนบุรี'));
  assert.ok(items.every(i => i.skills.some(s => ['ช่วยงานครัว', 'ทำความสะอาด'].includes(s))));
  assert.ok(items.some(i => i.skills.includes('ช่วยงานครัว')) && items.some(i => i.skills.includes('ทำความสะอาด')));
  assert.ok(items.every(i => i.provenance.dataStatus === 'mock'), 'mock status is preserved');
});

test('searchJobs: Min Buri has at least two housekeeping and two kitchen listings', async t => {
  const { ports } = setup(t);
  const clean = (await ports.searchJobs({ district: 'มีนบุรี', skills: ['ทำความสะอาด'] })).items;
  const kitchen = (await ports.searchJobs({ district: 'มีนบุรี', kitchenOnly: true })).items;
  assert.ok(clean.length >= 2, 'housekeeping: ' + clean.length);
  assert.ok(kitchen.length >= 2, 'kitchen: ' + kitchen.length);
});

test('searchJobs: kitchenOnly replaces the skill filter and never returns housekeeping', async t => {
  const { ports } = setup(t);
  const { items } = await ports.searchJobs({ district: 'มีนบุรี', skills: ['ทำความสะอาด'], kitchenOnly: true });
  assert.ok(items.length >= 2);
  for (const item of items) {
    assert.ok(item.skills.some(s => KITCHEN.includes(s)), item.title);
    assert.ok(!item.skills.includes('ทำความสะอาด') && !/แม่บ้าน/.test(item.title), item.title);
  }
});

test('searchJobs: no match is empty and never invents rows', async t => {
  const { ports } = setup(t);
  assert.deepEqual((await ports.searchJobs({ district: 'มีนบุรี', skills: ['ทักษะที่ไม่มีอยู่จริง'] })).items, []);
  assert.deepEqual((await ports.searchJobs({ district: 'ไม่มีเขตนี้' })).items, []);
});

test('searchJobs: the caller can widen explicitly by leaving the district out', async t => {
  const { ports } = setup(t);
  const narrow = await ports.searchJobs({ district: 'มีนบุรี', kitchenOnly: true, limit: 100 });
  const wide = await ports.searchJobs({ kitchenOnly: true, limit: 100 });
  assert.ok(wide.items.length > narrow.items.length);
  assert.ok(new Set(wide.items.map(i => i.location.district)).size > 1);
});

test('searchJobs: shift, workMode and shown IDs', async t => {
  const { ports } = setup(t);
  const text = i => i.title + i.conditions.join(' ');
  const morning = (await ports.searchJobs({ district: 'มีนบุรี', shift: 'morning', limit: 100 })).items;
  assert.ok(morning.some(i => /เช้า/.test(text(i))), 'morning listings are found');
  assert.ok(morning.some(i => !/เช้า|บ่าย|เย็น|ดึก|กลางคืน|หลังเลิกงาน/.test(text(i))), 'listings without a stated shift stay (S1)');
  assert.ok(!morning.some(i => /ช่วงเย็น|กะเย็น/.test(text(i)) && !/เช้า/.test(text(i))), 'a listing for another shift is dropped');
  const evening = (await ports.searchJobs({ district: 'มีนบุรี', shift: 'evening', limit: 100 })).items;
  assert.ok(!evening.some(i => /ช่วงเช้า/.test(text(i)) && !/เย็น/.test(text(i))), 'evening drops morning-only listings');
  assert.deepEqual((await ports.searchJobs({ district: 'มีนบุรี', workMode: 'remote' })).items, []);
  const all = (await ports.searchJobs({ district: 'มีนบุรี', skills: ['ช่วยงานครัว'] })).items;
  const again = await ports.searchJobs({ district: 'มีนบุรี', skills: ['ช่วยงานครัว'], excludeIds: [all[0].id] });
  assert.equal(again.excluded, 1);
  assert.ok(again.items.every(i => i.id !== all[0].id));
});

test('searchJobs: Bang Na returns the 60 mock jobs and each carries a source URL on the request origin', async t => {
  const { ports } = setup(t);
  const { items, totalCount } = await ports.searchJobs({ district: 'บางนา' });
  assert.equal(totalCount, 60);
  assert.equal(items.length, 60, 'without a limit every match is returned, so the chat count is right');
  assert.equal((await ports.searchJobs({ district: 'บางนา', limit: 3 })).items.length, 3);
  assert.ok(items.every(i => i.provenance.sourceUrl.includes(i.id)));
});

test('getOpportunity: null for unknown, the record for open and closed listings', async t => {
  const { ports, dir } = setup(t);
  const [first] = (await ports.searchJobs({ district: 'มีนบุรี', kitchenOnly: true })).items;
  assert.equal((await ports.getOpportunity(first.id)).id, first.id);
  assert.equal(await ports.getOpportunity('does-not-exist'), null);
  const db = new DatabaseSync(join(dir, 'catalogue.db'));
  db.prepare("UPDATE job_posting SET status = 'closed' WHERE id = ?").run(first.id);
  db.close();
  const closed = await ports.getOpportunity(first.id);
  assert.equal(closed.id, first.id);
  assert.equal(closed.status, 'closed');
  assert.ok(!(await ports.searchJobs({ district: 'มีนบุรี', kitchenOnly: true })).items.some(i => i.id === first.id), 'closed listings are not offered');
});

test('saveJobTask: needs core consent, unknown is 404, closed is 409 with no task, repeat returns the same task', async t => {
  const { ports, service, dir } = setup(t);
  const device = 'device-save-0001';
  const [a, b] = (await ports.searchJobs({ district: 'มีนบุรี', kitchenOnly: true })).items;
  assert.equal((await ports.saveJobTask(device, a.id)).status, 403);
  assert.equal((await ports.saveJobTask(device, a.id)).body.code, 'CONSENT_REQUIRED');
  await giveConsent(service, device);
  assert.equal((await ports.saveJobTask(device, 'does-not-exist')).status, 404);
  const first = await ports.saveJobTask(device, a.id);
  assert.equal(first.status, 201);
  assert.equal(first.body.opportunityId, a.id);
  assert.equal(first.body.reportedBy, 'user');
  const again = await ports.saveJobTask(device, a.id);
  assert.equal(again.body.id, first.body.id);
  assert.equal(service.listTasks(device).body.items.length, 1);
  const db = new DatabaseSync(join(dir, 'catalogue.db'));
  db.prepare("UPDATE job_posting SET status = 'closed' WHERE id = ?").run(b.id);
  db.close();
  const closed = await ports.saveJobTask(device, b.id);
  assert.equal(closed.status, 409);
  assert.match(closed.body.message, /ปิดรับแล้ว/);
  assert.equal(service.listTasks(device).body.items.length, 1, 'a closed listing creates no task');
  assert.equal((await ports.saveJobTask(device, a.id)).body.id, first.body.id, 'an already saved listing stays saved');
});

test('readJobContext: profile district first, then ThaID district, no personal data, nothing without core consent', async t => {
  const { ports, service } = setup(t);
  const device = 'device-context-1';
  assert.deepEqual(await ports.readJobContext(device), {});
  await giveConsent(service, device, { gov: true });
  service.putProfile(device, { displayName: 'ชื่อที่ไม่ควรส่ง', district: 'เขตบางนา', skills: ['ทำอาหาร'], hoursPerWeek: '20-40' });
  const context = await ports.readJobContext(device);
  assert.deepEqual(context, { district: 'บางนา', districtSource: 'profile', skills: ['ทำอาหาร'], hoursPerWeek: '20-40' });
  assert.ok(!JSON.stringify(context).includes('ชื่อที่ไม่ควรส่ง'));
  await giveConsent(service, 'device-context-2', { gov: true });
  service.putProfile('device-context-2', { skills: ['ทำอาหาร'] });
  const link = service.startGovLink('device-context-2').body;
  assert.equal(service.finishGovLink('device-context-2', { state: link.state, code: 'mock-code' }).status, 200);
  assert.deepEqual(await ports.readJobContext('device-context-2'), { district: 'ปทุมวัน', districtSource: 'thaid', skills: ['ทำอาหาร'], hoursPerWeek: undefined });
  service.putProfile('device-context-2', { district: 'บางนา', skills: ['ทำอาหาร'] });
  assert.equal((await ports.readJobContext('device-context-2')).district, 'ปทุมวัน', 'the district ThaID filled stays while connected');
  service.deleteGovLink('device-context-2');
  assert.equal((await ports.readJobContext('device-context-2')).district, undefined, 'disconnecting gives the earlier value back');
  await giveConsent(service, 'device-context-3');
  assert.equal((await ports.readJobContext('device-context-3')).district, undefined, 'unknown district is left for the AI to ask');
});

test('previewBenefits never writes, and answers follow the provisional facts', async t => {
  const { ports, service } = setup(t);
  const device = 'device-preview-1';
  await giveConsent(service, device);
  service.loadPersona(device, 'minburi-mother');
  const before = await ports.readFacts(device);
  const damaged = await ports.previewBenefits(device, { pitchFloodHomeDamaged: true });
  assert.ok(damaged.items.some(i => i.moneyId === 'demo_flood_household'));
  const household = damaged.items.find(i => i.moneyId === 'demo_flood_household');
  assert.equal(household.id, 'demo_flood_household', 'MoneyItem id is what P1 maps to benefitLinks.moneyId');
  for (const field of ['title', 'status', 'amount', 'dataStatus', 'kind', 'rulesVersion']) assert.ok(household[field] !== undefined, field);
  assert.equal(household.dataStatus, 'mock');
  assert.equal(household.amount.basis, 'none');
  assert.match(household.amount.note, /รอตรวจ/);
  assert.ok(damaged.items.some(i => i.moneyId === 'demo_flood_equipment'), 'confirmed equipment answer still counts');
  const dry = await ports.previewBenefits(device, { pitchFloodHomeDamaged: false });
  assert.ok(!dry.items.some(i => i.moneyId === 'demo_flood_household'), 'a home that was not flooded returns no home item');
  assert.deepEqual(await ports.readFacts(device), before, 'preview must not write');
  assert.equal(damaged.stored, false);
  const asked = await ports.previewBenefits(device, {});
  assert.equal(asked.nextQuestion.fact, 'pitchFloodHomeDamaged', 'with the flood case open, the home question comes first');
  assert.equal(asked.nextQuestion.moneyId, 'demo_flood_household');
  await giveConsent(service, 'device-preview-2');
  const general = await ports.previewBenefits('device-preview-2', {});
  assert.ok(general.nextQuestion && !general.nextQuestion.fact.startsWith('pitch'), 'without the flood case, the flood question is not pushed: ' + general.nextQuestion?.fact);
  const bad = await ports.previewBenefits(device, { work: 'ไม่ใช่ตัวเลือก' });
  assert.equal(bad.invalid.length, 1);
});

test('confirmFacts: consent, write once, retry, stale and conflict', async t => {
  const { ports, service } = setup(t);
  const device = 'device-confirm-1';
  const denied = await ports.confirmFacts(device, 'act-1', { pitchFloodHomeDamaged: true }, 'v0');
  assert.equal(denied.status, 403);
  assert.equal(denied.body.code, 'CONSENT_REQUIRED');
  assert.deepEqual(await ports.readFacts(device), { facts: {}, version: 'v0' }, 'a refused write leaves nothing');
  await giveConsent(service, device);
  const { version } = await ports.readFacts(device);
  const invalid = await ports.confirmFacts(device, 'act-bad', { pitchFloodHomeDamaged: 'yes' }, version);
  assert.equal(invalid.status, 422);
  const first = await ports.confirmFacts(device, 'act-1', { pitchFloodHomeDamaged: true }, version);
  assert.equal(first.status, 200);
  assert.deepEqual(first.body.changed, ['pitchFloodHomeDamaged']);
  assert.equal(first.body.facts.pitchFloodHomeDamaged, true);
  assert.notEqual(first.body.version, version);
  const retry = await ports.confirmFacts(device, 'act-1', { pitchFloodHomeDamaged: true }, version);
  assert.deepEqual(retry, first, 'the same actionId returns the first result');
  assert.equal((await ports.readFacts(device)).version, first.body.version, 'retry does not bump the version');

  const stale = await ports.confirmFacts(device, 'act-old', { pitchFloodHomeDamaged: false }, version);
  assert.equal(stale.status, 409);
  assert.equal((await ports.readFacts(device)).facts.pitchFloodHomeDamaged, true, 'a stale action must not overwrite the newer value');
  const harmless = await ports.confirmFacts(device, 'act-other', { pitchFloodEquipmentDamaged: false }, version);
  assert.equal(harmless.status, 200, 'an old version that does not contradict newer facts still applies');
  const afterStale = await ports.confirmFacts(device, 'act-old', { pitchFloodHomeDamaged: false }, version);
  assert.equal(afterStale.status, 409, 'a refused action is not cached as done');

  await service.postConsent(device, { noticeVersion: require('../../../fixtures/reference.json').privacyNotice.version, ageConfirmed: true, purposes: { core: false } });
  const noConsent = await ports.confirmFacts(device, 'act-late', { pitchFloodHomeDamaged: false }, undefined);
  assert.equal(noConsent.status, 403, 'consent is checked again at write time');
  assert.equal((await ports.confirmFacts(device, 'act-1', {}, version)).status, 200, 'an earlier action still replays its first result');
  assert.equal((await ports.readFacts(device)).facts.pitchFloodHomeDamaged, true);
});

test('confirmed facts are the only thing Home reads: reject (no port call) keeps old values', async t => {
  const { ports, service } = setup(t);
  const device = 'device-reject-1';
  await giveConsent(service, device);
  service.loadPersona(device, 'minburi-mother');
  const before = await ports.readFacts(device);
  await ports.previewBenefits(device, { pitchFloodHomeDamaged: true });
  assert.deepEqual(await ports.readFacts(device), before);
  const overview = service.moneyOverview(device).body;
  assert.ok(!overview.items.some(i => i.id === 'demo_flood_household' && ['likely', 'check'].includes(i.status)));
  const confirmed = await ports.confirmFacts(device, 'act-home', { pitchFloodHomeDamaged: true }, before.version);
  assert.equal(confirmed.status, 200);
  assert.equal(service.moneyOverview(device).body.items.find(i => i.id === 'demo_flood_household').status, 'check');
});

test('devices are isolated', async t => {
  const { ports, service } = setup(t);
  await giveConsent(service, 'device-iso-aaaa');
  await ports.confirmFacts('device-iso-aaaa', 'x1', { pitchFloodHomeDamaged: true }, 'v0');
  const [job] = (await ports.searchJobs({ district: 'มีนบุรี', kitchenOnly: true })).items;
  await ports.saveJobTask('device-iso-aaaa', job.id);
  assert.deepEqual(await ports.readFacts('device-iso-bbbb'), { facts: {}, version: 'v0' });
  assert.equal(service.listTasks('device-iso-bbbb').body.items.length, 0);
  assert.equal(await ports.hasAiConsent('device-iso-bbbb'), false);
  assert.equal(service.getConsents('device-iso-bbbb').body.needsRenewal, true);
  assert.equal(service.getConsents('device-iso-aaaa').body.needsRenewal, false);
  assert.equal((await ports.saveJobTask('device-iso-bbbb', job.id)).status, 403);
});

test('hasAiConsent follows the ai purpose and its withdrawal', async t => {
  const { ports, service } = setup(t);
  const device = 'device-ai-0001';
  assert.equal(await ports.hasAiConsent(device), false);
  await giveConsent(service, device, { ai: false });
  assert.equal(await ports.hasAiConsent(device), false);
  await giveConsent(service, device, { ai: true });
  assert.equal(await ports.hasAiConsent(device), true);
  service.addMemory(device, { text: 'ชอบงานช่วงเช้า' });
  assert.equal(service.listMemory(device).body.items.length, 1);
  await giveConsent(service, device, { ai: false });
  assert.equal(await ports.hasAiConsent(device), false);
  assert.equal(service.listMemory(device).body.items.length, 1, 'user-written memory is not what the assistant remembered');
});

test('searchBangkokServices: curated rows with sources, empty on no match, nothing invented when unavailable', async t => {
  const { ports, service } = setup(t);
  const found = await ports.searchBangkokServices('device-svc-0001', { query: 'ผู้สูงอายุ' });
  assert.equal(found.available, true);
  assert.ok(found.items.length > 0);
  for (const item of found.items) {
    assert.equal(item.dataStatus, 'curated_reference');
    assert.ok(item.sources.length > 0 && item.sources.every(s => /^https?:\/\//.test(s.url)));
    assert.match(item.researchedAt, /^\d{4}-\d{2}-\d{2}$/);
  }
  assert.match(found.notice, /ไม่ใช่การยืนยันสิทธิ/);
  const none = await ports.searchBangkokServices('device-svc-0001', { query: 'zzzzqqqq' });
  assert.equal(none.available, true);
  assert.deepEqual(none.items, []);
  const all = await ports.searchBangkokServices('device-svc-0001', {});
  assert.equal(all.items.length, 25);
  const byId = await ports.searchBangkokServices('device-svc-0001', { id: all.items[0].id });
  assert.equal(byId.items.length, 1);
  assert.deepEqual(service.bangkokServicesResult({ query: 'ผู้สูงอายุ' }).items.map(i => i.id), found.items.map(i => i.id), 'HTTP and port use one set');
});
