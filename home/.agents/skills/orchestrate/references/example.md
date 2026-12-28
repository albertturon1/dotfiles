# Worked example: a complex multi-task change

Scenario: a recipe app must change recipe catalog navigation so filters and the open recipe live in the URL, the listing uses server data, offline stays read-only, and the UI uses shared components. The change crosses routes, data loading, UI and tests. The lead is a strong model; workers are economical models in separate worktrees.

## 1. Lead creates the plan alone

The lead reads the code and the repository rules, resolves design choices it can settle itself, and writes the plan outside the repository.

`<artifact-dir>/recipe-navigation/plan.md`

```markdown
# Recipe navigation refactor

## Goal
Recipe list filters (search, tags, favourites) and the open recipe are represented in the URL.
The listing reads server data through the existing query layer. Offline remains read-only.

## Non-goals
- No design-system redesign.
- No new state library and no API breaking change.
- No changes to recipe schema or seed data.

## Constraints and invariants
- URL owns filter and selection state; components may derive from it, not duplicate it in local state.
- One source of truth: server data comes through the existing query functions.
- Offline is read-only (docs/decisions/offline-scope.md).
- Shared UI components and existing i18n keys only.
- No unrelated files; no new runtime dependency.

## Verification
- Recipe: `bun run verify -- recipe-list-navigation` (or temporary equivalent in this worktree).
- Checks: `bun run feedback`, `bun run test:unit`.
- Evidence: command output, URL before/after, screenshot of list and detail, one back/forward flow.

## Open questions
- R1: Which route tree and query hooks currently own filter and selection state, and which existing tests touch them?
  Deliverable: file map, current flow, recommended seam, risks. Read-only, no edits.

## Tasks
| Id | Task | Depends | Allowed paths | Acceptance | Evidence |
|---|---|---|---|---|---|
| R1 | Map current navigation, state and tests | — | read-only | file map and seam | report path |
| T1 | Route param and filter schema module | R1 | src/domain/recipe/**, src/routes/**/search*.ts | unit tests pass for parse/serialize | diff + test output |
| T2 | Loader and query integration for listing | T1 | src/server/recipe/**, src/routes/recipes/** | list loads from URL state; existing checks pass | command output + API/network trace |
| T3 | Listing and detail UI use shared components and URL state | T1, T2 | src/components/recipe/**, src/routes/recipes/** | filters and selection survive reload/back | two browser screenshots + trace |
| T4 | Verification recipe and flow cards | T1–T3 | docs/verification/** | `verify` passes two flows, fails on mutation | command output + mutation result |
```

## 2. Research task before workers

If the plan depends on facts the lead cannot settle without a long read, dispatch `R1` read-only in a fresh context. Brief:

```text
Task R1 (read-only). Repository: <worktree>.
Goal: map where recipe list filters and selected recipe state live today, including SSR/hydration boundaries, query hooks, route files and tests.
Read: AGENTS.md, docs/decisions/offline-scope.md, src/routes/**, src/components/**, src/server/recipe/**, e2e/recipe-*.spec.ts.
Do not edit files. Return: file map with paths and line refs, current data/state flow, the smallest seam for URL-owned state, existing tests that cover it, risks and unknowns.
Save the report to a path outside the repository and return the path. Send no summary instead of the report.
```

The lead reads the report, adjusts the task paths or splits a task, then dispatches workers. Research findings are inputs to the plan, not worker conclusions.

## 3. Dispatch workers `T1` and `T2`

After R1, the lead sends one task per worker run with a fresh context. For parallel work, each gets a separate worktree; if `T1` and `T2` share a file, give both to one worker or sequence them.

Example brief for `T1`:

```text
Task T1. Repository: <worktree-T1>, branch feat/recipe-nav-t1, base <sha>.
Goal: add URL search-param parsing and serialization for recipe list filters (query, tags, favourites) and selected recipe id.
Allowed paths: src/domain/recipe/**, src/routes/recipes/search*.ts, tests beside them.
Forbidden: UI components, server/query code, docs/verification, dependency manifests, unrelated formatting.
Acceptance: existing checks pass; new focused tests for parse -> serialize round trip and invalid input.
Evidence: git diff --stat, exact test command and result, note what is not covered.
Stop after T1. Do not commit unless asked; return worktree path, branch and evidence.
```

`T2` gets its own brief with its own allowed paths, a copy of the relevant plan decisions and the interface agreed from `T1`.

## 4. Inbox

Keep one table in `inbox.md` beside the plan:

```markdown
| Id | Status | Model | Worktree / branch | Evidence | Cost / time | Decision |
|---|---|---|---|---|---|---|
| R1 | done | strong | read-only | r1-report.md | 4 min | seam accepted |
| T1 | running | DeepSeek | feat/recipe-nav-t1 | — | — | pending |
| T2 | queued | DeepSeek | — | — | — | waits for T1 |
| T3 | blocked | — | — | — | — | waits for T2 |
| T4 | backlog | — | — | — | — | waits for T3 |
```

## 5. Review before the human

When a worker finishes, the lead reads the diff and runs the acceptance check itself. The worker's message is not evidence. For `T2`, the lead runs the listed command, inspects the trace, and sends a fresh read-only `architecture-review` on the candidate because the change touches data loading and offline behavior.

Example findings sent back before the human sees the work:

```text
[Blocking] F1 — Filter state duplicated in component local state
Where: src/components/recipe/recipe-filters.tsx:28
Rule: docs/architecture/recipe-navigation.md (URL owns filter state) / global frontend guide
Evidence: read in code — useState mirrors URL param and writes back on change
Impact: reload and back/forward diverge from visible filters
Proposal: derive from URL and write only through route navigation
Check: reload and back/forward flow in the recipe verification card
```

The lead fixes clear failures with a new brief for the same worker or a cheaper scope, and after one or two failed attempts escalates to a stronger model or to the human. The lead does not edit the worker's branch silently.

## 6. Hand to the human

Keep the handoff to one screen:

```text
Task T2 — recipe list loader
Status: ready for your decision
Diff: 3 files, +86/-24 (branch feat/recipe-nav-t2, worktree <path>)
Checks: bun run feedback PASS; bun run test:unit PASS; architecture-review 1 blocking finding fixed, 1 suggestion left
Evidence: <evidence path>/t2-test-output.txt, <evidence path>/t2-network-trace.json
Residual risk: SSR hydration path not exercised locally; covered by T3 browser flow
Decision needed: accept T2 and release T3, or send back?
```

The human accepts or rejects, the lead integrates accepted work on one branch and updates the inbox. After all tasks, the lead reports cost per accepted change and turns repeated review findings into a check, script, skill or one rule.
