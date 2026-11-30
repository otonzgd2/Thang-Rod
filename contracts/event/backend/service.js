// Event backend domain logic (P3). Every function takes a deviceId and returns { status, body }
// using the shapes in contracts/openapi.yaml. Nothing here talks HTTP, so routes.js and ports.js share it.
const { randomUUID } = require('node:crypto');
const { resolveProfileFacts } = require('../../adapters/profile-facts');
const { normalizeJobText } = require('../../adapters/job-catalogue');

const KITCHEN_SKILLS = ['ทำอาหาร', 'ช่วยงานครัว'];
const HOUSEKEEPING_SKILL = 'ทำความสะอาด';
const SHIFT_WORDS = {
  morning: /ช่วงเช้า|กะเช้า|ภาคเช้า|เช้า/, afternoon: /ช่วงบ่าย|กะบ่าย|บ่าย/,
  evening: /ช่วงเย็น|กะเย็น|ภาคเย็น|เย็น|หลังเลิกงาน/, night: /ช่วงดึก|กะดึก|กลางคืน|ดึก/
};
const SHIFT_ALIAS = { เช้า: 'morning', บ่าย: 'afternoon', เย็น: 'evening', ดึก: 'night', morning: 'morning', afternoon: 'afternoon', evening: 'evening', night: 'night' };
const TASK_STATUS = ['active', 'blocked', 'snoozed', 'finished'];
const BLOCK_REASONS = ['not_understood', 'missing_documents', 'site_broken', 'other'];
const SNOOZE_TEXT = { tomorrow: 'พรุ่งนี้', in_3_days: 'อีก 3 วัน', next_week: 'สัปดาห์หน้า', never: 'ไม่เตือน' };
const OUTCOMES = ['received', 'not_received', 'rejected', 'other'];
const IDEM_TTL_MS = 24 * 60 * 60 * 1000;
const DEFAULT_STEPS = ['ตรวจรายละเอียดและที่มา', 'ติดต่อหรือสอบถามผู้ประกาศ', 'เตรียมเอกสารและสมัคร', 'ติดตามผล (ผู้ใช้แจ้ง)'];
const PROFILE_FIELDS = ['displayName', 'district', 'lat', 'lng', 'skills', 'hoursPerWeek', 'incomeGoalPerMonth', 'goals', 'constraints'];

const result = (status, body) => ({ status, body });
const error = (status, code, message, extra = {}) => result(status, { status, code, message, retryable: status >= 500, ...extra });
const districtName = value => String(value ?? '').trim().replace(/^เขต\s*/, '');
const isStringList = v => Array.isArray(v) && v.length <= 30 && v.every(x => typeof x === 'string' && x.trim().length > 0 && x.length <= 60);

