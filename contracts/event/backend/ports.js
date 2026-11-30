// Ports handed to createChat(ports) from contracts/event/ai/chat.cjs (shared seam, Money-Anywhere-Event-Prompts.md).
// Every port is async and uses the same service as the HTTP routes, so the AI and the app read one source.
function createPorts(service) {
  return {
    // boolean: current consent includes ai (and core) for the current notice version
    hasAiConsent: async deviceId => service.hasAiConsent(deviceId),
    // { district?, districtSource?, skills?, hoursPerWeek? }  no name, no ids, no coordinates
    readJobContext: async deviceId => service.readJobContext(deviceId),
    // filters: { district, skills[], kitchenOnly, shift, workMode, excludeIds[], limit }
    // -> { items: Opportunity[], totalCount, excluded }
    searchJobs: async filters => service.searchJobs(filters),
    // Opportunity (also closed or expired ones, check status / provenance) or null when unknown
    getOpportunity: async id => service.getOpportunity(id),
    // { status, body } same as POST /v1/tasks (201 Task, 403 consent, 404, 409 closed)
    saveJobTask: async (deviceId, opportunityId) => service.saveJobTask(deviceId, opportunityId),
    // { facts, version } confirmed facts only
    readFacts: async deviceId => service.readFacts(deviceId),
    // { items, nextQuestion?, invalid, stored:false } never writes
    previewBenefits: async (deviceId, facts) => service.previewBenefits(deviceId, facts),
    // { available, items, notice } same set as GET /v1/bangkok-services
    searchBangkokServices: async (deviceId, filters) => service.bangkokServicesResult(filters),
    // { status, body } 200 { facts, version, changed } | 403 | 409 stale | 422
    confirmFacts: async (deviceId, actionId, facts, expectedVersion) => service.confirmFacts(deviceId, actionId, facts, expectedVersion)
  };
}
module.exports = { createPorts };
