'use strict';
// Deterministic text handling for the chat module: masking, guard classification,
// job-filter parsing and reply clean-up. Nothing here calls a model or writes data.
const { join } = require('node:path');

const fixtures = join(__dirname, '..', '..', 'fixtures');
const POLICY = require(join(fixtures, 'assistant-policy.json'));
const DISTRICTS = require(join(fixtures, 'bangkok-district-map.json')).districts
  .map(d => d.name).filter(Boolean).sort((a, b) => b.length - a.length);

const MASK = '[ซ่อน]';

// Credentials only (PDPA): OTP/PIN/password values, account/card numbers, 13-digit IDs.
function mask(text) {
  let out = String(text);
  out = out.replace(/(?<!\d)\d-?\d{4}-?\d{5}-?\d{2}-?\d(?!\d)/g, MASK);
  out = out.replace(/(?<!\d)\d{3}-?\d-?\d{5}-?\d(?!\d)/g, MASK);
  out = out.replace(/(otp|pin|พิน|รหัส\s*otp|รหัสผ่าน|password|passcode|รหัส)(\s*(?:คือ|=|:|：)?\s*)([^\s,]+)/giu,
    (m, key, sep, value) => /\d|[a-z]/i.test(value) && value !== MASK ? key + sep + MASK : m);
  out = out.replace(/(บัญชี|บัตร|เลขบัตร|เลขบัญชี|account|card)(\D{0,12}?)(\d[\d -]{2,}\d)/giu,
    (m, key, mid, digits) => digits.replace(/\D/g, '').length >= 4 ? key + mid + MASK : m);
  return out;
}

const rule = id => POLICY.rules.find(r => r.id === id);
const matches = (id, text) => (rule(id)?.patterns || []).some(p => new RegExp(p, 'iu').test(text));

// Soft guard (full-score-spec D2): classify, never block. The kind is reported to the UI
// and passed to the model as a hint; the canned policy reply is only a fallback.
function classify(original, masked) {
  if (matches('injection', original)) return 'injection';
  if (masked !== original || matches('sensitive', original)) return 'sensitive';
  if (matches('scam', original)) return 'scam';
  if (matches('guarantee', original)) return 'guarantee';
  if (matches('off_topic', original)) return 'off_topic';
  if (JOB_INTENT.test(original) || BENEFIT_INTENT.test(original)
    || (POLICY.inScope || []).some(w => original.includes(w))) return 'in_scope';
  return 'unclear';
}
const cannedReply = kind => rule(kind)?.reply || POLICY.redirect;

const JOB_INTENT = /หางาน|งาน|อาชีพ|รายได้|จ้าง|ครัว|แม่บ้าน|ค้นทั้งกรุงเทพ|ไม่จำกัดทักษะ|ทำจากบ้าน/u;
const BENEFIT_INTENT = /สิทธิ|เงินช่วย|ช่วยเหลือ|เยียวยา|น้ำท่วม|อุทกภัย|สวัสดิการ|เบี้ย|เงินที่ควรได้|บริการ/u;
const MORE_JOBS = /ดูงานอื่น|งานอื่น|ดูเพิ่ม|เพิ่มเติม|มีอีกไหม/u;
const WIDE_AREA = /ค้นทั้งกรุงเทพ|ทั้งกรุงเทพ/u;
const ANY_SKILL = /ไม่จำกัดทักษะ/u;
const REMOTE = /ทำจากบ้าน|ทำที่บ้าน|ออนไลน์|รีโมท|remote/iu;
const KITCHEN_ONLY = /(ครัว|ทำอาหาร)\S{0,6}อย่างเดียว|เฉพาะ(งาน)?ครัว|แค่(งาน)?ครัว/u;

const SHIFTS = [
  ['morning', /ช่วงเช้า|ตอนเช้า|กะเช้า|เช้า/u],
  ['afternoon', /ช่วงบ่าย|ตอนบ่าย|กะบ่าย|บ่าย/u],
  ['evening', /หลังเลิกงาน|ตอนเย็น|ช่วงเย็น|กะเย็น|เย็น/u],
  ['night', /กลางคืน|กะดึก|ดึก/u]
];

