// Per-device scratch store for the event backend (P3).
// Keeps every device record separate, and writes a snapshot after each change when a file is set,
// so consent, confirmed facts, profile and tasks survive a restart. Chat history is not stored.
// The file format reuses adapters/store.js (layout 2: identity / profile / activity / runtime).
const { createStore, packDevice, readDevices } = require('../../adapters/store');

function createDeviceStore({ file } = {}) {
  const backing = createStore({ file: file || '' });
  const devices = new Map(readDevices(backing.load()));

  const fresh = () => ({
    consents: [], profile: undefined, facts: {}, answerDetails: {}, settings: {}, memory: [],
    tasks: [], events: {}, idem: {}, factActions: {}, docsReady: {}, factsVersion: 0
  });

  function save() {
    backing.save({ layout: backing.layout, savedAt: new Date().toISOString(), devices: [...devices].map(([id, d]) => packDevice(id, d)) });
  }

  return {
    kind: backing.kind,
    layout: backing.layout,
    file: backing.file,
    // Reads never create a record, so a read from an unknown device leaves nothing behind.
    peek: id => devices.get(id),
    get(id) {
      let d = devices.get(id);
      if (!d) { d = fresh(); devices.set(id, d); }
      // A record loaded from an older file may lack a newer field.
      for (const [k, v] of Object.entries(fresh())) if (d[k] === undefined && k !== 'profile') d[k] = v;
      return d;
    },
    delete(id) { devices.delete(id); save(); },
    commit: save,
    count: () => devices.size
  };
}

module.exports = { createDeviceStore };
