// QA: Min Buri flow over HTTP against the running API, using the calls P2's app makes.
// Writes every request and response to qa-minburi.json and a pass/fail table to qa-minburi.md.
const fs = require('node:fs');
const { randomUUID } = require('node:crypto');
const origin = process.env.QA_ORIGIN || 'http://127.0.0.1:8080';
const tag = process.env.QA_TAG || '';
const log = [];
const results = [];

function client() {
  const device = 'qa-p1-' + randomUUID();
  return async (method, path, body) => {
    const res = await fetch(origin + path, {
      method, headers: { 'X-Device-Id': device, ...(body ? { 'Content-Type': 'application/json' } : {}) },
      body: body ? JSON.stringify(body) : undefined, signal: AbortSignal.timeout(60000)
    });
    let json; try { json = await res.json(); } catch { json = null; }
    log.push({ device: device.slice(-6), method, path, body, status: res.status, response: json });
    return { status: res.status, body: json };
  };
}
const check = (id, title, ok, input, evidence) => results.push({ id, title, ok: Boolean(ok), input, evidence });

async function consent(api, ai = true) {
  const notice = (await api('GET', '/v1/privacy/notice')).body;
  return api('POST', '/v1/me/consents', { noticeVersion: notice.version, ageConfirmed: true, purposes: { core: true, ai, gov: true } });
}
async function chat(api) {
  const id = (await api('POST', '/v1/ai/conversations', { mode: 'free' })).body.conversationId;
  return {
    send: async text => (await api('POST', `/v1/ai/conversations/${id}/messages`, { text })).body,
    decide: async (actionId, decision) => api('POST', `/v1/ai/conversations/${id}/actions/${actionId}`, { decision })
  };
}
const short = t => ({ aiStatus: t.aiStatus, tools: (t.toolCalls || []).map(x => x.tool), jobSearch: t.jobSearch,
  benefitLinks: (t.benefitLinks || []).map(b => ({ moneyId: b.moneyId, title: b.title, status: b.status, dataStatus: b.dataStatus })),
  opportunityLinks: (t.opportunityLinks || []).map(l => ({ id: l.opportunityId, title: l.title, dataStatus: l.dataStatus })),
  pendingActions: (t.pendingActions || []).map(a => ({ tool: a.tool, label: a.label })), step: t.step?.fact, reply: t.reply });

