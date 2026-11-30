# P1 AI module (`contracts/event/ai/`)

Owner: P1 on `p1-ai`. P3 wires it into the HTTP routes; P2 reads the `AgentTurn` fields from OpenAPI.

## Wiring (P3)

```js
const { createChat } = require('./event/ai/chat.cjs');
const chat = createChat(ports); // throws TypeError if a port is missing

// POST /v1/ai/conversations                          -> chat.open({ deviceId, body })
// POST /v1/ai/conversations/{id}/messages            -> chat.send({ deviceId, conversationId: id, body })
// POST /v1/ai/conversations/{id}/actions/{actionId}  -> chat.decide({ deviceId, conversationId: id, actionId, body })
// Each resolves to { status, body }. Write status and JSON body as-is.
// The module fills Error.requestId with a UUID; overwrite it with your X-Request-Id.
```

`open` returns 403 `CONSENT_REQUIRED` (`missingFields: ['ai']`) without AI consent. If consent is revoked later, `send` answers with `aiStatus: skipped_no_consent` and does not call the model.

## Ports: names and shapes the module relies on

The table in `Money-Anywhere-Event-Prompts.md` defines these ports. The details below are the ones that table leaves open.

| Port | Called with | Module expects |
| --- | --- | --- |
| `searchJobs(filters)` | `{ district?, skills?, kitchenOnly?, shift?, workMode?, excludeIds? }` | `{ items: Opportunity[] }`. `skills` matches at least one. `kitchenOnly: true` replaces `skills` and excludes housekeeping. `shift` is `morning/afternoon/evening/night`. **Keep listings with no shift information** (spec S1). `excludeIds` are IDs already shown. No `district` means all of Bangkok. |
| `getOpportunity(id)` | listing ID | latest `Opportunity` or `null`. `status` or `availability` of `closed`/`expired`, or `provenance.linkStatus: broken`, make confirm return 409. |
| `saveJobTask(deviceId, id)` | | `{ status, body }` like `POST /v1/tasks`. 2xx becomes `ActionResult { status: 'done', result: body }`. |
| `readFacts(deviceId)` | | `{ facts, version }` |
| `previewBenefits(deviceId, facts)` | confirmed facts merged with unconfirmed answers from this chat | `{ items: MoneyItem[] }`. Must not write. `item.nextQuestion` is asked when its fact is unknown. |
| `searchBangkokServices(deviceId, { query })` | for example `{ query: 'น้ำท่วม' }` | `{ available, items, notice }` |
| `confirmFacts(deviceId, actionId, facts, expectedVersion)` | `expectedVersion` is the `version` from `readFacts` when the action was proposed | `{ status, body }`. Return 409 for a stale version and the earlier result for a repeated `actionId`. |

`Opportunity.provenance.sourceUrl` must be absolute (`http://<api-origin>/...` for mock pages). Otherwise the link is sent without `sourceUrl` and with `sourceStatus: unavailable`.

## Behaviour

- **Filters belong to the backend.** District (message → conversation → `readJobContext().district`), skills (the 22 catalogue skill names plus common phrases), shift, kitchen-only and remote are parsed in `text.cjs`. The model cannot change them.
- **Missing or ambiguous district.** The module asks and does not search. An empty result names the area and filters, and offers `ค้นทั้งกรุงเทพฯ`, `ไม่จำกัดทักษะ` and `ดูงานทำจากบ้าน`. It never widens by itself.
- **Model input.** The model gets the masked message, a `ตัวกรองที่ใช้: ...` line and the tool results. Tools available to the model are `search_opportunities`, `preview_benefits` and `search_bangkok_services`, all executed with backend filters.
- **Grounding.** `opportunityLinks` (at most 3) and `benefitLinks` are built only from port results, and each link has its own `create_task` action. The reply loses Markdown and tool markup. Baht amounts must come from tool money fields, otherwise the phrase is removed. Percentages, and "saved/registered/will notify" claims without a matching action, are also removed. Mock rows add the line `DEMO / MOCK`.
- **Writes happen only through `decide`.** Reject writes nothing. Confirm re-reads the listing (404/409) and then calls the port. Final results are cached per `actionId`, so a retry returns the same body. 5xx and 403 are not cached, so they can be retried.
- **Masking.** OTP, PIN, password, account and 13-digit IDs are replaced with `[ซ่อน]` before the model call, history, logs and the response (`maskedText`).
- **Soft guard (spec D2).** `guard.kind` reports the classification. Off-topic, unclear, scam and guarantee messages still go to the model with a hint. Injection gets no tools.
- **Fallback.** No provider, an HTTP error or a timeout gives `aiStatus: fallback_rules` with a reply built from the same port results.
- **Logs.** One JSON line per turn and decision: turn number, status, filters, tool names, IDs. No user text and no prompts.

## Provider configuration (`.env`, never committed)

| Variable | Meaning |
| --- | --- |
| `AI_BASE_URL` | OpenAI-compatible base, for example `https://api.openai.com/v1` |
| `AI_API_STYLE` | `responses` (POST `/responses`) or `chat` (POST `/chat/completions`) |
| `AI_MODEL` | model ID recorded in `event-brief.md` |
| `AI_API_KEY` | sent as `Authorization: Bearer`, never logged |
| `AI_TIMEOUT_MS` | per-turn budget, default 15000 |

## Tests

```powershell
node --test contracts/event/ai/chat.test.cjs
```

The tests use fake ports and a scripted fake provider. They cover masking, consent, filters, follow-up, district change, no match, kitchen-only, confirm/reject/retry, closed listing, stale facts, timeout fallback, injection and the provider tool loop.
