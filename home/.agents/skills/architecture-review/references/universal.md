# Universal rules

Use for every change, in any language or stack. Rule IDs are cited in findings. Each rule names its usual enforcement kind. Layer files add local questions and point back to these rule IDs instead of restating them; the mechanical candidates are indexed in `mechanical-vs-judgment.md`.

## U1. Scope and necessity — judgment, partly mechanical

Every changed line must serve the stated task, requirement or decision. Look for drive-by refactors, unrelated formatting, new files, scripts, configs, flags, tests and dependencies that the task did not need; dead code, unused exports, unreachable branches, abandoned placeholders and speculative abstractions.

Check:
- Can each changed file be explained by the task? What can be deleted without changing required behavior?
- Was an existing branch, function, script or tool extended instead of replaced or duplicated?
- Are “temporary” helpers, debug paths, feature flags or TODOs left behind?
- Is the diff small enough for a human to review, or can it be split?

Mechanical candidates: unused import/export checks, diff-size warning in CI, forbidden paths per task, dead-code detector. The decision “is this necessary for the task” stays judgment.

## U2. Single source of truth — judgment, partly mechanical

Each domain concept has one owner: schema, type, constant, validation, label or mapping. Other layers derive from it or import it from the owner. Do not hand-copy enums, literal unions, validation rules, labels, translations or mappers already defined by the schema or domain module; do not re-export a domain symbol just to hide where it lives; do not move shared code into a dependent layer.

Check:
- Is a persisted value defined by the database schema or migration, and are types and validation derived from it?
- Does a UI or server file redefine a list of statuses, categories, units, roles, labels or flags that already exists?
- Is there a library or framework primitive that already does the job (schema helper, URL validator, query primitive, icon or typography component)?
- Are owner and dependency directions clear, or does `domain` import from validation/persistence while persistence imports back?

Mechanical candidates: forbidden-import rules between layers, duplicate-literal-union checks, unused or pass-through re-export checks. Choosing the owner is judgment.

## U3. Data flow and boundaries — judgment

Trace data in one direction from its source to its consumer. External input is validated once at the boundary and converted to a domain value or explicit error. Core modules must not know transport, persistence, provider-specific or React-specific details. UI reads through the project's data layer, not mocks, hardcoded demo values or data copied from another screen. A mode such as offline, draft or read-only is enforced at one boundary, not re-implemented in feature components.

Check:
- Where does each displayed or returned value come from: database, seed, API, constant, calculation or guess?
- Can the change bypass the boundary and pass raw external data deeper?
- Are authorization, validation and error mapping at the entry point that owns them?
- Does the change couple a domain module to a vendor, transport or component library?
- If the data is absent, is absence represented explicitly, or hidden by a fallback that looks valid?

## U4. State ownership and invariants — judgment; property tests can enforce transitions

State has one owner: URL/search params, server data, query cache, form state or local component state. Derive values instead of storing copies. When an entity identity changes, state derived from it must reset with the identity. Name all valid combinations of flags, refs, timers and nullable fields as one state type; keep transitions in one function and fill the state table. Invariants are enforced at the lowest reliable boundary: database constraint, transaction, single write function or validation at construction, not caller discipline.

Check:
- Which fields can disagree? What inputs can reach an invalid combination?
- Does a check-then-write race exist? Are two writes atomic? Is the database constraint missing?
- Does a ref or timer carry state outside the named state?
- Does component state survive navigation to another entity when it should reset?
- Does a caller have to remember a rule, or does the type/schema/transaction enforce it?
- Is derived state recomputed, or duplicated and kept in sync manually?

Mechanical candidates: database constraints and migrations, property tests for transitions, type-level exhaustiveness. Adjudicating the intended state set is judgment.

## U5. Errors, validation and fallbacks — judgment, partly mechanical

Expected failures are explicit results or typed errors at the boundary, following the repository's convention. Do not throw for expected cases when the project uses result types; do not swallow errors; do not replace missing data with `||`, `??`, empty strings or guessed defaults unless that fallback is part of the contract. Validate with the project's schema library at the boundary; do not write ad hoc guard wrappers that rename a schema call. Distinguish missing, null, empty and invalid.

