# Changelog

All notable changes to this project are documented here. This project follows
[Semantic Versioning](https://semver.org/).

## v0.1.0 (2026-12-18)

Initial release.

### Added

- `SproutsData.Client` with key resolution from options, app config or `SPROUTS_API_KEY`.
- Every documented public operation of the SproutsData API, grouped by area: `Search`, `Similar`,
  `Entities`, `Relationships`, `OrgChart`, `Agents`, `Enrichment`, `Lists`, `Exports`, `Credits`,
  `Usage`, `Feedback`, `Tools`.
- RFC 9457 problem details as `SproutsData.Error` (branch on `:code`).
- Retries that can't charge twice: 429/503 are always retried, 5xx and network errors only when
  the call is idempotent. `Retry-After` is honored.
- Automatic `Idempotency-Key` on billed reads and key-aware POSTs.
- Lazy cursor streams (`stream*`) for body- and query-paged routes.
- Server-sent events for agent runs (`Agents.events/3`, `Agents.start_run_stream/3`), with resume.
- `await_*` polling helpers for agent runs, enrichment jobs, exports and endpoint runs.
- `Entities.follow/3` fetches the record behind a search row's `lookup_ref`.
- Optional Jido integration: 31 actions, `SproutsData.Jido.Plugin`, `SproutsData.Jido.ResearchAgent`,
  JSON tool schemas for model APIs (`SproutsData.Jido.tool_schemas/1`), Jido tool definitions
  (`tools/1`), and `run_tool/4` for model tool calls.
- Guides: getting started, searching, companies and people, agent runs, enrichment, lists
  and exports, endpoints, errors/retries/billing, Jido, cookbook, testing.

### Verified against the live API

69 of the 71 documented operations were called against the live API on 2026-12-18. The
gaps:

- `POST /v1/relationships/institutions/lookup` returned `503 upstream.unavailable` throughout
  testing (a server-side outage; the request shape was confirmed by the API's validation).
- `POST /v1/feedback` and `PUT /v1/feedback/votes` were not called, since they send reports
  to SproutsData staff. The read routes were confirmed.
- `GET /v1/exports/{job_id}` and `/file` were confirmed only for their error answers: an export
  job needs more than 1,000 rows.
