# Backend, API and data rules

Use when the diff touches routes, handlers, services, domain logic, schemas, migrations, seeds, jobs, auth, secrets or external providers. General rules U1–U10 apply; this file adds backend-specific checks and points back to U2, U3, U4, U5 and U8 instead of restating them. Applies to HTTP/RPC servers, CLI tools, workers and data pipelines.

## B1. Schema and domain ownership — judgment, partly mechanical

Apply U2 and U3 to persisted data. The schema or migration normally owns the persisted shape; a domain contract or public API may have its own owner when there is an explicit mapping and clear boundary. Types, validators, mappers and UI labels derive from the owning source or import from it; accidental duplicate enums, status lists and validation rules are findings. Domain modules do not depend on transport, persistence or presentation. Do not use re-exports to hide an ownership violation.

Check:
- Where is each field's canonical type and allowed values defined? Is anything duplicated?
- Does a new mapper/validator restate schema constraints instead of deriving them?
- Is the import direction allowed by the module boundary? Does a domain file import from DB validation or server internals?
- Does a new column exist in schema, migration, seed, validation, read mapper and every writer?

Mechanical candidates: boundary/import lint, duplicate literal union checks, schema snapshot vs migration check, generated type freshness. Choosing the owner and abstraction is judgment.

## B2. Input validation at boundaries — judgment, partly mechanical

Apply U3 and U5 at server boundaries. Validate external input once using the project's schema library: HTTP/RPC input, form payload, CLI arguments, file content, environment, third-party response. Convert to typed domain values or explicit errors. Do not pass `unknown` deeper, do not catch schema errors and substitute defaults unless the contract requires it, and do not write one-off type guards that duplicate a schema. Distinguish missing, null, empty and invalid. Calculate or derive fields at the correct owner when the schema requires them, not in an arbitrary read path.

Check:
- What reaches the boundary and what reaches the domain layer?
- Is a missing required value allowed to flow to a fallback (`||`, `??`, default object) that hides corrupt data?
- Does a schema use `.catch(...)` or optional handling on a field that must be valid for the business rule?
- Are defaults written at creation/seed time or recalculated differently in several places?

Mechanical candidates: banned `any`/`as`, no ad-hoc guard wrappers around schema calls, schema-boundary tests. Deciding the contract and owner is judgment.

## B3. Authorization and access control — judgment, partly mechanical

Every entry point that reads or writes protected data checks membership, role and object ownership through the project's shared guard or middleware. Do not rely on each developer remembering a per-handler check; centralize or register guards where new endpoints inherit them by default. Authorize before loading or mutating protected data, except for the minimal lookup needed to determine ownership or access, and do not expose that data while deciding. Filter lists by access, not just hide UI. Default deny.

Check:
- List every new or changed procedure or route. Which guard protects it, and can it be reached without one?
- Is object ownership checked (can user A act on user B's resource, record or nested item by guessing an ID)?
- Does a client-side check replace a server check?
- Does an admin/member role check match the rule, including the last-admin case and pending invitations?

Mechanical candidates: route/procedure inventory check, unauthorized-request integration tests, route-level auth declarations that fail closed. Policy semantics are judgment.

## B4. Invariants, transactions and concurrency — judgment; tests can enforce

Apply U4 and U10 at the persistence boundary. Business invariants live at the lowest reliable level: database constraint, transaction, single write function or domain constructor. Do not enforce only by a read-then-write sequence without a transaction; check races for last admin, active membership uniqueness, one personal resource, concurrent moves and duplicate submissions. Transactions contain only database work, not network calls or slow external providers. Use atomic updates instead of delete-plus-insert when identity is preserved. Validate state transitions before persistence. Make retryable operations idempotent.

Check:
- For each invariant, where is it enforced: constraint, transaction, one function or caller discipline?
- Can two concurrent requests both pass the same check before either writes?
- Is a multi-step write atomic? Does failure leave a partial state?
- Does a unique index exist for “one active X per owner/account”?
- Are state transitions validated from the current persisted state?

Mechanical candidates: unique/FK/check constraints in migrations, transaction tests, property-based transition tests, concurrency tests on isolated DB. Modeling the invariant and transaction boundary is judgment.

## B5. Data lifecycle, seeds and migrations — judgment, partly mechanical

The seed source and production data are managed deliberately. If a required field is missing in seed or database, fix the canonical data source or migration, not a runtime guess. Migrations must match schema and history; remove migration files or docs that describe migrations that never existed. Seeds are idempotent and safe when data already exists, update changed fields where the project expects synchronization, preserve user data where required, and clean only their own old fixtures. Validate data quality: language, units, duplicate entries, derived totals, required fields, source links. Destructive or force commands on shared or production data are findings under W5 unless the target was verified and authorized.

Check:
- Does the change update seed source, migration, production update path and tests consistently?
- Does the seed work on an empty DB and on a DB that already has user data and old seed rows?
- Is a required value computed at read time instead of fixed in source data?
- Are units, language and duplicates consistent with the project's canonical presentation model?
- Does the diff contain a destructive command or a migration marked force? On which database target?

Mechanical candidates: seed integration test on empty and existing DB, schema/migration drift check, data validation script, command guard for force/drop/truncate targets. Data policy is judgment.

## B6. Errors, results and failure mapping — judgment, partly mechanical

Apply U5 to server errors. Follow the repository's error convention: where the project uses explicit result types, expected failures are returned, not thrown; classes or exceptions are only for impossible states or bugs. Map infrastructure errors to domain errors at the boundary; never swallow failures or convert them to empty success. Do not leak internal messages or provider errors to clients. Do not clutter domain logic with a bespoke exception hierarchy when one typed error family exists.

Check:
- What are the expected failure cases (not found, conflict, validation, unauthorized, network, provider)? How does each reach the caller?
- Is a write reported as success when persistence failed or was skipped?
- Does an adapter expose vendor error shapes upward?
- Are unknown failures handled by a catch-all that hides them?

Mechanical candidates: banned `throw`/`try` patterns outside allowed files, unhandled result types, typed error exhaustiveness. Mapping and contract semantics are judgment.

## B7. Provider and environment boundaries — judgment, partly mechanical

External providers sit behind an interface the domain understands. The domain and docs do not assume one vendor, model, API key or capability unless a decision says so. Configuration is validated at startup and separated by environment (local, test, production); secrets are never committed or copied into shared worktrees. Expensive or untrusted calls have a limit, timeout, kill switch or telemetry where the project requires it. Environment-specific setup (local DB, ports, credentials) is isolated per worktree and never points production at a developer machine by accident.

Mechanical candidates: env schema validation, secret scan, forbidden host/URL check, budget/timeout required on adapter calls. Provider abstraction and cost policy are judgment.

## B8. Measured performance and caching — judgment

Optimize a measured bottleneck, not a guessed one. Cache only with a clear owner and invalidation rule; a session or query cache with an infinite lifetime is a hidden state machine and needs justification. Avoid N+1 queries and unnecessary round trips, but do not add a queue or serializer before proving the database needs it. Record before/after numbers with the same workload.

Check:
- What measurement or user-visible latency proves the bottleneck?
- Who invalidates this cache, and what happens on account or document change?
- Does the change add concurrency machinery or a global workaround for an unproven issue?

Mechanical candidates: endpoint latency checks, query-count regression checks. Design and necessity are judgment.
