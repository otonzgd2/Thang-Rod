'use strict';
// P1 evidence run: the AI module on a scratch copy of the real demo catalogue.
//   node contracts/event/ai/evidence/run-evidence.cjs            live provider from .env
//   node contracts/event/ai/evidence/run-evidence.cjs --timeout  provider that never answers (fallback evidence)
// Scope: module level (createChat + ports). This is NOT the HTTP route or the Android app.
// Facts, consent and tasks use in-memory scratch ports; jobs use the SQLite copy; the key is never printed.
const fs = require('node:fs');
const os = require('node:os');
const http = require('node:http');
const { join } = require('node:path');
const { execSync } = require('node:child_process');

const root = join(__dirname, '..', '..', '..', '..');
const mode = process.argv.includes('--timeout') ? 'timeout' : 'live';

function readEnv() {
  const env = {};
  const file = join(root, '.env');
  if (!fs.existsSync(file)) return env;
  for (const line of fs.readFileSync(file, 'utf8').split(/\r?\n/)) {
    const m = line.match(/^([A-Z_]+)=(.*)$/);
    if (m) env[m[1]] = m[2].trim();
  }
  return env;
}

async function main() {
  const env = readEnv();
  let hang;
  if (mode === 'timeout') {
    hang = http.createServer(() => {}); // accepts the request and never answers
    await new Promise(resolve => hang.listen(0, '127.0.0.1', resolve));
    Object.assign(env, { AI_BASE_URL: 'http://127.0.0.1:' + hang.address().port + '/v1', AI_MODEL: 'timeout-probe', AI_TIMEOUT_MS: '1000' });
  }

  const scratch = join(os.tmpdir(), 'p1-evidence-catalogue.db');
  fs.copyFileSync(join(root, 'docs/entities/database-script/demo/catalogue.db'), scratch);
  const { seedMinburiPitchJobs } = require(join(root, 'contracts/fixtures/seed-minburi-pitch-jobs.js'));
  const seeded = seedMinburiPitchJobs(scratch);
  const { openJobCatalogue } = require(join(root, 'contracts/adapters/job-catalogue.js'));
  const { createChat } = require(join(root, 'contracts/event/ai/chat.cjs'));
  const pitch = require(join(root, 'contracts/fixtures/minburi-pitch-demo.json'));
  const persona = pitch.demoPersonas['minburi-mother'];
  const catalogue = openJobCatalogue(scratch);
  const all = catalogue.all();
  const KITCHEN = new Set(['ทำอาหาร', 'ช่วยงานครัว']);

  const devices = new Map();
  const device = id => {
    if (!devices.has(id)) devices.set(id, { facts: { ...persona.facts }, version: 1, confirmed: new Map(), tasks: new Map() });
    return devices.get(id);
  };
  const evaluate = facts => pitch.moneyPrograms
    .filter(p => p.conditions.every(c => c.op === 'eq' && facts[c.fact] === c.value))
    .map(p => ({ id: p.id, title: p.title, status: p.resultIfMet, amount: { basis: 'none', note: p.amount.note }, dataStatus: p.dataStatus, rulesVersion: p.version }));

  const ports = {
    hasAiConsent: async () => true,
    readJobContext: async () => ({ district: persona.profile.district, skills: persona.profile.skills }),
    searchJobs: async f => ({ items: all.filter(o => o.mapGroup === 'job'
      && (!f.district || o.location.district === f.district)
      && (!f.workMode || o.location.workMode === f.workMode)
      && (!f.kitchenOnly || (o.skills.some(s => KITCHEN.has(s)) && !o.skills.includes('ทำความสะอาด')))
      && (!f.skills || o.skills.some(s => f.skills.includes(s)))
      && !(f.excludeIds || []).includes(o.id)) }),
    getOpportunity: async id => catalogue.get(id) ?? null,
    saveJobTask: async (deviceId, opportunityId) => {
      const d = device(deviceId);
      if (!d.tasks.has(opportunityId)) d.tasks.set(opportunityId, { id: 'task-' + (d.tasks.size + 1), opportunityId });
      return { status: 201, body: d.tasks.get(opportunityId) };
    },
    readFacts: async deviceId => ({ facts: { ...device(deviceId).facts }, version: String(device(deviceId).version) }),
    previewBenefits: async (deviceId, facts) => ({ items: evaluate(facts) }),
    searchBangkokServices: async () => ({ available: true, items: [], notice: 'module evidence run: Bangkok services port not connected' }),
    confirmFacts: async (deviceId, actionId, facts, expectedVersion) => {
      const d = device(deviceId);
      if (d.confirmed.has(actionId)) return d.confirmed.get(actionId);
      if (expectedVersion !== String(d.version)) return { status: 409, body: { code: 'CONFLICT', message: 'ข้อมูลเปลี่ยนแล้ว' } };
      Object.assign(d.facts, facts);
      d.version += 1;
      const result = { status: 200, body: { facts: { ...d.facts }, version: String(d.version) } };
      d.confirmed.set(actionId, result);
      return result;
    }
  };

  const logs = [];
  const chat = createChat(ports, { env, log: entry => logs.push(entry) });
  const steps = [];
  const record = (kind, input, r, ms) => steps.push({ kind, input, ms, status: r.status, body: r.body });

  async function conversation(deviceId, script) {
    const opened = await chat.open({ deviceId, body: { mode: 'guided' } });
    const id = opened.body.conversationId;
    let last;
    for (const step of script) {
      const t0 = Date.now();
      if (step.say) {
        last = await chat.send({ deviceId, conversationId: id, body: { text: step.say } });
        record('send', step.say, last, Date.now() - t0);
      } else {
        const actionId = step.pick(last.body);
        const r = await chat.decide({ deviceId, conversationId: id, actionId, body: { decision: step.decide } });
        record('decide', step.label + ' -> ' + step.decide, r, Date.now() - t0);
      }
    }
  }

  const factAction = body => body.pendingActions.find(a => a.tool === 'update_facts')?.id;
  const firstSave = body => body.opportunityLinks?.find(l => l.actionId)?.actionId;
  let savedAction;
  await conversation('evidence-minburi', [
    { say: 'น้ำท่วมร้านข้าวแกงที่มีนบุรีค่ะ อุปกรณ์เสียหาย อยากเช็กสิทธิและหางานไปด้วย' },
    { say: 'ได้รับผลกระทบ' },
    { decide: 'reject', label: 'update_facts (บ้านได้รับผลกระทบ)', pick: factAction },
    { say: 'บ้านโดนน้ำท่วมเสียหายจริงค่ะ' },
    { decide: 'confirm', label: 'update_facts (บ้านได้รับผลกระทบ)', pick: factAction },
    { say: 'ขอดูงานแม่บ้านหรืองานครัวในมีนบุรี' },
    { say: 'ทำครัวอย่างเดียวค่ะ' },
    { decide: 'confirm', label: 'create_task (งานแรก)', pick: body => (savedAction = firstSave(body)) },
    { decide: 'confirm', label: 'create_task (งานเดิม ยืนยันซ้ำ)', pick: () => savedAction }
  ]);
  await conversation('evidence-no-damage', [
    { say: 'ร้านที่มีนบุรีโดนน้ำท่วม อุปกรณ์เสียหาย แต่บ้านไม่ท่วมค่ะ อยากเช็กสิทธิ' }
  ]);
  await conversation('evidence-bangna', [
    { say: 'หางานแถวบางนา' },
    { say: 'ดูงานอื่น' },
    { say: 'OTP 482913 หางานแถวประเวศ' }
  ]);
  catalogue.close();
  if (hang) {
    hang.closeAllConnections(); // the probe never answers, so drop its sockets before closing
    hang.close();
  }

  let sha = 'unknown';
  try { sha = execSync('git rev-parse --short HEAD', { cwd: root }).toString().trim(); } catch {}
  const meta = {
    mode, sha, at: new Date().toISOString(), model: mode === 'live' ? env.AI_MODEL || '(not configured)' : 'timeout-probe',
    apiStyle: env.AI_API_STYLE || 'responses', catalogue: 'scratch copy of docs/entities/database-script/demo/catalogue.db + seed-minburi-pitch-jobs',
    seeded, scope: 'module level (createChat + ports); not HTTP, not Android',
    tasks: Object.fromEntries([...devices].map(([id, d]) => [id, [...d.tasks.values()]])),
    facts: Object.fromEntries([...devices].map(([id, d]) => [id, d.facts])),
    providerErrors: logs.filter(l => l.providerError).map(l => l.providerError),
    // Only module responses count; the step input records what the user typed.
    otpInOutput: JSON.stringify(steps.map(s => s.body)).includes('482913'), otpInLogs: JSON.stringify(logs).includes('482913')
  };
  const out = join(__dirname, 'minburi-' + mode);
  fs.writeFileSync(out + '.json', JSON.stringify({ meta, steps, logs }, null, 2));
  fs.writeFileSync(out + '.md', markdown(meta, steps));
  console.log('wrote ' + out + '.md');
}