function createService(deps) {
  const { ref, money, catalogue, store, gov, notice, sourceLink, getOrigin, districts, personas, bangkokServices, searchBangkokServices } = deps;
  const clock = deps.clock || (() => new Date());
  const nowIso = () => clock().toISOString();
  const today = () => nowIso().slice(0, 10);
  const districtByName = new Map(districts.map(d => [normalizeJobText(d.name), d]));
  const findDistrict = value => districtByName.get(normalizeJobText(districtName(value)));

  // ---------- consent ----------
  const currentConsent = d => d?.consents.at(-1);
  const hasCore = d => {
    const c = currentConsent(d);
    return Boolean(c && c.purposes.core === true && c.noticeVersion === notice.version);
  };
  const consentRequired = purpose => error(403, 'CONSENT_REQUIRED', purpose === 'ai' ? 'ต้องยินยอมให้ AI ช่วยก่อน' : 'ต้องยินยอมการใช้ข้อมูลก่อนบันทึก', { missingFields: [purpose] });
  const hasPurpose = (d, purpose) => {
    const c = currentConsent(d);
    return Boolean(c && c.purposes[purpose] === true && c.noticeVersion === notice.version);
  };

  function getConsents(deviceId) {
    const items = store.peek(deviceId)?.consents || [];
    const current = items.at(-1);
    const needsRenewal = !current || current.noticeVersion !== notice.version || current.purposes.core !== true;
    return result(200, { current, noticeVersion: notice.version, needsRenewal, items });
  }

  function postConsent(deviceId, body) {
    if (!body || typeof body !== 'object' || !body.purposes || typeof body.purposes !== 'object') {
      return error(400, 'VALIDATION', 'ต้องมี noticeVersion, ageConfirmed และ purposes');
    }
    const d = store.get(deviceId);
    const previous = currentConsent(d);
    const withdrawing = body.purposes.core === false && Boolean(previous?.purposes.core);
    const fields = [body.noticeVersion !== notice.version && 'noticeVersion', body.ageConfirmed !== true && 'ageConfirmed',
      body.purposes.core !== true && !withdrawing && 'purposes.core'].filter(Boolean);
    if (fields.length) return error(422, 'VALIDATION', 'ยังยืนยันความยินยอมไม่ได้', { missingFields: fields });
    const purposes = Object.fromEntries(notice.purposes.map(({ id }) => [id, body.purposes[id] === true]));
    const consent = { id: randomUUID(), purposes, noticeVersion: notice.version, ageConfirmed: true, at: nowIso() };
    d.consents.push(consent);
    // Withdrawing ai removes what the assistant remembered. Withdrawing gov drops the government link.
    if (!purposes.ai) d.memory = d.memory.filter(item => item.source === 'user');
    if (!purposes.gov && d.gov) disconnectGov(d);
    store.commit();
    return result(201, consent);
  }

  // ---------- facts ----------
  const govData = d => (d.gov?.status === 'connected' ? d.gov.data : undefined);
  function resolve(d, includeProvenance = false) {
    const govIdentity = d.gov?.status === 'connected' ? d.gov.identity : undefined;
    return resolveProfileFacts({ ...d, gov: govIdentity ? { connectedAt: d.gov.connectedAt } : undefined },
      { day: today(), govIdentity, includeProvenance });
  }
  const versionOf = d => 'v' + (d.factsVersion || 0);
  const stripUndefined = facts => Object.fromEntries(Object.entries(facts).filter(([, v]) => v !== undefined));

  function readFacts(deviceId) {
    const d = store.peek(deviceId);
    if (!d) return { facts: {}, version: 'v0' };
    return { facts: stripUndefined(resolve(d).facts), version: versionOf(d) };
  }

  function getFacts(deviceId) { return result(200, readFacts(deviceId).facts); }

  // Applies already validated facts. A null value deletes the answer. Returns the keys that changed.
  function applyFacts(d, clean) {
    const changed = [];
    for (const [key, value] of Object.entries(clean)) {
      const before = d.facts[key];
      if (value === undefined) {
        if (before !== undefined) { delete d.facts[key]; delete d.answerDetails[key]; changed.push(key); }
      } else if (before !== value) {
        d.facts[key] = value;
        d.answerDetails[key] = { checkedAt: nowIso(), confirmedSource: 'user' };
        changed.push(key);
      }
    }
    if (changed.length) d.factsVersion = (d.factsVersion || 0) + 1;
    return changed;
  }

  function patchFacts(deviceId, body) {
    if (!body || typeof body !== 'object' || Array.isArray(body)) return error(400, 'VALIDATION', 'ต้องส่งข้อมูลสถานการณ์เป็น object');
    const d = store.get(deviceId);
    if (!hasCore(d)) return consentRequired('core');
    const { errors, clean } = money.validateFacts(body);
    if (errors.length) return error(422, 'VALIDATION', 'ข้อมูลไม่ถูกต้อง', { missingFields: errors });
    applyFacts(d, clean);
    store.commit();
    return result(200, readFacts(deviceId).facts);
  }

  // Port: write confirmed facts once per actionId, only with core consent at write time and a fresh enough version.
  function confirmFacts(deviceId, actionId, facts, expectedVersion) {
    if (typeof actionId !== 'string' || !actionId) return error(400, 'VALIDATION', 'ต้องมี actionId');
    const d = store.get(deviceId);
    const earlier = d.factActions[actionId];
    if (earlier) return result(earlier.status, earlier.body);
    if (!hasCore(d)) return consentRequired('core');
    if (!facts || typeof facts !== 'object' || Array.isArray(facts) || !Object.keys(facts).length) {
      return error(422, 'VALIDATION', 'ไม่มีข้อมูลให้บันทึก', { missingFields: ['facts'] });
    }
    const { errors, clean } = money.validateFacts(facts);
    if (errors.length) return error(422, 'VALIDATION', 'ข้อมูลไม่ถูกต้อง', { missingFields: errors });
    const current = resolve(d).facts;
    if (expectedVersion !== undefined && expectedVersion !== versionOf(d)) {
      // The answers moved on after the offer. Refuse only when this action would overwrite a newer value.
      const clash = Object.entries(clean).filter(([key, value]) => current[key] !== undefined && current[key] !== value).map(([key]) => key);
      if (clash.length) return error(409, 'STALE_DATA', 'ข้อมูลเปลี่ยนไปแล้ว ไม่ได้บันทึกทับ กรุณาตรวจอีกครั้ง', { missingFields: clash });
    }
    const changed = applyFacts(d, clean);
    const body = { facts: stripUndefined(resolve(d).facts), version: versionOf(d), changed, dataStatus: d.demoProfile ? 'mock' : undefined };
    d.factActions[actionId] = { status: 200, body, at: nowIso() };
    store.commit();
    return result(200, body);
  }

  // ---------- money ----------
  const govLinkState = d => (d?.gov?.status === 'connected' ? 'connected' : d?.gov?.status === 'pending' ? 'pending' : 'not_connected');

  function moneyOverview(deviceId) {
    const d = store.peek(deviceId);
    const facts = d ? resolve(d).facts : {};
    return result(200, { ...money.list(facts, d ? govData(d) : undefined), govLink: govLinkState(d) });
  }

  function moneyRoute(deviceId, id) {
    const d = store.peek(deviceId);
    const route = money.route(id, d ? resolve(d).facts : {}, d ? govData(d) : undefined, d?.docsReady?.[id] || []);
    return route ? result(200, route) : error(404, 'NOT_FOUND', 'ไม่พบรายการเงินนี้');
  }

  function patchMoneyRoute(deviceId, id, body) {
    const program = money.programs.find(p => p.id === id);
    if (!program) return error(404, 'NOT_FOUND', 'ไม่พบรายการเงินนี้');
    const d = store.get(deviceId);
    if (!hasCore(d)) return consentRequired('core');
    const ready = body?.documentsReady;
    if (!Array.isArray(ready) || !ready.every(i => Number.isInteger(i) && i >= 0 && i < program.docs.length)) {
      return error(422, 'VALIDATION', 'documentsReady ต้องเป็นลำดับเอกสารที่มีอยู่', { missingFields: ['documentsReady'] });
    }
    d.docsReady[id] = [...new Set(ready)].sort((a, b) => a - b);
    store.commit();
    return moneyRoute(deviceId, id);
  }

  // Port: benefits from confirmed facts plus provisional ones. Nothing is written.
  function previewBenefits(deviceId, provisional) {
    const d = store.peek(deviceId);
    const { errors, clean } = money.validateFacts(provisional || {});
    const facts = { ...(d ? resolve(d).facts : {}), ...clean };
    for (const [key, value] of Object.entries(facts)) if (value === undefined) delete facts[key];
    const listed = money.list(facts, d ? govData(d) : undefined);
    // Items are MoneyItem (id, nextQuestion, ...) as P1 reads them; moneyId mirrors id for benefitLinks.
    // Only items worth checking are listed. A "need" item would show as a card before its question is answered.
    const items = listed.items.filter(item => ['likely', 'check', 'verified'].includes(item.status)).map(item => ({
      ...item, moneyId: item.id,
      amount: item.amount.basis === 'none' && !/รอตรวจ/.test(item.amount.note || '')
        ? { ...item.amount, note: 'รอตรวจยอด · ' + (item.amount.note || '') } : item.amount
    }));
    for (const item of items) if (item.nextQuestion === undefined) delete item.nextQuestion;
    for (const item of items) if (item.alreadyReceiving === undefined) delete item.alreadyReceiving;
    // The next question stays on the topic the person is in: once a scenario fact (the Min Buri flood case) is
    // known, its unanswered question comes before the program-order one (otherwise kidUnder6 is asked first).
    const scenarioFacts = new Set(Object.keys(deps.pitch?.facts || {}));
    const onScenario = [...scenarioFacts].some(key => facts[key] !== undefined);
    const needing = listed.items.filter(item => item.status === 'need' && item.nextQuestion);
    const next = (onScenario && needing.find(item => scenarioFacts.has(item.nextQuestion.fact))) || needing[0];
    return { items, nextQuestion: next ? { ...next.nextQuestion, moneyId: next.id } : undefined, invalid: errors, stored: false };
  }

  // ---------- profile / settings / memory ----------
  function getProfile(deviceId) {
    const d = store.peek(deviceId);
    if (!d?.profile) return error(404, 'NOT_FOUND', 'ยังไม่มีโปรไฟล์');
    const { details } = resolve(d, true);
    return result(200, { ...d.profile, fromGov: d.gov?.status === 'connected' ? d.gov.applied : undefined,
      dataStatus: d.demoProfile ? 'mock' : undefined, factProvenance: details });
  }

  function validateProfile(body) {
    const errors = [];
    if (!body || typeof body !== 'object' || Array.isArray(body)) return { errors: ['body'], clean: {} };
    const clean = {};
    for (const key of PROFILE_FIELDS) {
      const v = body[key];
      if (v === undefined || v === null) continue;
      if (['displayName', 'hoursPerWeek', 'constraints'].includes(key)) typeof v === 'string' && v.length <= 200 ? clean[key] = v : errors.push(key);
      else if (key === 'district') typeof v === 'string' && findDistrict(v) ? clean.district = findDistrict(v).name : errors.push(key);
      else if (['lat', 'lng'].includes(key)) Number.isFinite(v) && Math.abs(v) <= 180 ? clean[key] = v : errors.push(key);
      else if (key === 'incomeGoalPerMonth') Number.isFinite(v) && v >= 0 && v <= 1000000 ? clean[key] = v : errors.push(key);
      else isStringList(v) ? clean[key] = v.map(x => x.trim()) : errors.push(key);
    }
    return { errors, clean };
  }

  function putProfile(deviceId, body) {
    const { errors, clean } = validateProfile(body);
    if (errors.length) return error(422, 'VALIDATION', 'ข้อมูลโปรไฟล์ไม่ถูกต้อง', { missingFields: errors });
    const d = store.get(deviceId);
    if (!hasCore(d)) return consentRequired('core');
    const kept = {};
    // While ThaID is connected, the personal fields it filled and their coordinates stay as they are.
    if (d.gov?.status === 'connected') for (const key of d.gov.applied || []) {
      if (d.profile?.[key] !== undefined) kept[key] = d.profile[key];
      if (key === 'district') for (const k of ['lat', 'lng']) if (d.profile?.[k] !== undefined) kept[k] = d.profile[k];
    }
    const next = { ...clean, ...kept };
    if (next.district && !clean.lat && !kept.lat) {
      const place = findDistrict(next.district);
      next.lat = place.lat; next.lng = place.lng;
    }
    d.profile = next;
    store.commit();
    return getProfile(deviceId);
  }

  function getSettings(deviceId) { return result(200, { largeText: false, ...(store.peek(deviceId)?.settings || {}) }); }
  function patchSettings(deviceId, body) {
    if (!body || typeof body !== 'object' || (body.largeText !== undefined && typeof body.largeText !== 'boolean')) {
      return error(400, 'VALIDATION', 'การตั้งค่าไม่ถูกต้อง');
    }
    const d = store.get(deviceId);
    if (body.largeText !== undefined) d.settings.largeText = body.largeText;
    store.commit();
    return getSettings(deviceId);
  }

  const listMemory = deviceId => result(200, { items: store.peek(deviceId)?.memory || [] });
  function addMemory(deviceId, body) {
    const d = store.get(deviceId);
    if (!hasCore(d)) return consentRequired('core');
    if (!hasPurpose(d, 'ai')) return consentRequired('ai');
    const text = typeof body?.text === 'string' ? body.text.trim() : '';
    if (!text || text.length > 200) return error(422, 'VALIDATION', 'ข้อความต้องไม่ว่างและไม่เกิน 200 ตัวอักษร', { missingFields: ['text'] });
    const item = { id: 'mem_' + randomUUID().slice(0, 8), text, source: 'user', at: nowIso() };
    d.memory.push(item);
    store.commit();
    return result(201, item);
  }
  function deleteMemory(deviceId, id) {
    const d = store.get(deviceId);
    const index = d.memory.findIndex(item => item.id === id);
    if (index < 0) return error(404, 'NOT_FOUND', 'ไม่พบรายการนี้');
    d.memory.splice(index, 1);
    store.commit();
    return result(204, undefined);
  }

  function exportMe(deviceId) {
    const d = store.peek(deviceId);
    const profile = d?.profile ? getProfile(deviceId).body : {};
    return result(200, {
      profile, facts: d ? readFacts(deviceId).facts : {}, settings: getSettings(deviceId).body, tasks: d?.tasks || [],
      consents: d?.consents || [], memory: d?.memory || [],
      govLink: d?.gov ? { status: d.gov.status, provider: d.gov.provider, connectedAt: d.gov.connectedAt, identity: d.gov.identity } : { status: 'not_connected', provider: gov.provider },
      storedFields: ['consents', 'profile', 'facts', 'settings', 'tasks', 'memory'],
      notStored: ['เลขบัตรประชาชนจริง', 'ประวัติการแชตทั้งหมด', 'ข้อความ OTP หรือรหัสผ่าน']
    });
  }
  function deleteMe(deviceId) { store.delete(deviceId); return result(204, undefined); }

  // ---------- government link (mock ThaID) ----------
  const govLinkBody = d => ({ status: govLinkState(d), provider: gov.provider, mock: true, connectedAt: d?.gov?.connectedAt,
    identity: d?.gov?.status === 'connected' ? d.gov.identity : undefined });

  function personaScenario(id) { return personas.scenarioIdentity(id); }
  function withScenarioIdentity(identity, scenario) {
    if (!scenario) return identity;
    const claims = { ...identity.claims, name: scenario.displayName,
      address: { ...identity.claims.address, locality: scenario.registryDistrict, formatted: identity.claims.address.formatted.replace(/เขต\S+/, 'เขต' + scenario.registryDistrict) } };
    return { ...identity, claims, derived: { ...identity.derived, displayName: scenario.displayName, district: scenario.registryDistrict } };
  }

  function getGovLink(deviceId) { return result(200, govLinkBody(store.peek(deviceId))); }

  function startGovLink(deviceId) {
    const d = store.get(deviceId);
    if (!hasCore(d)) return consentRequired('core');
    if (!hasPurpose(d, 'gov')) return consentRequired('gov');
    if (d.gov?.status === 'connected') return result(201, govLinkBody(d));
    const started = gov.start(deviceId);
    d.gov = { status: 'pending', provider: gov.provider, state: started.state };
    store.commit();
    return result(201, { status: 'pending', provider: gov.provider, mock: true, authUrl: started.authUrl, state: started.state });
  }

  function finishGovLink(deviceId, body) {
    if (!body || typeof body.state !== 'string' || typeof body.code !== 'string' || !body.code) {
      return error(422, 'VALIDATION', 'ต้องมี state และ code', { missingFields: ['state', 'code'] });
    }
    const d = store.get(deviceId);
    if (!hasCore(d)) return consentRequired('core');
    if (!hasPurpose(d, 'gov')) return consentRequired('gov');
    const facts = resolve(d).facts;
    const scenario = personaScenario(d.demoProfile?.persona);
    const linked = gov.finish(deviceId, body.state, body.code, facts, { registryDistrict: scenario?.registryDistrict || d.profile?.district }, clock().getTime());
    if (!linked) return error(422, 'VALIDATION', 'การยืนยันตัวตนจำลองไม่ถูกต้องหรือหมดอายุ', { missingFields: ['state'] });
    const identity = withScenarioIdentity(linked.identity, scenario);
    const profile = d.profile || {};
    const applied = [];
    const previous = {};
    if (identity.derived.displayName) { previous.displayName = profile.displayName ?? null; profile.displayName = identity.derived.displayName; applied.push('displayName'); }
    const place = findDistrict(identity.derived.district);
    if (!profile.district && place) {
      previous.district = null; previous.lat = profile.lat ?? null; previous.lng = profile.lng ?? null;
      profile.district = place.name; profile.lat = place.lat; profile.lng = place.lng; applied.push('district');
    }
    d.profile = profile;
    d.gov = { status: 'connected', provider: gov.provider, mock: true, connectedAt: linked.connectedAt, identity: { ...identity, applied }, data: linked.data, applied, previous };
    store.commit();
    return result(200, govLinkBody(d));
  }

  function disconnectGov(d) {
    if (d.gov?.status === 'connected' && d.profile) {
      for (const [key, value] of Object.entries(d.gov.previous || {})) {
        if (value === null) delete d.profile[key]; else d.profile[key] = value;
      }
    }
    delete d.gov;
  }
  function deleteGovLink(deviceId) {
    const d = store.get(deviceId);
    if (!d.gov) return error(404, 'NOT_FOUND', 'ยังไม่ได้เชื่อม ThaID');
    disconnectGov(d);
    store.commit();
    return result(204, undefined);
  }

  // ---------- demo personas ----------
  const sourcesFor = (persona, scenario) => scenario ? [{ field: 'identity', label: 'ThaID จำลอง (DEMO / MOCK)',
    value: scenario.displayName + ' · เขต' + scenario.registryDistrict, checkedAt: '2026-11-29' }] : [];

  function previewPersona(id) {
    const persona = personas.get(id);
    if (!persona) return error(404, 'NOT_FOUND', 'ไม่พบผู้ใช้ตัวอย่างนี้');
    const scenario = personaScenario(id);
    const place = findDistrict(persona.profile.district);
    const profile = { ...persona.profile, lat: place?.lat, lng: place?.lng, dataStatus: 'mock' };
    let identity;
    if (scenario) {
      const state = gov.start('persona:' + id).state;
      identity = withScenarioIdentity(gov.finish('persona:' + id, state, 'preview', persona.facts, { registryDistrict: scenario.registryDistrict }, clock().getTime()).identity, scenario);
    }
    return result(200, { profile, identity, sources: sourcesFor(persona, scenario), dataStatus: 'mock' });
  }

  function loadPersona(deviceId, id, keepPlans) {
    const persona = personas.get(id);
    if (!persona) return error(404, 'NOT_FOUND', 'ไม่พบผู้ใช้ตัวอย่างนี้');
    const d = store.get(deviceId);
    if (!hasCore(d)) return consentRequired('core');
    if (d.gov) disconnectGov(d);
    const place = findDistrict(persona.profile.district);
    d.profile = { ...persona.profile, lat: place?.lat, lng: place?.lng };
    d.facts = { ...persona.facts };
    d.answerDetails = {};
    d.factsVersion = (d.factsVersion || 0) + 1;
    d.factActions = {};
    d.demoProfile = { persona: id, label: persona.label, checkedAt: today() };
    if (!keepPlans) { d.tasks = []; d.events = {}; d.idem = {}; }
    for (const taskId of persona.tasks || []) if (catalogue.get(taskId)) createTaskFor(d, { opportunityId: taskId });
    store.commit();
    const scenario = personaScenario(id);
    return result(200, { persona: id, label: persona.label, profile: getProfile(deviceId).body, facts: readFacts(deviceId).facts,
      taskCount: d.tasks.length, dataStatus: 'mock', sources: sourcesFor(persona, scenario) });
  }

  // ---------- jobs ----------
  const kitchenSkill = skill => KITCHEN_SKILLS.some(k => normalizeJobText(k) === normalizeJobText(skill));
  const textOfJob = item => `${item.title} ${(item.conditions || []).join(' ')}`;
  function shiftOf(item) {
    const text = textOfJob(item);
    return Object.keys(SHIFT_WORDS).find(name => SHIFT_WORDS[name].test(text));
  }
  const isOpen = (item, at = Date.now()) => !item.status && item.provenance.linkStatus !== 'broken'
    && !(item.provenance.expiresAt && Date.parse(item.provenance.expiresAt) <= at) && !item.suspicious;

  function searchJobs(filters = {}) {
    const district = filters.district ? normalizeJobText(districtName(filters.district)) : '';
    const skills = (Array.isArray(filters.skills) ? filters.skills : filters.skill ? [filters.skill] : []).map(normalizeJobText).filter(Boolean);
    const exclude = new Set([].concat(filters.excludeIds || filters.shownIds || filters.excludedIds || []));
    const shift = filters.shift ? SHIFT_ALIAS[String(filters.shift).trim()] : undefined;
    if (filters.shift && !shift) return { items: [], totalCount: 0, excluded: 0, invalid: ['shift'] };
    // No limit means every match: P1 reports items.length as jobSearch.resultCount, so a cap would understate it.
    const limit = filters.limit === undefined ? Infinity : Math.min(100, Math.max(1, Number.parseInt(filters.limit, 10) || 20));
    const origin = getOrigin();
    const matched = catalogue.all().filter(item => item.mapGroup === 'job' && isOpen(item)
      && (!district || normalizeJobText(districtName(item.location.district)) === district)
      && (!filters.workMode || item.location.workMode === filters.workMode)
      // full-score-spec S1: a listing that does not state a shift stays in the result.
      && (!shift || !shiftOf(item) || shiftOf(item) === shift)
      && (filters.kitchenOnly
        ? item.skills.some(kitchenSkill) && !item.skills.some(s => normalizeJobText(s) === normalizeJobText(HOUSEKEEPING_SKILL)) && !/แม่บ้าน/.test(item.title)
        : !skills.length || item.skills.some(s => skills.includes(normalizeJobText(s)))));
    const fresh = matched.filter(item => !exclude.has(item.id));
    return { items: fresh.slice(0, limit).map(item => sourceLink(item, origin)), totalCount: fresh.length, excluded: matched.length - fresh.length };
  }

  // Latest record, including closed or expired ones, so the caller can tell 404 (null) from 409 (closed).
  function getOpportunity(id) {
    const item = catalogue.get(id) || catalogue.getClosed(id);
    return item ? sourceLink(item, getOrigin()) : null;
  }

  function readJobContext(deviceId) {
    const d = store.peek(deviceId);
    if (!d || !hasCore(d)) return {};
    const profile = d.profile || {};
    const own = profile.district && findDistrict(profile.district);
    const registry = d.gov?.status === 'connected' ? findDistrict(d.gov.identity?.derived?.district) : undefined;
    const place = own || registry;
    return {
      district: place?.name, districtSource: place ? (own && !d.gov?.applied?.includes('district') ? 'profile' : 'thaid') : undefined,
      skills: profile.skills?.length ? [...profile.skills] : undefined, hoursPerWeek: profile.hoursPerWeek || undefined
    };
  }

  // ---------- tasks ----------
  const taskView = t => { const { category, createdAt, ...task } = t; return task; };
  const stepsFor = key => ref.checklists[key] ? [...ref.checklists[key]] : [...DEFAULT_STEPS];

  // Builds or reuses the one task for an item on this device. The caller has checked consent.
  function createTaskFor(d, { opportunityId, moneyId, ideaId, districtCode }) {
    const existing = d.tasks.find(t => (opportunityId && t.opportunityId === opportunityId) || (moneyId && t.moneyId === moneyId) || (ideaId && t.ideaId === ideaId));
    if (existing) return result(201, taskView(existing));
    let title, steps, category;
    if (opportunityId) {
      const item = catalogue.get(opportunityId);
      if (!item) return catalogue.getClosed(opportunityId)
        ? error(409, 'STALE_DATA', 'ประกาศนี้ปิดรับแล้ว ไม่ได้บันทึก')
        : error(404, 'NOT_FOUND', 'ไม่พบประกาศนี้');
      if (!isOpen(item)) return error(409, 'STALE_DATA', 'ประกาศนี้ปิดรับแล้ว ไม่ได้บันทึก');
      title = item.title; category = item.category; steps = stepsFor(item.checklistTemplateId || item.category);
    } else if (moneyId) {
      const program = money.programs.find(p => p.id === moneyId);
      if (!program) return error(404, 'NOT_FOUND', 'ไม่พบรายการเงินนี้');
      title = program.title; steps = money.claimSteps(moneyId);
    } else {
      const idea = ref.skillIdeas.find(i => i.id === ideaId);
      if (!idea) return error(404, 'NOT_FOUND', 'ไม่พบไอเดียนี้');
      title = idea.title; category = 'skill'; steps = stepsFor('income_idea');
    }
    const task = { id: 'task_' + randomUUID().slice(0, 12), opportunityId, moneyId, ideaId, districtCode, title, steps, doneCount: 0,
      status: 'active', reportedBy: 'user', category, createdAt: nowIso() };
    for (const key of Object.keys(task)) if (task[key] === undefined) delete task[key];
    d.tasks.push(task);
    d.events[task.id] = [];
    return result(201, taskView(task));
  }

  function createTask(deviceId, body) {
    const ids = body && typeof body === 'object' ? ['opportunityId', 'moneyId', 'ideaId'].filter(k => body[k] !== undefined) : [];
    if (ids.length !== 1 || typeof body[ids[0]] !== 'string' || !body[ids[0]]) {
      return error(400, 'VALIDATION', 'ส่ง opportunityId, moneyId หรือ ideaId อย่างใดอย่างหนึ่ง', { missingFields: ['opportunityId'] });
    }
    if (body.districtCode !== undefined && !/^[0-9]{4}$/.test(String(body.districtCode))) {
      return error(422, 'VALIDATION', 'districtCode ต้องเป็นตัวเลข 4 หลัก', { missingFields: ['districtCode'] });
    }
    const d = store.get(deviceId);
    if (!hasCore(d)) return consentRequired('core');
    const out = createTaskFor(d, { [ids[0]]: body[ids[0]], districtCode: body.districtCode });
    if (out.status === 201) store.commit();
    return out;
  }

  function listTasks(deviceId, status) {
    if (status && !TASK_STATUS.includes(status)) return error(400, 'VALIDATION', 'status ไม่ถูกต้อง');
    const items = (store.peek(deviceId)?.tasks || []).filter(t => !status || t.status === status)
      .map(t => ({ ...taskView(t), ...(t.category ? { category: t.category } : {}) }));
    return result(200, { items });
  }
  function getTask(deviceId, id) {
    const t = store.peek(deviceId)?.tasks.find(x => x.id === id);
    return t ? result(200, taskView(t)) : error(404, 'NOT_FOUND', 'ไม่พบงานนี้');
  }
  function deleteTask(deviceId, id) {
    const d = store.get(deviceId);
    const index = d.tasks.findIndex(t => t.id === id);
    if (index < 0) return error(404, 'NOT_FOUND', 'ไม่พบงานนี้');
    d.tasks.splice(index, 1);
    delete d.events[id];
    for (const key of Object.keys(d.idem)) if (key.startsWith(id + ':')) delete d.idem[key];
    store.commit();
    return result(204, undefined);
  }
  function listTaskEvents(deviceId, id) {
    const d = store.peek(deviceId);
    if (!d?.tasks.some(t => t.id === id)) return error(404, 'NOT_FOUND', 'ไม่พบงานนี้');
    return result(200, { items: (d.events[id] || []).map(({ key, ...event }) => event) });
  }

  function createTaskEvent(deviceId, id, body, idempotencyKey) {
    const d = store.get(deviceId);
    const task = d.tasks.find(t => t.id === id);
    if (!task) return error(404, 'NOT_FOUND', 'ไม่พบงานนี้');
    const type = body?.type;
    if (!['complete_step', 'undo', 'block', 'snooze', 'resume', 'report_outcome'].includes(type)) {
      return error(422, 'VALIDATION', 'type ไม่ถูกต้อง', { missingFields: ['type'] });
    }
    if (!hasCore(d)) return consentRequired('core');
    const cacheKey = idempotencyKey ? id + ':' + idempotencyKey : undefined;
    const seen = cacheKey && d.idem[cacheKey];
    if (seen && clock().getTime() - Date.parse(seen.at) < IDEM_TTL_MS) return result(201, seen.body);
    const events = d.events[id] || (d.events[id] = []);
    const stop = (status, code, message, missing) => error(status, code, message, missing ? { missingFields: [missing] } : {});
    if (type === 'complete_step') {
      if (task.status !== 'active') return stop(409, 'CONFLICT', 'งานนี้ไม่ได้อยู่ในสถานะที่ทำขั้นต่อได้');
      if (task.doneCount >= task.steps.length) return stop(409, 'CONFLICT', 'ทำครบทุกขั้นแล้ว');
      task.doneCount++;
      if (task.doneCount === task.steps.length) task.status = 'finished';
    } else if (type === 'undo') {
      const last = [...events].reverse().find(e => e.type === 'complete_step' && !e.undone);
      if (!last) return stop(409, 'CONFLICT', 'ไม่มีขั้นที่ย้อนได้');
      last.undone = true;
      task.doneCount--;
      if (task.status === 'finished' && !task.outcome) task.status = 'active';
    } else if (type === 'block') {
      if (!BLOCK_REASONS.includes(body.reason)) return stop(422, 'VALIDATION', 'ต้องระบุ reason', 'reason');
      task.status = 'blocked'; task.blockReason = body.reason;
    } else if (type === 'snooze') {
      if (!Object.hasOwn(SNOOZE_TEXT, body.until)) return stop(422, 'VALIDATION', 'ต้องระบุ until', 'until');
      task.status = 'snoozed'; task.dueText = SNOOZE_TEXT[body.until];
    } else if (type === 'resume') {
      if (!['blocked', 'snoozed'].includes(task.status)) return stop(409, 'CONFLICT', 'งานนี้ไม่ได้ถูกพักไว้');
      task.status = 'active'; delete task.blockReason; delete task.dueText;
    } else {
      if (!OUTCOMES.includes(body.result)) return stop(422, 'VALIDATION', 'ต้องระบุ result', 'result');
      if (body.amountReported !== undefined && !(Number.isFinite(body.amountReported) && body.amountReported >= 0)) return stop(422, 'VALIDATION', 'amountReported ไม่ถูกต้อง', 'amountReported');
      task.outcome = { result: body.result, ...(body.amountReported !== undefined ? { amountReported: body.amountReported } : {}), reportedBy: 'user', at: nowIso() };
      task.status = 'finished';
    }
    events.push({ id: 'evt_' + randomUUID().slice(0, 10), type, at: nowIso() });
    const view = taskView(task);
    if (cacheKey) d.idem[cacheKey] = { at: nowIso(), body: view };
    store.commit();
    return result(201, view);
  }

  // Port: save a catalogue listing as a plan, once per listing on this device.
  function saveJobTask(deviceId, opportunityId) {
    return createTask(deviceId, { opportunityId });
  }

  // ---------- reference data ----------
  function bangkokServicesResult(filters = {}) {
    const found = searchBangkokServices(bangkokServices, { id: filters.id || null, query: filters.query || null });
    // A missing database never turns into invented rows.
    return found.available ? found : { ...found, items: [], notice: 'ฐานข้อมูลบริการกรุงเทพฯ ยังไม่พร้อมใช้งาน จึงไม่แสดงรายการ · ' + found.notice };
  }

  return {
    hasCore, hasAiConsent: deviceId => hasPurpose(store.peek(deviceId), 'ai') && hasCore(store.peek(deviceId)),
    getConsents, postConsent, readFacts, getFacts, patchFacts, confirmFacts, previewBenefits,
    moneyOverview, moneyRoute, patchMoneyRoute, getProfile, putProfile, getSettings, patchSettings,
    listMemory, addMemory, deleteMemory, exportMe, deleteMe, getGovLink, startGovLink, finishGovLink, deleteGovLink,
    previewPersona, loadPersona, searchJobs, getOpportunity, readJobContext, createTask, listTasks, getTask, deleteTask,
    listTaskEvents, createTaskEvent, saveJobTask, bangkokServicesResult, KITCHEN_SKILLS
  };
}

module.exports = { createService, result, error };
