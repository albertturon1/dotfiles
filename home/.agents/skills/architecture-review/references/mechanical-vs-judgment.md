# Mechanical rules vs judgment rules

A rule is mechanical when a deterministic tool can decide on the diff with low ambiguity and the author can fix it immediately from the message. It belongs in lint, a hook, a test or CI. A rule is judgment when deciding requires intent, ownership, data source, design tradeoff or observed runtime behavior. It stays with the reviewer and the human decision.

This is the consolidated index of mechanical candidates and their homes. Rule files keep layer-specific questions and point back to universal rule IDs instead of repeating the general rule. The table is a starting map, not a promise that every row is already automated. “Candidate” means propose the rule in the project's existing toolchain; do not add a new tool when the repository has a working one.

| Recurring pattern | Layer | Kind | Where to move it |
| --- | --- | --- | --- |
| Raw `<button>`, `<span>`, heading tags where shared Button/Typography exist | Frontend | Mechanical candidate | JSX/element lint allowlist or restricted-syntax rule |
| Negative margin/padding, arbitrary `calc()`/`100dvh`, magic heights used as layout fixes | Frontend | Mechanical candidate | Style/JSX lint for negative spacing and custom value patterns |
| Unused `data-testid`, `id`, exports, translation keys, routes | Frontend / universal | Mechanical | Unused-code check in CI |
| Hardcoded UI copy where the project requires translation helpers | Frontend | Mechanical candidate | Lint against literal strings in UI components |
| Duplicate literal enum/status/unit list instead of schema source | Universal / backend | Mechanical candidate | Custom lint or schema-generation check |
| Re-export hiding ownership, domain imported from validation/persistence layer | Backend / universal | Mechanical candidate | Boundary/import lint (`no-restricted-imports` or language equivalent) |
| Ad hoc validator wrappers around a schema call, `any`, `as`, `@ts-ignore`, `throw` for expected failures | Backend | Mechanical (where repo rule exists) | Existing type/lint rules; keep judgment only if exception is requested |
| Swallowed errors or fallback `||`/`??` hiding missing required data | Backend / universal | Mixed: lint pattern possible, contract is judgment | Prefer required type/schema + test; lint only context-free cases |
| Check-then-write race, missing unique constraint, non-atomic move | Backend | Judgment + mechanical test | DB constraint/migration, transaction test, property/concurrency test |
| Required field missing from seed/migration while runtime computes it | Backend | Judgment + mechanical check | Fix source data; schema/migration drift and seed tests |
| Seed not idempotent or destructive on existing data | Backend | Mechanical test | Integration test on empty and existing temporary DB |
| Destructive/force DB command without verified isolated target | Tooling / backend | Mechanical guard | Hook/wrapper rejecting force/drop on non-isolated URL |
| Tests using `networkidle`, fixed sleeps, `window.__...`, `as` casts, `.only`/`.skip` | Tests | Mechanical | Lint/restricted-syntax and e2e grep in CI |
| Test directories excluded from typecheck while included in config | Tests | Mechanical | CI typecheck of test files / tsconfig check |
| Test mirrors implementation, missing requirement coverage, wrong scenario | Tests | Judgment | Reviewer + requirement-to-test matrix; mutation check for proof |
| Missing cleanup, leftover processes/files/DB rows | Tests / tooling | Mechanical test | Teardown assertion, CI dirty-status check |
| Magic delay, guard, global patch, workaround for a symptom | Universal | Judgment | Reviewer root-cause question; code review; rare lint of timing constants |
| Implicit state machine across booleans/refs/timers; state not reset on identity change | Universal / frontend | Judgment + transition tests | State union/table, property tests; reviewer uses design lens |
| Caller-enforced invariant, authorization left optional per handler | Backend | Judgment + mechanical inventory | Shared guard/default-deny, route inventory test, reviewer |
| Duplicate domain helper/library reimplementation | Universal | Mixed: duplicate helper lint, choice is judgment | Unused/duplicate helper check in CI; reviewer for “use existing primitive” |
| New parallel config/script/tool/dependency without need | Tooling | Judgment | Reviewer checks toolchain; dependency review in CI |
| Whole change outside requested scope, unrelated files, extra abstractions | Universal | Judgment (diff budget can warn) | Scope checklist, optional CI diff-size warning; human decision |
| Commit/push/amend without request, wrong branch, `--no-verify` | Workflow | Judgment + policy/hook | Harness permission policy, pre-commit hook, reviewer |
| Rule written in wrong place (project fact in global docs) | Workflow | Judgment | Reviewer + project doc conventions |

## How to decide in a finding

Ask three questions:

1. Can a tool decide it from the diff alone with the same answer every time? If yes, mechanical candidate.
2. Would fixing it require understanding data ownership, intent, a runtime flow or a tradeoff? If yes, judgment.
3. Did the same correction happen before? Then either propose the mechanical catch and its home, or propose one short rule for the right existing project document.

Do not call something mechanical just because it is easy to describe in prose; if it needs context (“is this fallback valid here?”, “is this abstraction premature?”), it is judgment. Do not leave a repeated deterministic mistake with the human reviewer; that is how the same correction keeps costing review cycles.
