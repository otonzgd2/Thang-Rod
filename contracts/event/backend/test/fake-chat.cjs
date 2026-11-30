// Stand-in for contracts/event/ai/chat.cjs (P1). It only proves the seam: what HTTP passes in, and that ports work inside a request.
function createChat(ports) {
  return {
    async open({ deviceId, body }) {
      return { status: 201, body: { conversationId: 'conv-1', greeting: 'สวัสดี', portNames: Object.keys(ports).sort(), deviceId, body } };
    },
    async send({ deviceId, conversationId, body }) {
      const { items } = await ports.searchJobs({ district: 'บางนา', limit: 1 });
      return { status: 200, body: { aiStatus: 'ok', reply: 'ok', toolCalls: [], pendingActions: [], memoryAdded: [], deviceId, conversationId, echo: body, sourceUrl: items[0]?.provenance.sourceUrl } };
    },
    async decide({ deviceId, conversationId, actionId, body }) {
      if (body.decision === 'confirm') {
        const { items } = await ports.searchJobs({ district: 'มีนบุรี', kitchenOnly: true, limit: 1 });
        return ports.saveJobTask(deviceId, items[0].id).then(saved => ({ status: saved.status === 201 ? 200 : saved.status, body: saved.status === 201 ? { status: 'done', result: saved.body } : saved.body }));
      }
      return { status: 200, body: { status: 'rejected', deviceId, conversationId, actionId } };
    }
  };
}
module.exports = { createChat };