// Catalogue skill names (demo/catalogue.db) and the phrases people use for them.
const SKILLS = [
  ['ทำอาหาร', /ทำอาหาร|ทำกับข้าว|แม่ครัว|พ่อครัว/u],
  ['ช่วยงานครัว', /ช่วยงานครัว|งานครัว|ผู้ช่วยครัว|ล้างจาน/u],
  ['ทำความสะอาด', /ทำความสะอาด|แม่บ้าน/u],
  ['ขับรถยนต์', /ขับรถ/u],
  ['ชงกาแฟ/เครื่องดื่ม', /กาแฟ|บาริสต้า|ชงเครื่องดื่ม/u],
  ['ทำขนม/เบเกอรี่', /ขนม|เบเกอรี่/u],
  ['ขายหน้าร้าน', /ขายหน้าร้าน|พนักงานขาย/u],
  ['ขายออนไลน์', /ขายออนไลน์|ขายของออนไลน์/u],
  ['แอดมินเพจ/ตอบแชท', /แอดมิน|ตอบแชท/u],
  ['พิมพ์เอกสาร', /ธุรการ|งานเอกสาร|พิมพ์เอกสาร/u],
  ['กรอกข้อมูล', /ธุรการ|กรอกข้อมูล|คีย์ข้อมูล/u],
  ['Excel/ตาราง', /ธุรการ|excel|เอ็กเซล/iu],
  ['ช่างไฟฟ้า', /ช่างไฟ/u],
  ['ดูแลสวน', /ดูแลสวน|จัดสวน|คนสวน/u],
  ['ออกแบบกราฟิก', /กราฟิก/u],
  ['ถ่ายภาพ', /ถ่ายภาพ|ถ่ายรูป|ช่างภาพ/u],
  ['ตัดต่อวิดีโอ', /ตัดต่อ/u],
  ['แปลเอกสาร', /แปลเอกสาร|งานแปล|นักแปล/u],
  ['สอนพิเศษ', /สอนพิเศษ|ติวเตอร์|สอนหนังสือ/u],
  ['ตัดเย็บเสื้อผ้า', /ตัดเย็บ|เย็บผ้า/u],
  ['งานฝีมือ/ประดิษฐ์', /งานฝีมือ|ประดิษฐ์/u],
  ['ปลูกผัก', /ปลูกผัก/u]
];
const SKILL_NAMES = new Set(SKILLS.map(([name]) => name));
const KITCHEN_SKILLS = new Set(['ทำอาหาร', 'ช่วยงานครัว']);
const HOUSEKEEPING = /แม่บ้าน|ทำความสะอาด/u;

function findDistricts(text) {
  let rest = String(text);
  const found = [];
  for (const name of DISTRICTS) {
    if (rest.includes(name)) {
      found.push(name);
      rest = rest.split(name).join(' ');
    }
  }
  return { found, rest };
}

const findSkills = text => SKILLS.filter(([, re]) => re.test(text)).map(([name]) => name);
// The words the user actually typed for a skill (for example แม่บ้าน), used to rank matching titles first.
const skillPhrases = text => [...new Set(SKILLS.map(([, re]) => String(text).match(re)?.[0]).filter(Boolean))];
const findShift = text => SHIFTS.find(([, re]) => re.test(text))?.[0];

// Build this turn's validated job filters from the message, the conversation and the profile.
// Order for the district: the message, then the conversation, then the profile (manual, then ThaID, resolved by P3).
function readJobSearch(text, context = {}, previous = {}) {
  const { found, rest } = findDistricts(text);
  if (found.length > 1) return { ask: 'which_district', options: found };
  const next = { ...previous, shownIds: [...(previous.shownIds || [])] };
  const more = MORE_JOBS.test(rest);
  if (found.length === 1) {
    next.district = found[0];
    next.districtSource = 'text';
    next.wide = false;
  } else if (WIDE_AREA.test(rest)) {
    next.district = undefined;
    next.districtSource = undefined;
    next.wide = true;
  } else if (!next.district && !next.wide) {
    const profileDistrict = DISTRICTS.includes(context.district) ? context.district : undefined;
    if (profileDistrict) {
      next.district = profileDistrict;
      next.districtSource = 'profile';
    }
  }
  if (next.district !== previous.district || next.wide !== previous.wide) next.shownIds = [];

  if (REMOTE.test(rest)) next.workMode = 'remote';
  let skillsChanged = true;
  if (KITCHEN_ONLY.test(rest)) {
    next.kitchenOnly = true;
    next.skills = undefined;
  } else if (ANY_SKILL.test(rest)) {
    next.kitchenOnly = false;
    next.skills = undefined;
  } else {
    const skills = findSkills(rest);
    if (skills.length) {
      next.skills = skills;
      next.kitchenOnly = false;
    } else {
      skillsChanged = false;
      if (!previous.skills && !previous.kitchenOnly && Array.isArray(context.skills)) {
        const known = context.skills.filter(s => SKILL_NAMES.has(s));
        if (known.length) next.skills = known;
      }
    }
  }
  // The occupation follows the skills: a new skill request drops an older job type.
  if (/ธุรการ/u.test(rest)) next.jobType = 'ธุรการ';
  else if (skillsChanged) next.jobType = undefined;
  const shift = findShift(rest);
  if (shift) next.shift = shift;
  if (!more && found.length === 0 && !WIDE_AREA.test(rest) && !next.district && !next.wide && next.workMode !== 'remote') {
    return { ask: 'district', state: next };
  }
  return { state: next, more };
}

