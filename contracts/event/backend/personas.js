// Demo personas: the reference personas plus the Min Buri pitch persona.
// Every persona is synthetic. Only the pitch persona has a ThaID mock identity of its own.
function createPersonas(ref, pitch) {
  const pitchIds = new Set(Object.keys(pitch.demoPersonas || {}));
  const all = { ...ref.demoPersonas, ...pitch.demoPersonas };
  return {
    ids: () => Object.keys(all),
    get: id => (typeof id === 'string' && Object.hasOwn(all, id) ? all[id] : undefined),
    scenarioIdentity: id => (pitchIds.has(id) ? pitch.scenario?.thaidMockIdentity : undefined)
  };
}
module.exports = { createPersonas };
