# P3 event backend

Owner: P3 (`p3-backend`). It covers the HTTP routes, the per-device scratch store and the ports for `createChat(ports)`.

## Run

```powershell
node contracts/starter-server.cjs            # http://127.0.0.1:8080
node --test "contracts/event/backend/test/*.test.cjs"   # ports, HTTP, and end-to-end with the real chat.cjs (no live provider)
node docs/competition/skillwar/check-event-api.cjs http://127.0.0.1:8080 --starter
```

| Env | Default | Use |
| --- | --- | --- |
| `PORT` | `8080` | Listen port |
| `EVENT_STATE_FILE` | `contracts/.data/event-state-<port>.json` | Consent, profile, confirmed facts, tasks per device. Delete this file to start from a clean demo |
| `JOB_DB_FILE` | fresh copy of `docs/entities/database-script/demo/catalogue.db` | SQLite catalogue copy |
| `BANGKOK_SERVICES_DB` | `docs/entities/database-script/demo/bangkok-services.db` | 25 curated reference rows, searched 27 Nov 2569 |
| `EVENT_CHAT_MODULE` | `contracts/event/ai/chat.cjs` | P1 module. If it is missing, chat routes return 503 `AI_UNAVAILABLE` |
| `GIT_COMMIT` | `git rev-parse --short HEAD` | Commit shown in `/v1/health` |
| `EVENT_ENV_FILE` | `.env` at the repo root | Loaded at start if it exists. Holds `AI_*` provider settings (see `contracts/event/ai/README.md`). Values already set in the shell win. `/v1/health` shows `ai.provider` and `ai.model`, never the key |

## Seam for P1

`contracts/event/ai/chat.cjs` exports `createChat(ports)` and returns `{ open, send, decide }`. P3 parses HTTP and calls:

- `POST /v1/ai/conversations` calls `open({ deviceId, body })`
- `POST /v1/ai/conversations/{id}/messages` calls `send({ deviceId, conversationId, body })`
- `POST /v1/ai/conversations/{id}/actions/{actionId}` calls `decide({ deviceId, conversationId, actionId, body })`

Each call returns `{ status, body }`. The server adds `X-Request-Id`, and adds `requestId` to error bodies.

| Port | Returns |
| --- | --- |
| `hasAiConsent(deviceId)` | `boolean`. Needs core and ai on the current notice |
| `readJobContext(deviceId)` | `{ district?, districtSource?: 'profile' \| 'thaid', skills?, hoursPerWeek? }`. Never includes a name, ID or coordinates. Empty without core consent |
| `searchJobs(filters)` | `{ items: Opportunity[], totalCount, excluded }`. Filters: `district`, `skills[]` (at least one exact match), `kitchenOnly` (replaces skills, so housekeeping is excluded), `shift` (`morning`/`afternoon`/`evening`/`night`), `workMode`, `excludeIds[]`, `limit` (no limit by default, so `items.length` is the full match count). A `shift` filter keeps listings that state no shift (spec S1). Leave out `district` to widen the search. Only open listings are returned |
| `getOpportunity(id)` | Latest `Opportunity`, or `null` for an unknown ID. A closed or expired listing comes back with `status: 'closed' \| 'expired'`, which the caller maps to 409 |
| `saveJobTask(deviceId, opportunityId)` | Same as `POST /v1/tasks`: 201 Task, 403 consent, 404, 409 closed. The same listing always returns the same task |
| `readFacts(deviceId)` | `{ facts, version }`. Confirmed facts only. `false` is kept, unknown keys are absent |
| `previewBenefits(deviceId, facts)` | `{ items: MoneyItem[], nextQuestion?, invalid, stored: false }`. Each item has `id` (and the same value in `moneyId`), `title`, `status`, `amount`, `dataStatus`, `reasons` and `nextQuestion` when it has one. Only `likely`, `check` and `verified` items are listed. Writes nothing. An unknown amount says `รอตรวจ` |
| `searchBangkokServices(deviceId, { query?, id? })` | `{ available, items, notice }`, the same set as HTTP. If the database is missing, `available: false` and `items` is empty |
| `confirmFacts(deviceId, actionId, facts, expectedVersion)` | `{ status, body }`. 200 `{ facts, version, changed }`. The same `actionId` replays the first result. 403 when there is no core consent at write time. 409 `STALE_DATA` when an old version would overwrite a newer, different value. 422 for an invalid value |

## Data

Every catalogue job and persona is DEMO / MOCK (`dataStatus: 'mock'`). The source URL of a mock listing points at its info page on the same API origin. Bangkok services are `curated_reference` rows with source URLs. They are not proof of personal eligibility. The Min Buri persona `minburi-mother` has skills ทำอาหาร, ช่วยงานครัว and ทำความสะอาด. The catalogue copy has at least 2 kitchen and 2 housekeeping listings in Min Buri.