// House/equipment damage answers for the Min Buri pitch facts. Negative forms are checked first.
// Each clause is read on its own, so "อุปกรณ์เสียหาย แต่บ้านไม่ท่วม" gives equipment=true and home=false.
function readFloodFacts(text, awaitingFact) {
  const facts = {};
  const negative = /ไม่ได้รับผลกระทบ|ไม่เสียหาย|ไม่ท่วม|น้ำไม่เข้า|ไม่โดน/u;
  const positive = /ได้รับผลกระทบ|เสียหาย|ท่วม|น้ำเข้า|โดนน้ำ/u;
  const clauses = String(text).split(/แต่|ส่วน|และ|,|;/u);
  for (const clause of clauses) {
    const value = negative.test(clause) ? false : positive.test(clause) ? true : undefined;
    if (value === undefined) continue;
    const home = /บ้าน|ที่อยู่/u.test(clause);
    const equipment = /อุปกรณ์|เครื่องมือ|ร้าน/u.test(clause);
    if (home) facts.pitchFloodHomeDamaged = value;
    if (equipment && !home) facts.pitchFloodEquipmentDamaged = value;
    if (!home && !equipment && awaitingFact && clauses.length === 1) facts[awaitingFact] = value;
  }
  return facts;
}

// ---- Reply clean-up -------------------------------------------------------------------

function plainText(reply) {
  return String(reply || '')
    .replace(/<\/?(tool_call|tool|function[^>]*|invoke|parameter[^>]*|antml[^>]*)>/giu, '')
    .replace(/```[\s\S]*?```/g, '')
    .replace(/`([^`]*)`/g, '$1')
    .replace(/\[([^\]\n]+)\]\(([^\s)]+)\)/g, '$1')
    .replace(/\*\*|__/g, '')
    .replace(/^\s{0,3}#{1,6}\s+/gm, '')
    .replace(/^\s*[*]\s+/gm, '• ')
    .replace(/[ \t]+\n/g, '\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

const segments = text => text.split(/(\n|(?<=[.!?])\s+|\s{2,})/u);
const toNumber = s => Number(String(s).replace(/,/g, ''));

// Keep only money figures that appear in tool money fields; drop unverifiable percentages
// and promises the app cannot keep in this turn.
function guardReply(reply, { allowedAmounts = [], pendingTools = [] } = {}) {
  const allowed = new Set(allowedAmounts.filter(Number.isFinite));
  const canSave = pendingTools.includes('create_task') || pendingTools.includes('update_facts');
  const softened = reply
    // Benefits are provisional until the agency confirms them.
    .replace(/(คุณ)?มีสิทธิ์?ได้รับ/gu, 'สิทธิที่ควรตรวจต่อกับหน่วยงาน คือ')
    .replace(/(คุณ)?จะได้(รับ)?เงิน/gu, 'อาจได้รับเงินหลังหน่วยงานตรวจ');
  return segments(softened).filter(part => {
    if (/^\s*$/.test(part)) return true;
    if (/\d+(?:\.\d+)?\s*(%|เปอร์เซ็นต์|เปอร์เซน)/u.test(part)) return false;
    // A phrase that states a baht amount may only contain numbers from tool money fields,
    // so IDs, district codes and dates cannot be presented as money.
    if (/บาท|฿/u.test(part)) {
      const numbers = [...part.matchAll(/\d[\d,]*(?:\.\d+)?/gu)].map(m => toNumber(m[0]));
      if (numbers.some(n => !allowed.has(n))) return false;
    }
    if (/แจ้งเตือน|ตั้งเตือน|สมัครให้|ส่งใบสมัคร|บันทึกให้แล้ว|บันทึกเรียบร้อย|บันทึกไว้แล้ว/u.test(part)) return false;
    if (!canSave && /กด(ปุ่ม)?\s*(ยืนยัน|บันทึก)/u.test(part)) return false;
    return true;
  }).join('')
    // Drop list markers left empty after a phrase was removed.
    .replace(/^[ \t]*(?:\d+[.)]|[-•])[ \t]*$/gmu, '')
    .replace(/\n{3,}/g, '\n\n').trim();
}

module.exports = {
  POLICY, DISTRICTS, MASK, SKILL_NAMES, KITCHEN_SKILLS, HOUSEKEEPING,
  JOB_INTENT, BENEFIT_INTENT, MORE_JOBS,
  mask, classify, cannedReply, readJobSearch, readFloodFacts, findDistricts, findSkills, skillPhrases, findShift,
  plainText, guardReply
};