Check:
- Can an invalid value pass through and fail later as a wrong state?
- Does a fallback hide a broken invariant or a missing column?
- Are all branches of a result handled, including unknown errors?
- Does an adapter leak provider-specific errors or response shapes?

Mechanical candidates: banned `any`/`as`/`throw` per repo rules, schema call wrappers, unhandled result checks. Whether a fallback is valid contract behavior is judgment.

## U6. Root cause, not symptom patches — judgment

Fix the mechanism that allows the failure, not the observed instance. Magic delays, retry loops, duplicate guards, global singletons, monkey patches or per-feature branches added to mask a race or a bad state model are findings unless the cause is understood and stated. Prefer fixing the source or using the framework's documented mechanism over an adjacent script or workaround.

Check:
- What is the actual cause? What would prove the cause, not just change the symptom?
- Does the patch add a timing constant, guard, global side effect or duplicate path?
- Does fixing one case regress a neighboring case? Was that case checked?
- Is the fix in the module that owns the mechanism?

## U7. Modules, abstractions and naming — judgment

Prefer deep modules: small public surface hiding real complexity. Avoid pass-through wrappers, one-line files with no cohesive ownership, duplicate helpers in multiple files and abstractions invented before a second caller exists. Shared components take data and callbacks as props; they do not hardcode one screen's defaults and still claim reusability. Names should state the domain meaning. Comments explain constraints the code cannot express; do not restate code or leave ticket references behind.

Check:
- Does the new abstraction hide a decision, or only forward arguments?
- Should this live with the existing owner instead of a new file?
- Does the same behavior now exist in two places?
- Does a reusable component know a specific route, account, resource or screen?
- Are names and file paths consistent with the project's vocabulary?

Mechanical candidates: duplicate helper detection, unused exports, comment lint if configured. Abstraction quality is judgment.

## U8. Completeness and cleanup — judgment, partly mechanical

Remove abandoned UI, dead routes, unreachable flags, unused test IDs, stale docs and unused dependencies. Every intentional placeholder has an owner and a tracking marker allowed by the project. Data fixes update the canonical data source, not only one environment. A migration or schema change is reflected in seed, types, validation and tests.

Check:
- Is there a second source, old screen or old route left behind?
- Are new fields populated in all writers, seeds and migrations?
- Does removing a feature leave imports, tests, translations or docs?
- Does the change update the decision record or project rule it contradicts?

Mechanical candidates: unused IDs/exports/dependencies, schema snapshot checks, stale translation keys. Intentionality is judgment.

## U9. Evidence and certainty — review-side rule

Report what you observed and what you read in code separately. Never write “should work” as evidence. If you did not run the flow, say so. Every finding names the shortest check that would show it is real. Every positive claim in the summary names its source.

## U10. Explicit invariants — review-side rule

Before accepting a behavioral change, list the invariants it relies on and where each is enforced. If an invariant is implicit, name it in the report and say whether this diff enforces it, tests it, or still relies on caller discipline. Cover valid state combinations after each transition. This is the reporting companion to U4.

## U11. Stopping rule and material findings — review-side rule

Name the acceptance boundary before reviewing: the real flows, supported inputs and protected categories the change owns. Every blocking or important finding needs a concrete, reachable failure scenario (input, state, environment or realistic operator action) and its practical impact. Do not keep a change open for contrived filesystem, encoding, local-tooling or hypothetical adversary cases that the product cannot produce and that create no realistic security, data-loss or user-visible failure. After one or two fix-review cycles, recheck only the affected risks and close the change instead of starting another full review to hunt for new edge cases; report accepted low-probability residual risks as accepted or NOT-COVERED. This cap never dismisses a new finding automatically: triage each finding by severity, reachability and blast radius, and reopen the change if any cycle reveals a concrete regression, security or data-loss issue, or a production or test failure.
