// P3 event backend: wires the device store, domain service, shared ports and HTTP routes.
const { AsyncLocalStorage } = require('node:async_hooks');
const { createGovMock } = require('../../adapters/gov');
const { createDeviceStore } = require('./device-store');
const { createPersonas } = require('./personas');
const { createService } = require('./service');
const { createPorts } = require('./ports');
const { createRoutes } = require('./routes');

function createEventBackend(deps) {
  const { ref, pitch, catalogue, port } = deps;
  const origins = new AsyncLocalStorage();
  const defaultOrigin = `http://127.0.0.1:${port}`;
  const store = createDeviceStore({ file: deps.stateFile });
  const service = createService({
    ...deps,
    store,
    gov: createGovMock(ref.govMock, ref.thaid),
    personas: createPersonas(ref, pitch),
    // Ports run outside the request path, so they read the origin of the request that is being served.
    getOrigin: () => origins.getStore() || defaultOrigin
  });
  const ports = createPorts(service);

  let chat;
  function getChat() {
    if (chat) return chat;
    let module;
    try { module = require(deps.chatModule || '../ai/chat.cjs'); }
    catch (cause) {
      // Only a missing chat module is expected before P1's branch is merged. Any other failure is a real error.
      if (cause.code === 'MODULE_NOT_FOUND' && /chat\.cjs/.test(cause.message)) return null;
      throw cause;
    }
    chat = module.createChat(ports);
    return chat;
  }

  const routes = createRoutes({ service, getChat, sources: () => catalogue.sources() });
  return {
    store, service, ports,
    chatLoaded: () => Boolean(getChat()),
    handle: (ctx) => origins.run(ctx.origin, () => routes.handle(ctx)),
    runWithOrigin: (origin, fn) => origins.run(origin, fn)
  };
}

module.exports = { createEventBackend };
