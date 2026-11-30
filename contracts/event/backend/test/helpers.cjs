// Test helpers for the P3 backend. Scratch files go under contracts/.data (ignored by git), never into the source tree.
const { copyFileSync, mkdirSync, rmSync } = require('node:fs');
const { spawn } = require('node:child_process');
const { createServer } = require('node:net');
const { join } = require('node:path');
const { randomUUID } = require('node:crypto');

const root = join(__dirname, '..', '..', '..', '..');
const scratchRoot = join(root, 'contracts', '.data', 'event-tests');
const baseCatalogue = join(root, 'docs', 'entities', 'database-script', 'demo', 'catalogue.db');

function scratchDir() {
  const dir = join(scratchRoot, randomUUID().slice(0, 8));
  mkdirSync(dir, { recursive: true });
  return dir;
}
// Windows can hold a just-closed SQLite file for a moment; a leftover scratch dir is harmless (contracts/.data is ignored).
const cleanup = dir => { try { rmSync(dir, { recursive: true, force: true, maxRetries: 5, retryDelay: 100 }); } catch { /* keep going */ } };
function scratchCatalogue(dir) {
  const file = join(dir, 'catalogue.db');
  copyFileSync(baseCatalogue, file);
  return file;
}
const withoutProvider = env => Object.fromEntries(Object.entries(env).filter(([key]) => !/^AI_/.test(key)));
function freePort() {
  return new Promise((resolve, reject) => {
    const probe = createServer();
    probe.once('error', reject);
    probe.listen(0, '127.0.0.1', () => { const { port } = probe.address(); probe.close(() => resolve(port)); });
  });
}

// Starts contracts/starter-server.cjs as a child process on a free port with scratch state.
async function startServer({ dir, env = {}, port } = {}) {
  const own = !dir;
  dir = dir || scratchDir();
  port = port || await freePort();
  const child = spawn(process.execPath, [join(root, 'contracts', 'starter-server.cjs')], {
    cwd: root,
    // Tests never call a live provider: no .env file and no provider settings from the shell.
    env: { ...withoutProvider(process.env), PORT: String(port), JOB_DB_FILE: join(dir, 'catalogue.db'), EVENT_STATE_FILE: join(dir, 'state.json'),
      EVENT_ENV_FILE: join(dir, 'no.env'), ...env },
    stdio: ['ignore', 'pipe', 'pipe']
  });
  let log = '';
  child.stderr.on('data', chunk => { log += chunk; });
  child.stdout.on('data', chunk => { log += chunk; });
  const origin = `http://127.0.0.1:${port}`;
  for (let attempt = 0; attempt < 60; attempt++) {
    if (child.exitCode !== null) throw new Error('server exited early: ' + log);
    try { if ((await fetch(origin + '/v1/health')).ok) break; } catch { /* not listening yet */ }
    await new Promise(r => setTimeout(r, 100));
    if (attempt === 59) throw new Error('server did not start: ' + log);
  }
  return {
    origin, dir, port,
    async stop() {
      // A killed child has signalCode set and exitCode null, so check both to make stop() safe to call twice.
      if (child.exitCode === null && child.signalCode === null) {
        child.kill();
        await new Promise(r => child.once('exit', r));
      }
      if (own) cleanup(dir);
    }
  };
}

// Small HTTP client with one device id.
function client(origin, device = 'test-device-' + randomUUID()) {
  const call = async (method, path, body, headers = {}) => {
    const response = await fetch(origin + path, {
      method, headers: { 'X-Device-Id': device, ...(body === undefined ? {} : { 'Content-Type': 'application/json' }), ...headers },
      body: body === undefined ? undefined : JSON.stringify(body)
    });
    const text = await response.text();
    return { status: response.status, headers: response.headers, body: text ? JSON.parse(text) : undefined };
  };
  return {
    device,
    get: (path, headers) => call('GET', path, undefined, headers),
    post: (path, body, headers) => call('POST', path, body ?? {}, headers),
    put: (path, body) => call('PUT', path, body),
    patch: (path, body) => call('PATCH', path, body),
    del: path => call('DELETE', path),
    async consent(purposes = {}) {
      const notice = (await call('GET', '/v1/privacy/notice')).body;
      return call('POST', '/v1/me/consents', { noticeVersion: notice.version, ageConfirmed: true, purposes: { core: true, ...purposes } });
    }
  };
}

// The same wiring as contracts/starter-server.cjs, in this process, for port-level tests.
function createInProcess({ dir, clock } = {}) {
  const { openJobCatalogue } = require('../../../adapters/job-catalogue');
  const { createMoney } = require('../../../adapters/money');
  const { loadBangkokServices, searchBangkokServices } = require('../../../adapters/bangkok-services');
  const { createEventBackend } = require('../index');
  const ref = require('../../../fixtures/reference.json');
  const pitch = require('../../../fixtures/minburi-pitch-demo.json');
  const districtMap = require('../../../fixtures/bangkok-district-map.json');
  if (!ref.facts.pitchFloodEquipmentDamaged) {
    Object.assign(ref.facts, pitch.facts);
    ref.moneyPrograms.push(...pitch.moneyPrograms);
  }
  const catalogue = openJobCatalogue(scratchCatalogue(dir));
  const money = createMoney(ref);
  const backend = createEventBackend({
    ref, pitch, catalogue, money, notice: ref.privacyNotice, port: 0, stateFile: join(dir, 'state.json'), clock,
    bangkokServices: loadBangkokServices(join(root, 'docs/entities/database-script/demo/bangkok-services.db')), searchBangkokServices,
    districts: districtMap.districts, sourceLink: (item, origin) => item.provenance.provider === 'mock_bangkok_catalogue'
      ? { ...item, provenance: { ...item.provenance, sourceUrl: origin + '/info?id=' + item.id } } : item
  });
  return { backend, catalogue, ports: backend.ports, service: backend.service, ref, close: () => catalogue.close() };
}

async function giveConsent(service, deviceId, purposes = {}) {
  const ref = require('../../../fixtures/reference.json');
  return service.postConsent(deviceId, { noticeVersion: ref.privacyNotice.version, ageConfirmed: true, purposes: { core: true, ...purposes } });
}

module.exports = { root, scratchDir, scratchCatalogue, cleanup, startServer, client, createInProcess, giveConsent };