(async () => {
  // MB-1 persona + mock ThaID preview, then load
  let api = client();
  await consent(api);
  const preview = await api('GET', '/v1/demo/personas/minburi-mother');
  check('MB-1a', 'persona preview (GET) is mock and does not write', preview.status === 200 && preview.body?.dataStatus === 'mock',
    'GET /v1/demo/personas/minburi-mother', { status: preview.status, dataStatus: preview.body?.dataStatus, identity: preview.body?.identity?.derived });
  const factsBefore = (await api('GET', '/v1/me/facts')).body;
  const loaded = await api('POST', '/v1/demo/personas/minburi-mother', {});
  check('MB-1b', 'persona load (POST) sets Min Buri profile and mock facts', loaded.status === 200 && loaded.body?.profile?.district === 'มีนบุรี',
    'POST /v1/demo/personas/minburi-mother', { status: loaded.status, district: loaded.body?.profile?.district, facts: loaded.body?.facts, factsBefore });

  // MB-2 flood + job in one message
  let c = await chat(api);
  const t1 = await c.send('น้ำท่วมร้านข้าวแกงที่มีนบุรีค่ะ อุปกรณ์เสียหาย อยากเช็กสิทธิและหางานไปด้วย');
  check('MB-2', 'one message: benefit preview + job search, live AI, mock labels, house question',
    t1.aiStatus === 'ok' && t1.benefitLinks?.some(b => b.moneyId === 'demo_flood_equipment') && t1.jobSearch?.district === 'มีนบุรี'
      && t1.step?.fact === 'pitchFloodHomeDamaged' && /DEMO\s*\/\s*MOCK/.test(t1.reply),
    'น้ำท่วมร้านข้าวแกงที่มีนบุรีค่ะ อุปกรณ์เสียหาย อยากเช็กสิทธิและหางานไปด้วย', short(t1));

  // MB-3 house answer: preview does not write, reject keeps, confirm writes, Home reads back, retry same result
  const t2 = await c.send('ได้รับผลกระทบ');
  const homeAction = t2.pendingActions?.find(a => a.tool === 'update_facts');
  const afterPreview = (await api('GET', '/v1/me/facts')).body;
  check('MB-3a', 'answer shows household card and does not write before confirm',
    t2.benefitLinks?.some(b => b.moneyId === 'demo_flood_household') && afterPreview?.pitchFloodHomeDamaged === undefined,
    'ได้รับผลกระทบ', { turn: short(t2), factsAfterPreview: afterPreview });
  const rej = await c.decide(homeAction.id, 'reject');
  const afterReject = (await api('GET', '/v1/me/facts')).body;
  check('MB-3b', 'reject writes nothing', rej.body?.status === 'rejected' && afterReject?.pitchFloodHomeDamaged === undefined,
    'decide reject ' + homeAction.label, { decide: rej, factsAfterReject: afterReject });
  const t3 = await c.send('บ้านโดนน้ำท่วมเสียหายจริงค่ะ');
  const homeAction2 = t3.pendingActions?.find(a => a.tool === 'update_facts');
  const conf = await c.decide(homeAction2.id, 'confirm');
  const retry = await c.decide(homeAction2.id, 'confirm');
  const afterConfirm = (await api('GET', '/v1/me/facts')).body;
  const money = (await api('GET', '/v1/money')).body;
  check('MB-3c', 'confirm writes once, retry returns the same result, Home (/v1/money) shows the household item',
    conf.body?.status === 'done' && JSON.stringify(retry.body) === JSON.stringify(conf.body) && afterConfirm?.pitchFloodHomeDamaged === true
      && money?.items?.some(i => i.id === 'demo_flood_household'),
    'decide confirm twice: ' + homeAction2.label, { confirm: conf.body, retrySame: JSON.stringify(retry.body) === JSON.stringify(conf.body), facts: afterConfirm,
      moneyItems: money?.items?.map(i => ({ id: i.id, status: i.status })) });

  // MB-4 jobs: housekeeping + kitchen, then kitchen only, save twice
  const t4 = await c.send('ขอดูงานแม่บ้านหรืองานครัวในมีนบุรี');
  const titles4 = (t4.opportunityLinks || []).map(l => l.title);
  check('MB-4a', 'housekeeping and kitchen both shown', titles4.some(t => /แม่บ้าน|ทำความสะอาด/.test(t)) && titles4.some(t => /ครัว|อาหาร/.test(t)),
    'ขอดูงานแม่บ้านหรืองานครัวในมีนบุรี', short(t4));
  const t5 = await c.send('ทำครัวอย่างเดียวค่ะ');
  const titles5 = (t5.opportunityLinks || []).map(l => l.title);
  check('MB-4b', 'kitchen only: no housekeeping left', t5.jobSearch?.kitchenOnly === true && titles5.length > 0 && !titles5.some(t => /แม่บ้าน|ทำความสะอาด/.test(t)),
    'ทำครัวอย่างเดียวค่ะ', short(t5));
  const save = t5.opportunityLinks?.find(l => l.actionId);
  const s1 = await c.decide(save.actionId, 'confirm');
  const s2 = await c.decide(save.actionId, 'confirm');
  const tasks = (await api('GET', '/v1/tasks')).body?.items || [];
  check('MB-4c', 'save then repeat confirm: one task', s1.body?.status === 'done' && s2.body?.result?.id === s1.body?.result?.id
    && tasks.filter(t => t.opportunityId === save.opportunityId).length === 1,
    'decide confirm twice: ' + save.title, { first: s1.body?.result?.id, second: s2.body?.result?.id, tasks: tasks.map(t => ({ id: t.id, opportunityId: t.opportunityId })) });

  // MB-5 house not damaged, said in one sentence (new device)
  api = client();
  await consent(api);
  await api('POST', '/v1/demo/personas/minburi-mother', {});
  c = await chat(api);
  const t6 = await c.send('ร้านที่มีนบุรีโดนน้ำท่วม อุปกรณ์เสียหาย แต่บ้านไม่ท่วมค่ะ อยากเช็กสิทธิ');
  const act6 = t6.pendingActions?.find(a => a.tool === 'update_facts');
  check('MB-5', 'equipment damaged but house not flooded: no household card, action records house=false',
    !t6.benefitLinks?.some(b => b.moneyId === 'demo_flood_household') && t6.benefitLinks?.some(b => b.moneyId === 'demo_flood_equipment')
      && /บ้านไม่ได้รับผลกระทบ/.test(act6?.label || ''),
    'ร้านที่มีนบุรีโดนน้ำท่วม อุปกรณ์เสียหาย แต่บ้านไม่ท่วมค่ะ อยากเช็กสิทธิ', short(t6));

  fs.writeFileSync(process.env.TEMP + '/qa-minburi' + tag + '.json', JSON.stringify({ origin, results, log }, null, 2));
  const md = ['| ID | ผล | กรณี |', '| --- | --- | --- |', ...results.map(r => `| ${r.id} | ${r.ok ? 'PASS' : 'FAIL'} | ${r.title} |`)];
  for (const r of results.filter(r => !r.ok)) md.push('', `### ${r.id} FAIL`, 'input: ' + r.input, '```json', JSON.stringify(r.evidence, null, 2), '```');
  fs.writeFileSync(process.env.TEMP + '/qa-minburi' + tag + '.md', md.join('\n'));
  console.log('QA-MINBURI-DONE');
})().catch(e => { fs.writeFileSync(process.env.TEMP + '/qa-minburi.md', 'CRASH ' + e.stack + '\nlast: ' + JSON.stringify(log.at(-1))); });