function markdown(meta, steps) {
  const lines = [
    '# หลักฐาน P1: เส้นแม่มีนบุรี (' + meta.mode + ')', '',
    '- SHA: `' + meta.sha + '` · เวลา: ' + meta.at, '- โมเดล: `' + meta.model + '` (' + meta.apiStyle + ')',
    '- ข้อมูล: ' + meta.catalogue + ' (เพิ่ม ' + meta.seeded.inserted + '/' + meta.seeded.total + ' รายการพิช)',
    '- ขอบเขต: ' + meta.scope, '- provider error: ' + (meta.providerErrors.join(', ') || 'ไม่มี'),
    '- OTP 482913 อยู่ใน output: ' + meta.otpInOutput + ' · อยู่ใน log: ' + meta.otpInLogs,
    '- task ที่บันทึก: ' + JSON.stringify(meta.tasks), '- facts หลังจบ: ' + JSON.stringify(meta.facts), ''
  ];
  steps.forEach((s, i) => {
    const b = s.body || {};
    lines.push('## ' + (i + 1) + '. ' + (s.kind === 'send' ? 'ผู้ใช้: ' : 'กด ') + s.input, '');
    if (s.kind === 'decide') {
      lines.push('- HTTP ' + s.status + ' · ' + (b.status || b.code) + (b.result?.id ? ' · task ' + b.result.id : ''), '');
      return;
    }
    lines.push('- aiStatus `' + b.aiStatus + '` · guard `' + b.guard?.kind + '` · เครื่องมือ ' + (b.toolCalls || []).map(t => '`' + t.tool + '`').join(', ') + ' · ' + s.ms + ' ms');
    if (b.maskedText) lines.push('- maskedText: ' + b.maskedText);
    if (b.jobSearch) lines.push('- jobSearch: `' + JSON.stringify(b.jobSearch) + '`');
    for (const l of b.opportunityLinks || []) lines.push('- งาน: ' + l.title + ' · ' + l.dataStatus + ' · ' + (l.money?.min ?? '') + '–' + (l.money?.max ?? '') + ' ' + (l.money?.unit || '') + ' · `' + l.opportunityId + '`');
    for (const x of b.benefitLinks || []) lines.push('- สิทธิที่ควรตรวจต่อ: ' + x.title + ' · ' + x.status + ' · ' + (x.amount?.note || 'รอตรวจยอด'));
    if (b.pendingActions?.length) lines.push('- ปุ่มรอยืนยัน: ' + b.pendingActions.map(a => a.tool + ' "' + a.label + '"').join(' · '));
    if (b.step) lines.push('- คำถามถัดไป: ' + b.step.question);
    lines.push('', '> ' + String(b.reply || '').split('\n').join('\n> '), '');
  });
  return lines.join('\n');
}

main().catch(error => {
  console.error('evidence run failed: ' + error.message);
  process.exitCode = 1;
});
