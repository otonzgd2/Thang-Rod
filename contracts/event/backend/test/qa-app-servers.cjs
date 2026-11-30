// Starts the backend for app/test/opportunities_qa_test.dart (โอกาส tab QA, O01–O08).
//   main      PORT_MAIN (8091): scratch catalogue copy, one expired and one broken-link listing in Khlong San
//   noServices PORT_NO_SERVICES (8092): same, with BANGKOK_SERVICES_DB pointing at a missing file
// Min Buri rows are left untouched so O01/O02 counts match the normal catalogue.
// Run: node contracts/event/backend/test/qa-app-servers.cjs   (Ctrl+C stops both servers)
const { DatabaseSync } = require('node:sqlite');
const { join } = require('node:path');
const { scratchDir, scratchCatalogue, startServer, cleanup } = require('./helpers.cjs');

const EXPIRED_ID = 'mock_bangkok_catalogue_d01-job_full-01';
const BROKEN_ID = 'mock_bangkok_catalogue_d01-job_full-02';

async function prepared(port, env = {}) {
  const dir = scratchDir();
  const file = scratchCatalogue(dir);
  const db = new DatabaseSync(file);
  const found = db.prepare('SELECT COUNT(*) AS n FROM job_posting WHERE id IN (?, ?)').get(EXPIRED_ID, BROKEN_ID).n;
  if (found !== 2) throw new Error('QA rows are missing from the catalogue copy');
  db.prepare("UPDATE job_posting SET expires_at = '2020-01-01T00:00:00.000Z' WHERE id = ?").run(EXPIRED_ID);
  db.prepare("UPDATE job_posting SET link_status = 'broken' WHERE id = ?").run(BROKEN_ID);
  db.close();
  const server = await startServer({ dir, port, env });
  return { ...server, dir };
}

(async () => {
  const main = await prepared(Number(process.env.PORT_MAIN || 8091));
  const noServices = await prepared(Number(process.env.PORT_NO_SERVICES || 8092), { BANGKOK_SERVICES_DB: join(scratchDir(), 'missing.db') });
  console.log(JSON.stringify({ main: main.origin, noServices: noServices.origin, expiredId: EXPIRED_ID, brokenId: BROKEN_ID }));
  const stop = async () => {
    for (const s of [main, noServices]) { await s.stop(); cleanup(s.dir); }
    process.exit(0);
  };
  process.on('SIGINT', stop);
  process.on('SIGTERM', stop);
})().catch(error => { console.error(error); process.exit(1); });
